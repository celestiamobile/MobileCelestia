//
//  Copyright (c) Levin Li. All rights reserved.
//  Licensed under the MIT License.
//

#import <TargetConditionals.h>

#if !TARGET_OS_VISION

#include <os/lock.h>

#import "CelestiaRenderMirroring.h"
#import "CelestiaRenderView+Private.h"
#import "CelestiaRenderSampleBufferOutput.h"
#include <math.h>

typedef NS_OPTIONS(NSUInteger, CelestiaRenderViewEvent) {
    CelestiaRenderViewEventNone                = 0,
    CelestiaRenderViewEventCreateRenderContext = 1 << 0,
    CelestiaRenderViewEventDraw                = 1 << 1,
    CelestiaRenderViewEventPause               = 1 << 2,
    CelestiaRenderViewEventUpdateOutputs       = 1 << 3,
};

typedef NS_ENUM(NSUInteger, CelestiaRenderViewContextState) {
    CelestiaRenderViewContextStateNone,
    CelestiaRenderViewContextStateCreationRequested,
    CelestiaRenderViewContextStateMainContextCreated,
    CelestiaRenderViewContextStateRenderContextCreated,
    CelestiaRenderViewContextStateEnded,
    CelestiaRenderViewContextStateFailed,
};

#if TARGET_OS_OSX
@import QuartzCore.CAMetalLayer;
#endif
@import libEGL;

static EGLDisplay CelestiaRenderSharedDisplay = EGL_NO_DISPLAY;
static NSUInteger CelestiaRenderDisplayUsers = 0;

static EGLDisplay CelestiaRenderAcquireDisplay(void) {
    @synchronized ([CelestiaRenderView class]) {
        if (CelestiaRenderDisplayUsers == 0) {
            EGLAttrib attributes[] = {
                EGL_PLATFORM_ANGLE_TYPE_ANGLE, EGL_PLATFORM_ANGLE_TYPE_METAL_ANGLE,
                EGL_NONE
            };
            EGLDisplay display = eglGetPlatformDisplay(EGL_PLATFORM_ANGLE_ANGLE, NULL, attributes);
            if (display == EGL_NO_DISPLAY) {
                NSLog(@"eglGetPlatformDisplay() returned error %d", eglGetError());
                return EGL_NO_DISPLAY;
            }
            if (!eglInitialize(display, NULL, NULL)) {
                NSLog(@"eglInitialize() returned error %d", eglGetError());
                return EGL_NO_DISPLAY;
            }
            CelestiaRenderSharedDisplay = display;
        }
        ++CelestiaRenderDisplayUsers;
        return CelestiaRenderSharedDisplay;
    }
}

static void CelestiaRenderReleaseDisplay(EGLDisplay display) {
    @synchronized ([CelestiaRenderView class]) {
        NSCAssert(display == CelestiaRenderSharedDisplay && CelestiaRenderDisplayUsers > 0, @"Unbalanced EGL display release");
        if (--CelestiaRenderDisplayUsers == 0) {
            if (!eglTerminate(display))
                NSLog(@"eglTerminate() returned error %d", eglGetError());
            CelestiaRenderSharedDisplay = EGL_NO_DISPLAY;
        }
    }
}

#if DEBUG
typedef void (GLAPIENTRY *CelestiaRenderDebugMessageCallbackKHRProc)(GLDEBUGPROCKHR callback, const void *userParam);
typedef void (GLAPIENTRY *CelestiaRenderDebugMessageControlKHRProc)(GLenum source, GLenum type, GLenum severity, GLsizei count, const GLuint *ids, GLboolean enabled);
#endif

