//
//  Copyright (c) Levin Li. All rights reserved.
//  Licensed under the MIT License.
//

#import <TargetConditionals.h>

#if !TARGET_OS_VISION

#include <os/lock.h>

#import "CelestiaRenderMirroring.h"

static GLuint CelestiaRenderCompileMirrorShader(GLenum type, const char *source) {
    GLuint shader = glCreateShader(type);
    glShaderSource(shader, 1, &source, NULL);
    glCompileShader(shader);
    GLint compiled = GL_FALSE;
    glGetShaderiv(shader, GL_COMPILE_STATUS, &compiled);
    if (compiled != GL_TRUE) {
        GLchar message[512] = {0};
        glGetShaderInfoLog(shader, sizeof(message), NULL, message);
        NSLog(@"Mirroring shader compilation failed: %s", message);
        glDeleteShader(shader);
        return 0;
    }
    return shader;
}

@implementation CelestiaRenderMirroringTarget {
    os_unfair_lock _lock;
    CGSize _size;
    BOOL _visible;
    NSUInteger _revision;
    NSUInteger _renderRevision;
    BOOL _failed;
    CGSize _textureSize;
    CGSize _surfaceSize;
    GLuint _texture;
    GLuint _framebuffer;
    GLuint _program;
    GLint _frameUniform;
    GLuint _vertexArray;
    EGLDisplay _display;
    EGLSurface _surface;
}

+ (Class)layerClass {
    return [CAMetalLayer class];
}

- (instancetype)initWithLayer:(CALayer *)layer {
    if ((self = [super init])) {
        _layer = layer;
        _lock = OS_UNFAIR_LOCK_INIT;
        _surface = EGL_NO_SURFACE;
        _display = EGL_NO_DISPLAY;
    }
    return self;
}

- (void)updateSize:(CGSize)size visible:(BOOL)visible {
    os_unfair_lock_lock(&_lock);
    if (!CGSizeEqualToSize(_size, size) || _visible != visible) {
        _size = size;
        _visible = visible;
        ++_revision;
    }
    os_unfair_lock_unlock(&_lock);
}

- (BOOL)createProgram {
    const char *version = "#version 300 es\n";
    const char *precision = "precision mediump float;\n";
    const char *vertexSource =
        "out vec2 uv;\n"
        "void main() {\n"
        "  vec2 p = vec2(float(gl_VertexID & 1), float(gl_VertexID >> 1));\n"
        "  uv = p;\n"
        "  gl_Position = vec4(p * 2.0 - 1.0, 0.0, 1.0);\n"
        "}\n";
    const char *fragmentSource =
        "in vec2 uv;\n"
        "uniform sampler2D frame;\n"
        "out vec4 color;\n"
        "void main() { color = texture(frame, uv); }\n";
    NSString *vertexShader = [NSString stringWithFormat:@"%s%s", version, vertexSource];
    NSString *fragmentShader = [NSString stringWithFormat:@"%s%s%s", version, precision, fragmentSource];
    GLuint vertex = CelestiaRenderCompileMirrorShader(GL_VERTEX_SHADER, vertexShader.UTF8String);
    if (vertex == 0)
        return NO;
    GLuint fragment = CelestiaRenderCompileMirrorShader(GL_FRAGMENT_SHADER, fragmentShader.UTF8String);
    if (fragment == 0) {
        glDeleteShader(vertex);
        return NO;
    }
    _program = glCreateProgram();
    glAttachShader(_program, vertex);
    glAttachShader(_program, fragment);
    glLinkProgram(_program);
    glDeleteShader(vertex);
    glDeleteShader(fragment);
    GLint linked = GL_FALSE;
    glGetProgramiv(_program, GL_LINK_STATUS, &linked);
    if (linked != GL_TRUE) {
        GLchar message[512] = {0};
        glGetProgramInfoLog(_program, sizeof(message), NULL, message);
        NSLog(@"Mirroring program linking failed: %s", message);
        return NO;
    }
    _frameUniform = glGetUniformLocation(_program, "frame");
    glGenVertexArrays(1, &_vertexArray);
    return YES;
}

- (void)clearDrawable {
    if (_surface != EGL_NO_SURFACE) {
        if (!eglDestroySurface(_display, _surface))
            NSLog(@"Mirroring surface destruction failed: %d", eglGetError());
        _surface = EGL_NO_SURFACE;
    }
    _surfaceSize = CGSizeZero;
}

