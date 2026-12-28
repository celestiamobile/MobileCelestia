//
//  AsyncGLExecutor+Private.h
//  AsyncGL
//
//  Created by Levin Li on 2023/1/10.
//

#import <TargetConditionals.h>

#if !TARGET_OS_VISION

#import "AsyncGLExecutor.h"

@class AsyncGLView;

NS_ASSUME_NONNULL_BEGIN

@interface AsyncGLExecutor ()

@property (nonatomic, weak) AsyncGLView *view;

@end

NS_ASSUME_NONNULL_END

#endif