#if DEBUG
static void GLAPIENTRY CelestiaRenderKHRDebugCallback(GLenum source,
                                                GLenum type,
                                                GLuint id,
                                                GLenum severity,
                                                GLsizei length,
                                                const GLchar *message,
                                                const void *userParam) {
    const char *sourceStr;
    switch (source) {
        case GL_DEBUG_SOURCE_API_KHR:             sourceStr = "API"; break;
        case GL_DEBUG_SOURCE_WINDOW_SYSTEM_KHR:   sourceStr = "WINDOW_SYSTEM"; break;
        case GL_DEBUG_SOURCE_SHADER_COMPILER_KHR: sourceStr = "SHADER_COMPILER"; break;
        case GL_DEBUG_SOURCE_THIRD_PARTY_KHR:     sourceStr = "THIRD_PARTY"; break;
        case GL_DEBUG_SOURCE_APPLICATION_KHR:     sourceStr = "APPLICATION"; break;
        case GL_DEBUG_SOURCE_OTHER_KHR:           sourceStr = "OTHER"; break;
        default:                                  sourceStr = "UNKNOWN"; break;
    }
    const char *typeStr;
    switch (type) {
        case GL_DEBUG_TYPE_ERROR_KHR:               typeStr = "ERROR"; break;
        case GL_DEBUG_TYPE_DEPRECATED_BEHAVIOR_KHR: typeStr = "DEPRECATED"; break;
        case GL_DEBUG_TYPE_UNDEFINED_BEHAVIOR_KHR:  typeStr = "UNDEFINED"; break;
        case GL_DEBUG_TYPE_PORTABILITY_KHR:         typeStr = "PORTABILITY"; break;
        case GL_DEBUG_TYPE_PERFORMANCE_KHR:         typeStr = "PERFORMANCE"; break;
        case GL_DEBUG_TYPE_MARKER_KHR:              typeStr = "MARKER"; break;
        case GL_DEBUG_TYPE_PUSH_GROUP_KHR:          typeStr = "PUSH_GROUP"; break;
        case GL_DEBUG_TYPE_POP_GROUP_KHR:           typeStr = "POP_GROUP"; break;
        case GL_DEBUG_TYPE_OTHER_KHR:               typeStr = "OTHER"; break;
        default:                                    typeStr = "UNKNOWN"; break;
    }
    const char *severityStr;
    switch (severity) {
        case GL_DEBUG_SEVERITY_HIGH_KHR:         severityStr = "HIGH"; break;
        case GL_DEBUG_SEVERITY_MEDIUM_KHR:       severityStr = "MEDIUM"; break;
        case GL_DEBUG_SEVERITY_LOW_KHR:          severityStr = "LOW"; break;
        case GL_DEBUG_SEVERITY_NOTIFICATION_KHR: severityStr = "NOTIFICATION"; break;
        default:                                 severityStr = "UNKNOWN"; break;
    }
    NSLog(@"[GL_KHR_debug] source=%s type=%s id=%u severity=%s: %.*s",
          sourceStr, typeStr, id, severityStr, (int)length, message);
}
#endif

@interface CelestiaRenderView () {
    BOOL _msaaEnabled;
}

@property (nonatomic) NSCondition *condition;
@property (nonatomic) os_unfair_lock renderLock;
@property (nonatomic) BOOL suspendedFlag;
@property (nonatomic) NSUInteger pauseTaskCount;
@property (nonatomic) CelestiaRenderViewEvent event;
@property (nonatomic) CFTimeInterval pendingTargetTimestamp;
@property (nonatomic) CFTimeInterval renderTargetTimestamp;
@property (nonatomic) BOOL contextsCreated;
@property (nonatomic) BOOL initializationDeferred;
@property (nonatomic) BOOL didPrepareGL;
@property (nonatomic) BOOL cleanupStarted;
@property (nonatomic) BOOL cleanupFinished;
@property (nonatomic) NSMutableArray *shutdownCompletions;
@property (nonatomic) id<CelestiaRenderViewDelegate> cleanupDelegate;
@property (nonatomic) NSMutableArray *tasks;
@property (nonatomic) CelestiaRenderViewContextState contextState;
@property (nonatomic) BOOL requestExitThread;
@property (nonatomic) GLsizei sampleCount;
@property (nonatomic) CelestiaRenderMirroringTarget *mirroringTarget;
@property (nonatomic) CelestiaRenderMirroringTarget *activeMirroringTarget;
@property (nonatomic) CelestiaRenderSampleBufferOutput *sampleBufferOutput;
@property (nonatomic) CelestiaRenderSampleBufferOutput *activeSampleBufferOutput;
@property (nonatomic) BOOL shouldPresent;
@property (nonatomic) CAMetalLayer *metalLayer;
@property (nonatomic) EGLDisplay display;
@property (nonatomic) EGLSurface renderSurface;
@property (nonatomic) EGLConfig renderConfig;
@property (nonatomic) EGLContext renderContext;

@property (nonatomic) CGSize drawableSize;
@property (nonatomic) BOOL shouldRender;
@property (nonatomic) BOOL isObservingNotifications;
@end

@implementation CelestiaRenderView

#if !TARGET_OS_OSX
+ (Class)layerClass {
    return [CAMetalLayer class];
}
#else
- (CALayer *)makeBackingLayer {
    return [CAMetalLayer layer];
}
#endif

#pragma mark - lifecycle/ui

- (instancetype)initWithFrame:(CGRect)frame {
    self = [super initWithFrame:frame];
    return self;
}

- (instancetype)initWithCoder:(NSCoder *)coder {
    self = [super initWithCoder:coder];
    return self;
}

- (void)pause {
    [_condition lock];
    BOOL flushContexts = _contextsCreated && !_requestExitThread;
    if (!_contextsCreated) {
        _suspendedFlag = YES;
    } else if (flushContexts && !_suspendedFlag && (_event & CelestiaRenderViewEventPause) == 0) {
        _pauseTaskCount = _tasks.count;
        _event |= CelestiaRenderViewEventPause;
        [_condition signal];
    }
    [_condition unlock];

    if ([NSThread currentThread] != _renderThread) {
        [_condition lock];
        while ((_event & CelestiaRenderViewEventPause) != 0)
            [_condition wait];
        [_condition unlock];
    }
}

