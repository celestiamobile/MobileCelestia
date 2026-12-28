//
//  Copyright (c) Levin Li. All rights reserved.
//  Licensed under the MIT License.
//

#import <TargetConditionals.h>

#if !TARGET_OS_VISION

#include <epoxy/gl.h>

#import "AsyncGLView.h"

@import QuartzCore;

@import libEGL;

@interface AsyncGLMirroringTarget : NSObject
@property (nonatomic, strong, readonly) CALayer *layer;
+ (Class)layerClass;
- (instancetype)initWithLayer:(CALayer *)layer;
- (void)updateSize:(CGSize)size visible:(BOOL)visible;
- (BOOL)drawFromFramebuffer:(GLuint)framebuffer size:(CGSize)size display:(EGLDisplay)display config:(EGLConfig)config context:(EGLContext)context sourceSurface:(EGLSurface)sourceSurface;
- (void)clear;
@end

#if TARGET_OS_OSX
@interface AsyncGLMirroringView : NSView
#else
@interface AsyncGLMirroringView : UIView
#endif
@property (nonatomic, strong, readonly) AsyncGLMirroringTarget *target;
@end

#endif