- (void)clear {
    [self clearDrawable];
    if (_framebuffer != 0)
        glDeleteFramebuffers(1, &_framebuffer);
    if (_texture != 0)
        glDeleteTextures(1, &_texture);
    if (_vertexArray != 0) {
        glDeleteVertexArrays(1, &_vertexArray);
    }
    if (_program != 0)
        glDeleteProgram(_program);
    _framebuffer = 0;
    _texture = 0;
    _vertexArray = 0;
    _program = 0;
    _textureSize = CGSizeZero;
}

- (BOOL)drawFromFramebuffer:(GLuint)framebuffer size:(CGSize)size display:(EGLDisplay)display config:(EGLConfig)config context:(EGLContext)context sourceSurface:(EGLSurface)sourceSurface {
    os_unfair_lock_lock(&_lock);
    CGSize targetSize = _size;
    BOOL visible = _visible;
    NSUInteger revision = _revision;
    os_unfair_lock_unlock(&_lock);
    if (revision != _renderRevision) {
        _failed = NO;
        _renderRevision = revision;
    }
    if (!visible || targetSize.width < 1 || targetSize.height < 1) {
        [self clear];
        return YES;
    }
    if (_failed)
        return YES;

    // Preserve actual GL state as well as the caller's renderer-side caches.
    GLint program, vertexArray, readFramebuffer, drawFramebuffer, renderbuffer;
    GLint activeTexture, texture, sampler, unpackBuffer, viewport[4];
    GLboolean colorMask[4];
    GLboolean depth = glIsEnabled(GL_DEPTH_TEST);
    GLboolean blend = glIsEnabled(GL_BLEND);
    GLboolean cull = glIsEnabled(GL_CULL_FACE);
    GLboolean scissor = glIsEnabled(GL_SCISSOR_TEST);
    GLboolean discard = glIsEnabled(GL_RASTERIZER_DISCARD);
    GLboolean stencil = glIsEnabled(GL_STENCIL_TEST);
    GLboolean coverage = glIsEnabled(GL_SAMPLE_COVERAGE);
    GLboolean alphaCoverage = glIsEnabled(GL_SAMPLE_ALPHA_TO_COVERAGE);
    glGetIntegerv(GL_CURRENT_PROGRAM, &program);
    glGetIntegerv(GL_VERTEX_ARRAY_BINDING, &vertexArray);
    glGetIntegerv(GL_READ_FRAMEBUFFER_BINDING, &readFramebuffer);
    glGetIntegerv(GL_DRAW_FRAMEBUFFER_BINDING, &drawFramebuffer);
    glGetIntegerv(GL_RENDERBUFFER_BINDING, &renderbuffer);
    glGetIntegerv(GL_PIXEL_UNPACK_BUFFER_BINDING, &unpackBuffer);
    glGetIntegerv(GL_ACTIVE_TEXTURE, &activeTexture);
    glGetIntegerv(GL_VIEWPORT, viewport);
    glGetBooleanv(GL_COLOR_WRITEMASK, colorMask);
    glActiveTexture(GL_TEXTURE0);
    glGetIntegerv(GL_TEXTURE_BINDING_2D, &texture);
    glGetIntegerv(GL_SAMPLER_BINDING, &sampler);
    glBindSampler(0, 0);
    glBindBuffer(GL_PIXEL_UNPACK_BUFFER, 0);
    glDisable(GL_DEPTH_TEST);
    glDisable(GL_BLEND);
    glDisable(GL_CULL_FACE);
    glDisable(GL_SCISSOR_TEST);
    glDisable(GL_RASTERIZER_DISCARD);
    glDisable(GL_STENCIL_TEST);
    glDisable(GL_SAMPLE_COVERAGE);
    glDisable(GL_SAMPLE_ALPHA_TO_COVERAGE);
    glColorMask(GL_TRUE, GL_TRUE, GL_TRUE, GL_TRUE);

    BOOL ready = YES;
    BOOL waitingForDrawable = NO;
    BOOL createdSurface = NO;
    if (_program == 0)
        ready = [self createProgram];
    if (ready && !CGSizeEqualToSize(size, _textureSize)) {
        if (_texture == 0)
            glGenTextures(1, &_texture);
        glBindTexture(GL_TEXTURE_2D, _texture);
        glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_MIN_FILTER, GL_LINEAR);
        glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_MAG_FILTER, GL_LINEAR);
        glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_WRAP_S, GL_CLAMP_TO_EDGE);
        glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_WRAP_T, GL_CLAMP_TO_EDGE);
        glTexImage2D(GL_TEXTURE_2D, 0, GL_RGBA8, (GLsizei)size.width, (GLsizei)size.height, 0, GL_RGBA, GL_UNSIGNED_BYTE, NULL);
        GLenum allocationError = glGetError();
        if (allocationError != GL_NO_ERROR) {
            NSLog(@"GL error allocating the mirroring texture: %u", allocationError);
            ready = NO;
        }
        if (_framebuffer == 0)
            glGenFramebuffers(1, &_framebuffer);
        glBindFramebuffer(GL_DRAW_FRAMEBUFFER, _framebuffer);
        glFramebufferTexture2D(GL_DRAW_FRAMEBUFFER, GL_COLOR_ATTACHMENT0, GL_TEXTURE_2D, _texture, 0);
        GLenum status = glCheckFramebufferStatus(GL_DRAW_FRAMEBUFFER);
        if (status != GL_FRAMEBUFFER_COMPLETE) {
            NSLog(@"Mirroring capture framebuffer is incomplete: %u", status);
            ready = NO;
        }
        _textureSize = size;
    }
    if (ready && !CGSizeEqualToSize(targetSize, _surfaceSize)) {
        [self clearDrawable];
        _display = display;
        _surface = eglCreateWindowSurface(display, config, (__bridge EGLNativeWindowType)_layer, NULL);
        if (_surface == EGL_NO_SURFACE) {
            NSLog(@"Mirroring surface creation failed: %d", eglGetError());
            ready = NO;
        } else {
            createdSurface = YES;
        }
        _surfaceSize = targetSize;
    }

    if (ready) {
        glBindFramebuffer(GL_READ_FRAMEBUFFER, framebuffer);
        glBindFramebuffer(GL_DRAW_FRAMEBUFFER, _framebuffer);
        glBlitFramebuffer(0, 0, (GLsizei)size.width, (GLsizei)size.height,
                          0, 0, (GLsizei)size.width, (GLsizei)size.height,
                          GL_COLOR_BUFFER_BIT, GL_NEAREST);
        GLenum copyError = glGetError();
        if (copyError != GL_NO_ERROR) {
            NSLog(@"GL error copying the mirroring frame: %u", copyError);
            ready = NO;
        }
        if (ready) {
            ready = eglMakeCurrent(display, _surface, _surface, context);
            if (!ready)
                NSLog(@"Making mirroring surface current failed: %d", eglGetError());
            else if (createdSurface && !eglSwapInterval(display, 0)) {
                NSLog(@"Setting mirroring swap interval failed: %d", eglGetError());
                ready = NO;
            }
        }
    }
    if (ready) {
        glBindFramebuffer(GL_FRAMEBUFFER, 0);
        glViewport(0, 0, (GLsizei)targetSize.width, (GLsizei)targetSize.height);
        glUseProgram(_program);
        glUniform1i(_frameUniform, 0);
        glBindVertexArray(_vertexArray);
        glBindTexture(GL_TEXTURE_2D, _texture);
        glDrawArrays(GL_TRIANGLE_STRIP, 0, 4);
        ready = eglSwapBuffers(display, _surface);
        if (!ready)
            NSLog(@"Mirroring swap failed: %d", eglGetError());
    }

    BOOL sourceRestored = YES;
    sourceRestored = eglMakeCurrent(display, sourceSurface, sourceSurface, context);
    if (!sourceRestored)
        NSLog(@"Restoring source surface after mirroring failed: %d", eglGetError());
    glUseProgram(program);
    glBindVertexArray(vertexArray);
    glBindTexture(GL_TEXTURE_2D, texture);
    glBindSampler(0, sampler);
    glBindBuffer(GL_PIXEL_UNPACK_BUFFER, unpackBuffer);
    glActiveTexture(activeTexture);
    glBindFramebuffer(GL_READ_FRAMEBUFFER, readFramebuffer);
    glBindFramebuffer(GL_DRAW_FRAMEBUFFER, drawFramebuffer);
    glBindRenderbuffer(GL_RENDERBUFFER, renderbuffer);
    glViewport(viewport[0], viewport[1], viewport[2], viewport[3]);
    glColorMask(colorMask[0], colorMask[1], colorMask[2], colorMask[3]);
    if (depth) glEnable(GL_DEPTH_TEST);
    if (blend) glEnable(GL_BLEND);
    if (cull) glEnable(GL_CULL_FACE);
    if (scissor) glEnable(GL_SCISSOR_TEST);
    if (discard) glEnable(GL_RASTERIZER_DISCARD);
    if (stencil) glEnable(GL_STENCIL_TEST);
    if (coverage) glEnable(GL_SAMPLE_COVERAGE);
    if (alphaCoverage) glEnable(GL_SAMPLE_ALPHA_TO_COVERAGE);
    if (!ready && !waitingForDrawable) {
        _failed = YES;
        if (sourceRestored)
            [self clear];
    }
    return sourceRestored;
}

@end

#endif