- (void)finishPause {
    [self makeRenderContextCurrent];
    [_activeSampleBufferOutput finishPendingWork];
    glFlush();
    [_condition lock];
    _suspendedFlag = YES;
    _pauseTaskCount = 0;
    _event &= ~CelestiaRenderViewEventPause;
    [_condition broadcast];
    [_condition unlock];
}

- (void)resume {
    [_condition lock];
    _suspendedFlag = NO;
    [_condition signal];
    [_condition unlock];

    if (_contextState == CelestiaRenderViewContextStateRenderContextCreated)
        [self _checkViewState];
}

#pragma mark - interfaces
#if TARGET_OS_OSX
- (NSView *)startMirroring {
#else
- (UIView *)startMirroring {
#endif
    NSAssert([NSThread isMainThread], @"Mirroring must be started on main");
    CelestiaRenderMirroringView *view = [[CelestiaRenderMirroringView alloc] initWithFrame:CGRectZero];
    [_condition lock];
    if (_requestExitThread) {
        [_condition unlock];
        [NSException raise:NSInternalInconsistencyException format:@"The render thread has stopped"];
    }
    _mirroringTarget = view.target;
    _event |= CelestiaRenderViewEventUpdateOutputs | CelestiaRenderViewEventDraw;
    [_condition signal];
    [_condition unlock];
    return view;
}

- (void)stopMirroring {
    NSAssert([NSThread isMainThread], @"Mirroring must be stopped on main");
    [_condition lock];
    _mirroringTarget = nil;
    _event |= CelestiaRenderViewEventUpdateOutputs;
    [_condition signal];
    [_condition unlock];
}

- (BOOL)startSampleBufferOutputWithMaximumSize:(CGSize)maximumSize
                                      handler:(void (^)(CMSampleBufferRef))handler
                                        error:(NSError **)error {
    NSAssert(NSThread.isMainThread, @"Sample-buffer output must be started on main");
    NSString *reason = nil;
    if (!isfinite(maximumSize.width) || !isfinite(maximumSize.height) ||
        maximumSize.width < 1 || maximumSize.height < 1 ||
        maximumSize.width > 4096 || maximumSize.height > 4096 || handler == nil)
        reason = @"Sample-buffer output requires a handler and dimensions between 1 and 4096 pixels.";
    [_condition lock];
    if (_requestExitThread)
        reason = @"The render thread has stopped.";
    if (reason == nil) {
        _sampleBufferOutput = [[CelestiaRenderSampleBufferOutput alloc] initWithMaximumSize:maximumSize handler:handler];
        _event |= CelestiaRenderViewEventUpdateOutputs | CelestiaRenderViewEventDraw;
        [_condition signal];
    }
    [_condition unlock];
    if (reason != nil) {
        if (error != NULL)
            *error = [NSError errorWithDomain:@"CelestiaRenderSampleBufferOutput" code:1 userInfo:@{NSLocalizedDescriptionKey: reason}];
        NSLog(@"%@", reason);
        return NO;
    }
    return YES;
}

- (void)stopSampleBufferOutput {
    NSAssert(NSThread.isMainThread, @"Sample-buffer output must be stopped on main");
    [_condition lock];
    _sampleBufferOutput = nil;
    _event |= CelestiaRenderViewEventUpdateOutputs;
    [_condition signal];
    [_condition unlock];
}

- (void)makeRenderContextCurrent {
    eglMakeCurrent(_display, _renderSurface, _renderSurface, _renderContext);
}

- (void)prepareForDrawing:(void (NS_NOESCAPE ^)(void))draw resolve:(void (NS_NOESCAPE ^)(void))resolve {
    [self makeRenderContextCurrent];
    if (draw != nil)
        draw();
    if (resolve != nil)
        resolve();
}

- (void)clear {
    [self clearWithDelegate:nil];
}

- (void)clearWithDelegate:(id<CelestiaRenderViewDelegate>)delegate {
    [self clearWithDelegate:delegate completion:nil];
}

- (void)clearWithDelegate:(id<CelestiaRenderViewDelegate>)delegate completion:(void (^)(void))completion {
    [_condition lock];
    if (_cleanupFinished) {
        [_condition unlock];
        if (completion != nil)
            dispatch_async(dispatch_get_main_queue(), completion);
        return;
    }
    if (completion != nil)
        [_shutdownCompletions addObject:[completion copy]];
    if (!_cleanupStarted && _cleanupDelegate == nil && delegate != nil)
        _cleanupDelegate = delegate;
    _requestExitThread = YES;
    [_condition signal];
    [_condition unlock];
}

- (void)requestRender {
    [self requestRenderWithTargetTimestamp:0];
}

- (void)requestRenderWithTargetTimestamp:(CFTimeInterval)targetTimestamp {
    [_condition lock];
    _event |= CelestiaRenderViewEventDraw;
    _pendingTargetTimestamp = targetTimestamp;
    [_condition signal];
    [_condition unlock];
}

- (void)enqueueTask:(void (^)(void))task {
    [self enqueueTask:task requiringActiveContext:NO];
}

- (void)enqueueTask:(void (^)(void))task requiringActiveContext:(BOOL)requiresActiveContext {
    [_condition lock];
    BOOL stopped = _requestExitThread || _renderThread.finished;
    BOOL uninitialized = requiresActiveContext && !_contextsCreated;
    BOOL paused = requiresActiveContext && (_suspendedFlag || (_event & CelestiaRenderViewEventPause) != 0);
    if (!stopped && !uninitialized && !paused) {
        [_tasks addObject:[task copy]];
        [_condition signal];
    }
    [_condition unlock];
    if (stopped || uninitialized || paused)
        [NSException raise:NSInternalInconsistencyException format:stopped ? @"The render thread has stopped" : (uninitialized ? @"The render context is not initialized" : @"Rendering is paused")];
}

- (void)updateOutputs {
    [_condition lock];
    CelestiaRenderMirroringTarget *target = _mirroringTarget;
    CelestiaRenderSampleBufferOutput *output = _sampleBufferOutput;
    [_condition unlock];
    if (_activeMirroringTarget != target) {
        [self makeRenderContextCurrent];
        [_activeMirroringTarget clear];
        _activeMirroringTarget = target;
    }
    if (_activeSampleBufferOutput != output) {
        [self makeRenderContextCurrent];
        [_activeSampleBufferOutput clear];
        _activeSampleBufferOutput = output;
    }
}

- (void)render {
    if (@available(iOS 18.0, tvOS 18.0, macOS 15.0, *)) {
        os_unfair_lock_lock_with_flags(&_renderLock, OS_UNFAIR_LOCK_FLAG_ADAPTIVE_SPIN);
    } else {
        os_unfair_lock_lock(&_renderLock);
    }
    CGSize size = _drawableSize;
    BOOL shouldRender = _shouldRender;
    BOOL shouldPresent = _shouldPresent;
    os_unfair_lock_unlock(&_renderLock);

    if (shouldRender) {
        [self makeRenderContextCurrent];
        [self _drawGL:size];
        [_activeSampleBufferOutput drawFromFramebuffer:0 size:size];
        if (_activeMirroringTarget != nil) {
            if (![_activeMirroringTarget drawFromFramebuffer:0 size:size display:_display config:_renderConfig context:_renderContext sourceSurface:_renderSurface])
                return;
        }
        if (!shouldPresent) {
            glFlush();
            return;
        }
        eglSwapBuffers(_display, _renderSurface);
    }
}

#pragma mark - private methods
- (void)commonSetup {
    _drawableSize = CGSizeZero;
    _shouldRender = NO;
    _shouldPresent = NO;
    _contextsCreated = NO;
    _contextState = CelestiaRenderViewContextStateNone;
    _requestExitThread = NO;
    _tasks = [NSMutableArray array];
    _shutdownCompletions = [NSMutableArray array];
    _isObservingNotifications = NO;
    _sampleCount = 0;
    _display = EGL_NO_DISPLAY;
    _renderSurface = EGL_NO_SURFACE;
    _renderContext = EGL_NO_CONTEXT;

#if TARGET_OS_OSX
    self.wantsLayer = YES;
#endif

    // Set layer properties
    self.layer.opaque = YES;
#if !TARGET_OS_OSX
    self.layer.backgroundColor = [[UIColor blackColor] CGColor];
#else
    self.layer.backgroundColor = [[NSColor blackColor] CGColor];
#endif

    _metalLayer = (CAMetalLayer *)self.layer;

    _event = CelestiaRenderViewEventNone;
    _pendingTargetTimestamp = 0;
    _renderTargetTimestamp = 0;
    _condition = [[NSCondition alloc] init];
    _renderLock = OS_UNFAIR_LOCK_INIT;
    _renderThread = [[NSThread alloc] initWithTarget:self selector:@selector(renderThreadMain) object:nil];
    [_renderThread setThreadPriority:1.0];
    [_renderThread setQualityOfService:NSOperationQualityOfServiceUserInteractive];
    [_renderThread start];
}

- (void)renderThreadMain {
    NSMutableArray *taskBuffer = [[NSMutableArray alloc] init];
    while (YES) {
        @autoreleasepool {
            [taskBuffer removeAllObjects];
            CelestiaRenderViewEvent event = CelestiaRenderViewEventNone;
            BOOL needsDrawn = NO;

            [_condition lock];
            while (!_requestExitThread &&
                   (_event & (CelestiaRenderViewEventCreateRenderContext | CelestiaRenderViewEventUpdateOutputs)) == 0 &&
                   (_suspendedFlag || (_event == CelestiaRenderViewEventNone && !(_contextsCreated && _tasks.count > 0)))) {
                if (_contextsCreated && !_suspendedFlag && [_activeSampleBufferOutput hasPendingFrames]) {
                    if (![_condition waitUntilDate:[NSDate dateWithTimeIntervalSinceNow:0.001]])
                        break;
                } else {
                    [_condition wait];
                }
            }

            BOOL requestExitThread = _requestExitThread;
            event = _event;
            CFTimeInterval targetTimestamp = _pendingTargetTimestamp;
            if (!_suspendedFlag)
                _pendingTargetTimestamp = 0;
            // Servicing output changes must not consume a draw queued during pause.
            _event &= CelestiaRenderViewEventPause | (_suspendedFlag ? CelestiaRenderViewEventDraw : 0);
            if (_suspendedFlag)
                event &= ~CelestiaRenderViewEventDraw;

            BOOL paused = (event & CelestiaRenderViewEventPause) != 0;
            BOOL canRunTasks = _contextsCreated && !_suspendedFlag;
            NSArray *tasks = nil;
            NSUInteger taskCount = canRunTasks ? (paused ? _pauseTaskCount : _tasks.count) : 0;
            if (taskCount > 0) {
                if (taskCount == _tasks.count) {
                    NSMutableArray *queuedTasks = _tasks;
                    _tasks = taskBuffer;
                    taskBuffer = queuedTasks;
                    tasks = queuedTasks;
                } else {
                    NSRange range = NSMakeRange(0, taskCount);
                    tasks = [_tasks subarrayWithRange:range];
                    [_tasks removeObjectsInRange:range];
                }
            }
            NSArray *discardedTasks = nil;
            if (requestExitThread && _tasks.count > 0) {
                discardedTasks = [_tasks copy];
                [_tasks removeAllObjects];
            }

            [_condition unlock];

            if (requestExitThread) {
                if (canRunTasks)
                    [self runTasks:tasks];
                if (paused)
                    [self finishPause];
                if (discardedTasks.count > 0)
                    NSLog(@"Discarding %lu deferred tasks during shutdown", (unsigned long)discardedTasks.count);
                [self clearGL];
                dispatch_sync(dispatch_get_main_queue(), ^{
                    self.contextState = CelestiaRenderViewContextStateEnded;
                });
                break;
            }

            if ((event & CelestiaRenderViewEventCreateRenderContext) != 0) {
                if ([self createRenderContext]) {
                    [_condition lock];
                    _contextsCreated = YES;
                    [_condition unlock];
                    // Main may be waiting for pause; do not make initialization wait for main again.
                    dispatch_async(dispatch_get_main_queue(), ^{
                        self.contextState = CelestiaRenderViewContextStateRenderContextCreated;
                        [self _startObservingViewStateNotifications];
                        [self _checkViewState];
                    });
                }
                else if (_initializationDeferred) {
                    [self _clearGL];
                    _initializationDeferred = NO;
                    dispatch_async(dispatch_get_main_queue(), ^{
                        self.contextState = CelestiaRenderViewContextStateCreationRequested;
                        [self _checkViewState];
                    });
                }
                else {
                    [_condition lock];
                    _requestExitThread = YES;
                    NSArray *discardedTasks = [_tasks copy];
                    [_tasks removeAllObjects];
                    [_condition unlock];
                    if (discardedTasks.count > 0)
                        NSLog(@"Discarding %lu tasks because context creation failed", (unsigned long)discardedTasks.count);
                    [self clearGL];
                    dispatch_sync(dispatch_get_main_queue(), ^{
                        self.contextState = CelestiaRenderViewContextStateFailed;
                    });
                    break;
                }
            }

            if (_contextsCreated) {
                [self updateOutputs];
                if ((event & CelestiaRenderViewEventDraw) != 0 && !paused)
                    needsDrawn = YES;

                [self runTasks:tasks];
            }
            if (paused)
                [self finishPause];

            [_condition lock];
            BOOL canRender = !_suspendedFlag && (_event & CelestiaRenderViewEventPause) == 0 && !_requestExitThread;
            needsDrawn = needsDrawn && canRender;
            [_condition unlock];
            if (needsDrawn) {
                _renderTargetTimestamp = targetTimestamp;
                [self render];
                _renderTargetTimestamp = 0;
            }
            if (canRender && [_activeSampleBufferOutput hasPendingFrames]) {
                [self makeRenderContextCurrent];
                [_activeSampleBufferOutput pollPendingFrames];
            }
        }
    }
    [_condition lock];
    _cleanupFinished = YES;
    NSArray *completions = [_shutdownCompletions copy];
    [_shutdownCompletions removeAllObjects];
    [_condition unlock];
    dispatch_async(dispatch_get_main_queue(), ^{
        for (void (^completion)(void) in completions)
            completion();
    });
}

- (void)runTasks:(NSArray *)tasks {
    if (tasks.count == 0)
        return;
    [self makeRenderContextCurrent];
    for (void (^task)(void) in tasks)
        task();
}

#pragma mark - context creation
- (EGLContext)createEGLContextWithDisplay:(EGLDisplay)display config:(EGLConfig*)config msaa:(BOOL*)msaa {
    EGLint multisampleAttribs[] = {
        EGL_RENDERABLE_TYPE, EGL_OPENGL_ES3_BIT,
        EGL_BLUE_SIZE, 8,
        EGL_GREEN_SIZE, 8,
        EGL_RED_SIZE, 8,
        EGL_DEPTH_SIZE, 0,
        EGL_SAMPLES, 4,
        EGL_SAMPLE_BUFFERS, 1,
        EGL_NONE
    };
    EGLint attribs[] = {
        EGL_RENDERABLE_TYPE, EGL_OPENGL_ES3_BIT,
        EGL_BLUE_SIZE, 8,
        EGL_GREEN_SIZE, 8,
        EGL_RED_SIZE, 8,
        EGL_DEPTH_SIZE, 0,
        EGL_NONE
    };

    EGLConfig configs[64];
    EGLint numConfigs;
    EGLint format;
    if (*msaa) {
        // Try MSAA config first
        if (eglChooseConfig(display, multisampleAttribs, configs, sizeof(configs) / sizeof(EGLConfig), &numConfigs)) {
            for (EGLint i = 0; i < numConfigs; ++i) {
                if (eglGetConfigAttrib(display, configs[i], EGL_NATIVE_VISUAL_ID, &format)) {
                    *config = configs[i];
                    break;
                } else {
                    NSLog(@"eglGetConfigAttrib() returned error %d", eglGetError());
                }
            }
        } else {
            NSLog(@"eglChooseConfig() returned error %d", eglGetError());
        }
    }

    // Fallback to non-MSAA config if MSAA not requested or unavailable
    if (*config == EGL_NO_CONTEXT) {
        if (!eglChooseConfig(display, attribs, configs, sizeof(configs) / sizeof(EGLConfig), &numConfigs)) {
            NSLog(@"eglChooseConfig() returned error %d", eglGetError());
            return EGL_NO_CONTEXT;
        }

        for (EGLint i = 0; i < numConfigs; ++i) {
            if (eglGetConfigAttrib(display, configs[i], EGL_NATIVE_VISUAL_ID, &format)) {
                *config = configs[i];
                break;
            } else {
                NSLog(@"eglGetConfigAttrib() returned error %d", eglGetError());
            }
        }
    }

    if (*config == EGL_NO_CONTEXT) {
        NSLog(@"No suitable EGLConfig found");
        return EGL_NO_CONTEXT;
    }

    EGLint ctxAttribs[] = {
        EGL_CONTEXT_MAJOR_VERSION, 3,
        EGL_CONTEXT_MINOR_VERSION, 0,
#if DEBUG
        EGL_CONTEXT_FLAGS_KHR, EGL_CONTEXT_OPENGL_DEBUG_BIT_KHR,
#endif
        EGL_NONE,
    };

    EGLContext eglContext = eglCreateContext(display, *config, EGL_NO_CONTEXT, ctxAttribs);
    if (eglContext == EGL_NO_CONTEXT) {
        NSLog(@"eglCreateContext() returned error %d", eglGetError());
        return EGL_NO_CONTEXT;
    }
    return eglContext;
}

- (void)createContexts {
    [_condition lock];
    BOOL stopped = _requestExitThread;
    [_condition unlock];
    if (stopped)
        return;
    CGSize size = [self pixelSize];
    if (size.width < 1 || size.height < 1) {
        _contextState = CelestiaRenderViewContextStateCreationRequested;
        return;
    }
    _contextState = CelestiaRenderViewContextStateMainContextCreated;

    [_condition lock];
    _event |= CelestiaRenderViewEventCreateRenderContext;
    [_condition signal];
    [_condition unlock];
}

- (CGSize)pixelSize {
    CGSize size = self.frame.size;
    CGFloat scale = self.layer.contentsScale;
    return CGSizeMake(size.width * scale, size.height * scale);
}

- (BOOL)createRenderContext {
    _display = CelestiaRenderAcquireDisplay();
    if (_display == EGL_NO_DISPLAY)
        return NO;

    _renderContext = [self createEGLContextWithDisplay:_display config:&_renderConfig msaa:&_msaaEnabled];

    if (_msaaEnabled) {
        EGLint numSamples;
        if (eglGetConfigAttrib(_display, _renderConfig, EGL_SAMPLES, &numSamples) && numSamples > 1)
            _sampleCount = (GLsizei)numSamples;
    }

    if (_renderContext == EGL_NO_CONTEXT)
        return NO;

    __block CGSize size;
    __block EGLSurface renderSurface = EGL_NO_SURFACE;
    dispatch_sync(dispatch_get_main_queue(), ^{
        size = [self pixelSize];
        if (size.width >= 1 && size.height >= 1)
            renderSurface = eglCreateWindowSurface(_display, _renderConfig, (__bridge EGLNativeWindowType)(_metalLayer), NULL);
    });
    _renderSurface = renderSurface;
    if (size.width < 1 || size.height < 1) {
        _initializationDeferred = YES;
        return NO;
    }

    if (_renderSurface == EGL_NO_SURFACE) {
        NSLog(@"eglCreateWindowSurface() returned error %d", eglGetError());
        return NO;
    }

    [self makeRenderContextCurrent];
    eglSwapInterval(_display, 0);

#if DEBUG
    const char *extensions = (const char *)glGetString(GL_EXTENSIONS);
    if (extensions != NULL && strstr(extensions, "GL_KHR_debug") != NULL) {
        CelestiaRenderDebugMessageCallbackKHRProc debugMessageCallback = (CelestiaRenderDebugMessageCallbackKHRProc)eglGetProcAddress("glDebugMessageCallbackKHR");
        CelestiaRenderDebugMessageControlKHRProc debugMessageControl = (CelestiaRenderDebugMessageControlKHRProc)eglGetProcAddress("glDebugMessageControlKHR");
        if (debugMessageCallback != NULL) {
            glEnable(GL_DEBUG_OUTPUT_KHR);
            glEnable(GL_DEBUG_OUTPUT_SYNCHRONOUS_KHR);
            debugMessageCallback(CelestiaRenderKHRDebugCallback, NULL);
            if (debugMessageControl != NULL)
                debugMessageControl(GL_DONT_CARE, GL_DONT_CARE, GL_DONT_CARE, 0, NULL, GL_TRUE);
        }
    }
#endif

    return [self setupGL:size];
}

#pragma mark - internal implementation
- (BOOL)setupGL:(CGSize)size {
    _didPrepareGL = YES;
    return [_delegate _prepareGL:size samples:(NSInteger)_sampleCount];
}

- (void)_drawGL:(CGSize)size
{

    id<CelestiaRenderViewDelegate> delegate = _delegate;
    if ([delegate respondsToSelector:@selector(_drawGL:targetTimestamp:)])
        [delegate _drawGL:size targetTimestamp:_renderTargetTimestamp];
    else
        [delegate _drawGL:size];

}

#pragma mark - clear
- (void)clearGL {
    [_condition lock];
    _cleanupStarted = YES;
    __block id<CelestiaRenderViewDelegate> delegate = _cleanupDelegate ?: _delegate;
    _cleanupDelegate = nil;
    _mirroringTarget = nil;
    _sampleBufferOutput = nil;
    [_condition unlock];
    if (_activeSampleBufferOutput != nil) {
        [self makeRenderContextCurrent];
        [_activeSampleBufferOutput clear];
        _activeSampleBufferOutput = nil;
    }
    if (_activeMirroringTarget != nil) {
        [self makeRenderContextCurrent];
        [_activeMirroringTarget clear];
        _activeMirroringTarget = nil;
    }
    if (_didPrepareGL) {
        [self makeRenderContextCurrent];
        [delegate _clearGL];
    }

    [self _clearGL];
    dispatch_async(dispatch_get_main_queue(), ^{
        delegate = nil;
    });
}

- (void)_clearGL {
    BOOL canUseContext = _renderContext != NULL;
    canUseContext = canUseContext && _renderSurface != EGL_NO_SURFACE;
    if (canUseContext) {
        [self makeRenderContextCurrent];
        glFlush();
    }
    [self destroyRenderContext];

    dispatch_sync(dispatch_get_main_queue(), ^{
        [self _stopObservingViewStateNotifications];
    });
}

- (void)destroyRenderContext {
    if (_renderSurface != EGL_NO_SURFACE) {
        eglDestroySurface(_display, _renderSurface);
        _renderSurface = EGL_NO_SURFACE;
    }

    if (_renderContext != EGL_NO_CONTEXT) {
        eglMakeCurrent(_display, EGL_NO_SURFACE, EGL_NO_SURFACE, EGL_NO_CONTEXT);
        eglDestroyContext(_display, _renderContext);
        _renderContext = EGL_NO_CONTEXT;
    }

    if (_display != EGL_NO_DISPLAY) {
        CelestiaRenderReleaseDisplay(_display);
        _display = EGL_NO_DISPLAY;
    }
    _renderConfig = NULL;
}

#pragma mark - view checker
- (void)setRendersWhileOffscreen:(BOOL)rendersWhileOffscreen {
    NSAssert(NSThread.isMainThread, @"Offscreen rendering must be configured on main");
    _rendersWhileOffscreen = rendersWhileOffscreen;
    [self _checkViewState];
}

- (BOOL)_allowsOffscreenRendering {
    return self.rendersWhileOffscreen;
}

- (void)_startObservingViewStateNotifications {
    if (_isObservingNotifications)
        return;

    NSNotificationCenter *center = [NSNotificationCenter defaultCenter];
#if TARGET_OS_OSX
    [center addObserver:self selector:@selector(_checkViewState) name:NSViewFrameDidChangeNotification object:self];
    [center addObserver:self selector:@selector(_handleWindowOcclusionStateChanged:) name:NSWindowDidChangeOcclusionStateNotification object:nil];
#else
    [center addObserver:self selector:@selector(_checkViewState) name:UIApplicationWillEnterForegroundNotification object:nil];
    [center addObserver:self selector:@selector(_checkViewState) name:UIApplicationDidEnterBackgroundNotification object:nil];
#endif
    _isObservingNotifications = YES;
}

- (void)_stopObservingViewStateNotifications {
    if (!_isObservingNotifications)
        return;

    NSNotificationCenter *center = [NSNotificationCenter defaultCenter];
#if TARGET_OS_OSX
    [center removeObserver:self name:NSViewFrameDidChangeNotification object:self];
    [center removeObserver:self name:NSWindowDidChangeOcclusionStateNotification object:self];
#else
    [center removeObserver:self name:UIApplicationWillEnterForegroundNotification object:nil];
    [center removeObserver:self name:UIApplicationDidEnterBackgroundNotification object:nil];
#endif
    _isObservingNotifications = NO;
}

- (void)_checkViewState {
    if (_contextState == CelestiaRenderViewContextStateCreationRequested)
        [self createContexts];
    if (_contextState != CelestiaRenderViewContextStateRenderContextCreated)
        return;

    CGSize frameSize = self.frame.size;
    BOOL shouldRender = frameSize.width > 0.0f && frameSize.height > 0.0f && !self.isHidden && self.window;
#if !TARGET_OS_OSX
    shouldRender = shouldRender && ([[UIApplication sharedApplication] applicationState] != UIApplicationStateBackground);
#else
    shouldRender = shouldRender && ([[self window] occlusionState] & NSWindowOcclusionStateVisible);
#endif

    CGFloat scale = self.layer.contentsScale;
    CGSize newSize = CGSizeMake(frameSize.width * scale, frameSize.height * scale);

    if (@available(iOS 18.0, tvOS 18.0, macOS 15.0, *)) {
        os_unfair_lock_lock_with_flags(&_renderLock, OS_UNFAIR_LOCK_FLAG_ADAPTIVE_SPIN);
    } else {
        os_unfair_lock_lock(&_renderLock);
    }
    _drawableSize = newSize;
    _shouldPresent = shouldRender;
    BOOL wasRenderable = _shouldRender;
    _shouldRender = shouldRender || ([self _allowsOffscreenRendering] && frameSize.width > 0 && frameSize.height > 0);
    BOOL renderable = _shouldRender;
    os_unfair_lock_unlock(&_renderLock);
    if (renderable != wasRenderable) {
        id<CelestiaRenderViewDelegate> delegate = _delegate;
        if ([delegate respondsToSelector:@selector(_renderabilityChanged:)])
            [delegate _renderabilityChanged:renderable];
    }
}

#if !TARGET_OS_OSX
- (void)didMoveToWindow {
    [super didMoveToWindow];
    [self _checkViewState];
}

- (void)layoutSubviews {
    [super layoutSubviews];

    [self _checkViewState];
}
#else
- (void)viewDidMoveToWindow {
    [super viewDidMoveToWindow];
    [self _checkViewState];
}

- (void)setFrameSize:(NSSize)size {
    [super setFrameSize:size];
    [self _checkViewState];
}
#endif

- (void)setContentScaleFactor:(CGFloat)contentScaleFactor {
#if TARGET_OS_OSX
    self.layer.contentsScale = contentScaleFactor;
#else
    [super setContentScaleFactor:contentScaleFactor];
#endif

    [self _checkViewState];
}

#if TARGET_OS_OSX
- (void)_handleWindowOcclusionStateChanged:(NSNotification *)notification
{
    if ([notification object] != [self window]) return;

    [self _checkViewState];
}
#endif

- (void)setHidden:(BOOL)hidden {
    [super setHidden:hidden];

    [self _checkViewState];
}

#if !TARGET_OS_OSX
- (void)willMoveToWindow:(UIWindow *)newWindow {
    [super willMoveToWindow:newWindow];
#else
- (void)viewWillMoveToWindow:(NSWindow *)newWindow {
    [super viewWillMoveToWindow:newWindow];
#endif
    if (newWindow && _contextState == CelestiaRenderViewContextStateNone) {
        _contextState = CelestiaRenderViewContextStateCreationRequested;
        [self createContexts];
    }

    [self _checkViewState];
    [_delegate _viewWillMoveToWindow:newWindow];
}

@end

#endif
