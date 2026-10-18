// CelestiaAppCore+Event.h
//
// Copyright (C) 2025, Celestia Development Team
//
// This program is free software; you can redistribute it and/or
// modify it under the terms of the GNU General Public License
// as published by the Free Software Foundation; either version 2
// of the License, or (at your option) any later version.

#import <CelestiaCore/CelestiaAppCore.h>
#include <simd/types.h>

NS_ASSUME_NONNULL_BEGIN

typedef NS_OPTIONS(NSUInteger, CelestiaEventModifier) {
    CelestiaEventModifierTouch = 0x40,
} NS_SWIFT_NAME(EventModifier);

typedef NS_ENUM(NSInteger, CelestiaInteractionPhase) {
    CelestiaInteractionPhaseBegin = 0,
    CelestiaInteractionPhaseUpdate = 1,
    CelestiaInteractionPhaseEnd = 2,
    CelestiaInteractionPhaseCancel = 3,
} NS_SWIFT_NAME(InteractionPhase);

@interface CelestiaAppCore (Event)

// MARK: Mouse events
- (void)interactionUpdate:(CelestiaInteractionPhase)phase timestamp:(NSTimeInterval)timestamp inputAge:(NSTimeInterval)inputAge;
- (void)mouseButtonCancel:(CGPoint)location modifiers:(NSUInteger)modifiers buttons:(CelestiaMouseButton)buttons NS_SWIFT_NAME(mouseButtonCancel(at:modifiers:with:));
- (void)mouseButtonUp:(CGPoint)location modifiers:(NSUInteger)modifiers buttons:(CelestiaMouseButton)buttons NS_SWIFT_NAME(mouseButtonUp(at:modifiers:with:));
- (void)mouseButtonDown:(CGPoint)location modifiers:(NSUInteger)modifiers buttons:(CelestiaMouseButton)buttons NS_SWIFT_NAME(mouseButtonDown(at:modifiers:with:));
- (void)mouseDragged:(CGPoint)location NS_SWIFT_NAME(mouseDragged(to:));
- (void)mouseMove:(CGPoint)offset modifiers:(NSUInteger)modifiers buttons:(CelestiaMouseButton)buttons NS_SWIFT_NAME(mouseMove(by:modifiers:with:));
- (void)mouseWheel:(CGFloat)motion modifiers:(NSUInteger)modifiers NS_SWIFT_NAME(mouseWheel(by:modifiers:));

// MARK: Lua touch events
- (BOOL)hasLuaTouchRegionAt:(CGPoint)location NS_SWIFT_NAME(hasLuaTouchRegion(at:));
- (BOOL)touchDownWithId:(NSInteger)touchId at:(CGPoint)location NS_SWIFT_NAME(touchDown(id:at:));
- (BOOL)touchMoveWithId:(NSInteger)touchId at:(CGPoint)location NS_SWIFT_NAME(touchMove(id:at:));
- (BOOL)touchUpWithId:(NSInteger)touchId at:(CGPoint)location cancelled:(BOOL)cancelled NS_SWIFT_NAME(touchUp(id:at:cancelled:));

// MARK: Key events
- (void)keyUp:(nullable NSString *)input modifiers:(NSUInteger)modifiers NS_SWIFT_NAME(keyUp(with:modifiers:));
- (void)keyDown:(nullable NSString *)input modifiers:(NSUInteger)modifiers NS_SWIFT_NAME(keyDown(with:modifiers:));
- (void)keyUp:(NSInteger)input;
- (void)keyDown:(NSInteger)input;
- (void)charEnter:(char)input;

// MARK: Joystick events
- (void)joystickButtonUp:(CelestiaJoystickButton)button;
- (void)joystickButtonDown:(CelestiaJoystickButton)button;
- (void)joystickAxis:(CelestiaJoystickAxis)axis amount:(float)amount;

- (void)pinchUpdate:(CGPoint)focus scale:(CGFloat)scale zoomFOV:(BOOL)zoomFOV;
- (void)rotateUpdate:(CGPoint)focus rotation:(CGFloat)rotation orbit:(BOOL)orbit;
- (void)panUpdate:(CGPoint)focus offset:(CGPoint)offset orbit:(BOOL)orbit begin:(BOOL)begin;

- (void)pinchUpdate:(simd_float3)focus scale:(CGFloat)scale;

@end

NS_ASSUME_NONNULL_END
