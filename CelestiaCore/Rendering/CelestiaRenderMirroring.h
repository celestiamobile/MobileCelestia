//
//  Copyright (c) Levin Li. All rights reserved.
//  Licensed under the MIT License.
//

#import <TargetConditionals.h>

#if !TARGET_OS_VISION

#include <epoxy/gl.h>

#import "CelestiaRenderView.h"

@import QuartzCore;

@import libEGL;

@interface CelestiaRenderMirroringTarget : NSObject
@property (nonatomic, strong, readonly) CALayer *layer;
+ (Class)layerClass;
- (instancetype)initWithLayer:(CALayer *)layer;
- (void)updateSize:(CGSize)size visible:(BOOL)visible;
- (BOOL)drawFromFramebuffer:(GLuint)framebuffer size:(CGSize)size display:(EGLDisplay)display config:(EGLConfig)config context:(EGLContext)context sourceSurface:(EGLSurface)sourceSurface;
- (void)clear;
@end

#if TARGET_OS_OSX
@interface CelestiaRenderMirroringView : NSView
#else
@interface CelestiaRenderMirroringView : UIView
#endif
@property (nonatomic, strong, readonly) CelestiaRenderMirroringTarget *target;
@end

#endif
