//
//  Copyright (c) Levin Li. All rights reserved.
//  Licensed under the MIT License.
//

#import <TargetConditionals.h>

#if !TARGET_OS_VISION

#import "AsyncGLView.h"

NS_ASSUME_NONNULL_BEGIN

@protocol AsyncGLViewDelegate <NSObject>

- (BOOL)_prepareGL:(CGSize)size samples:(NSInteger)samples;
- (void)_drawGL:(CGSize)size;
- (void)_clearGL;
#if !TARGET_OS_OSX
- (void)_viewWillMoveToWindow:(nullable UIWindow *)window;
#else
- (void)_viewWillMoveToWindow:(nullable NSWindow *)window;
#endif

@optional
- (void)_drawGL:(CGSize)size targetTimestamp:(CFTimeInterval)targetTimestamp;
- (void)_renderabilityChanged:(BOOL)renderable;

@end

@interface AsyncGLView ()

@property (nonatomic) BOOL msaaEnabled;
@property (nonatomic, weak) id<AsyncGLViewDelegate> delegate;

@property (nonatomic, readonly) NSThread *renderThread;

- (void)commonSetup;
- (void)requestRender;
- (void)requestRenderWithTargetTimestamp:(CFTimeInterval)targetTimestamp;
- (void)enqueueTask:(void(^)(void))task;
- (void)enqueueTask:(void(^)(void))task requiringActiveContext:(BOOL)requiresActiveContext;
- (void)render;
- (void)clear;
- (void)clearWithDelegate:(nullable id<AsyncGLViewDelegate>)delegate;
- (void)clearWithDelegate:(nullable id<AsyncGLViewDelegate>)delegate completion:(void (^ _Nullable)(void))completion;
- (void)pause;
- (void)resume;
// Override only in isolated hosts investigating PiP background GPU behavior.
- (BOOL)_allowsOffscreenRendering;
- (void)_checkViewState;
- (void)makeRenderContextCurrent;
- (void)prepareForDrawing:(void (NS_NOESCAPE ^ _Nullable)(void))draw resolve:(void (NS_NOESCAPE ^ _Nullable)(void))resolve NS_SWIFT_NONISOLATED;

@end

NS_ASSUME_NONNULL_END

#endif
