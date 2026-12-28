//
//  CelestiaRenderExecutor+Private.h
//  CelestiaRender
//
//  Created by Levin Li on 2023/1/10.
//

#import <TargetConditionals.h>

#if !TARGET_OS_VISION

#import "CelestiaRenderExecutor.h"

@class CelestiaRenderView;

NS_ASSUME_NONNULL_BEGIN

@interface CelestiaRenderExecutor ()

@property (nonatomic, weak) CelestiaRenderView *view;

@end

NS_ASSUME_NONNULL_END

#endif
