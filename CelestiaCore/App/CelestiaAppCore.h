// CelestiaAppCore.h
//
// Copyright (C) 2025, Celestia Development Team
//
// This program is free software; you can redistribute it and/or
// modify it under the terms of the GNU General Public License
// as published by the Free Software Foundation; either version 2
// of the License, or (at your option) any later version.


#import <Foundation/Foundation.h>
#import <CoreGraphics/CGGeometry.h>
#include <simd/types.h>

@class CelestiaSimulation;
@class CelestiaSelection;
@class CelestiaDestination;
@class CelestiaAppState;

NS_SWIFT_SENDABLE
typedef NS_OPTIONS(NSUInteger, CelestiaMouseButton) {
    CelestiaMouseButtonLeft = 1 << 0,
    CelestiaMouseButtonMiddle = 1 << 1,
    CelestiaMouseButtonRight = 1 << 2,
} NS_SWIFT_NAME(MouseButton);

typedef NS_ENUM(NSUInteger, CelestiaCursorShape) {
    CelestiaCursorShapeArrow            = 0,
    CelestiaCursorShapeUpArrow          = 1,
    CelestiaCursorShapeCross            = 2,
    CelestiaCursorShapeInvertedCross    = 3,
    CelestiaCursorShapeWait             = 4,
    CelestiaCursorShapeBusy             = 5,
    CelestiaCursorShapeIbeam            = 6,
    CelestiaCursorShapeSizeVer          = 7,
    CelestiaCursorShapeSizeHor          = 8,
    CelestiaCursorShapeSizeBDiag        = 9,
    CelestiaCursorShapeSizeFDiag        = 10,
    CelestiaCursorShapeSizeAll          = 11,
    CelestiaCursorShapeSplitV           = 12,
    CelestiaCursorShapeSplitH           = 13,
    CelestiaCursorShapePointingHand     = 14,
    CelestiaCursorShapeForbidden        = 15,
    CelestiaCursorShapeWhatsThis        = 16,
} NS_SWIFT_NAME(CursorShape);

typedef NS_ENUM(NSUInteger, CelestiaJoystickAxis) {
    CelestiaJoystickAxisX           = 0,
    CelestiaJoystickAxisY           = 1,
    CelestiaJoystickAxisZ           = 2,
    CelestiaJoystickAxisRightX      = 3,
    CelestiaJoystickAxisRightY      = 4,
    CelestiaJoystickAxisRightZ      = 5,
} NS_SWIFT_NAME(JoystickAxis);

typedef NS_ENUM(NSUInteger, CelestiaJoystickButton) {
    CelestiaJoystickButton1           = 0,
    CelestiaJoystickButton2           = 1,
    CelestiaJoystickButton3           = 2,
    CelestiaJoystickButton4           = 3,
    CelestiaJoystickButton5           = 4,
    CelestiaJoystickButton6           = 5,
    CelestiaJoystickButton7           = 6,
    CelestiaJoystickButton8           = 7,
    CelestiaJoystickButton9           = 8,
    CelestiaJoystickButton10          = 9,
} NS_SWIFT_NAME(JoystickButton);

typedef NS_ENUM(NSUInteger, CelestiaScreenshotFileType) {
    CelestiaScreenshotFileTypeJPEG      = 1,
    CelestiaScreenshotFileTypePNG       = 4,
} NS_SWIFT_NAME(ScreenshotFileType);

typedef NS_ENUM(NSInteger, CelestiaScriptRunMode) {
    CelestiaScriptRunModeReplace      = 0,
    CelestiaScriptRunModeConcurrent   = 1,
    CelestiaScriptRunModeDefault      = 2,
} NS_SWIFT_NAME(ScriptRunMode);

typedef NS_ENUM(NSUInteger, CelestiaRendererFontStyle) {
    CelestiaRendererFontStyleNormal          = 0,
    CelestiaRendererFontStyleLarge           = 1,
} NS_SWIFT_NAME(RendererFontStyle);

typedef NS_OPTIONS(NSUInteger, CelestiaWatcherFlags) {
    CelestiaWatcherFlagsLabelFlagsChanged       = 1,
    CelestiaWatcherFlagsRenderFlagsChanged      = 2,
    CelestiaWatcherFlagsVerbosityLevelChanged   = 4,
    CelestiaWatcherFlagsTimeZoneChanged         = 8,
    CelestiaWatcherFlagsAmbientLightChanged     = 16,
    CelestiaWatcherFlagsFaintestChanged         = 32,
    CelestiaWatcherFlagsHistoryChanged          = 64,
    CelestiaWatcherFlagsTextEnterModeChanged    = 128,
    CelestiaWatcherFlagsGalaxyLightGainChanged  = 256,
} NS_SWIFT_NAME(WatcherFlags);

typedef NS_ENUM(NSUInteger, CelestiaTextEnterMode) {
    CelestiaTextEnterModeNormal         = 0,
    CelestiaTextEnterModeAutoComplete   = 1,
    CelestiaTextEnterModePassToScript   = 2,
} NS_SWIFT_NAME(TextEnterMode);

typedef NS_OPTIONS(NSUInteger, CelestiaOverlayElements) {
    CelestiaOverlayElementTime      = 1 << 0,
    CelestiaOverlayElementVelocity  = 1 << 1,
    CelestiaOverlayElementSelection = 1 << 2,
    CelestiaOverlayElementFrame     = 1 << 2,
} NS_SWIFT_NAME(OverlayElements);

NS_ASSUME_NONNULL_BEGIN

NS_SWIFT_NAME(AppCoreDelegate)
@protocol CelestiaAppCoreDelegate <NSObject>

- (void)celestiaAppCoreFatalErrorHappened:(NSString *)error;
- (void)celestiaAppCoreCursorShapeChanged:(CelestiaCursorShape)shape;
- (void)celestiaAppCoreWatchedFlagsDidChange:(CelestiaWatcherFlags)changedFlags;
- (BOOL)celestiaAppCoreRequestSystemAccessForScript:(NSString *)path
    NS_SWIFT_NAME(requestSystemAccess(scriptPath:));
- (void (^ _Nullable)(void))celestiaAppCoreRequestTextForScript:(NSString *)path
                                                         title:(NSString *)title
                                                       message:(NSString *)message
                                                   placeholder:(NSString *)placeholder
                                                       initial:(NSString *)initial
                                                    completion:(void (^)(NSString * _Nullable))completion
    NS_SWIFT_NAME(requestText(scriptPath:title:message:placeholder:initial:completion:))
    __attribute__((swift_attr("@MainActor")));

@end

NS_SWIFT_NAME(AppCoreContextMenuHandler)
@protocol CelestiaAppCoreContextMenuHandler <NSObject>
- (void)celestiaAppCoreCursorDidRequestContextMenuAtPoint:(CGPoint)location withSelection:(CelestiaSelection *)selection;
@end

NS_SWIFT_NAME(AppCore)
@interface CelestiaAppCore : NSObject

@property (nonatomic, readonly, getter=isInitialized) BOOL initialized;

@property (nonatomic, weak, nullable) id<CelestiaAppCoreDelegate> delegate;
@property (nonatomic, weak, nullable) id<CelestiaAppCoreContextMenuHandler> contextMenuHandler;
@property (nonatomic, readonly) CGSize size;
@property (nonatomic) NSInteger screenDPI;
@property (nonatomic) CGFloat textScaleFactor;

@property (nonatomic, readonly) CelestiaAppState *state;

// MARK: Initilalization

- (instancetype)init;

+ (NSInteger)apiVersion;
+ (BOOL)initGL;

- (BOOL)startSimulationWithConfigFileName:(nullable NSString *)configFileName extraDirectories:(nullable NSArray<NSString *> *)extraDirectories progressReporter:(void (NS_NOESCAPE ^)(NSString *))reporter NS_SWIFT_NAME(startSimulation(configFileName:extraDirectories:progress:));

- (BOOL)startSimulationWithConfigFileName:(nullable NSString *)configFileName extraDirectories:(nullable NSArray<NSString *> *)extraDirectories luaHooks:(nullable NSArray<NSString *> *)luaHooks progressReporter:(void (NS_NOESCAPE ^)(NSString *))reporter NS_SWIFT_NAME(startSimulation(configFileName:extraDirectories:luaHooks:progress:));

- (BOOL)startSimulationWithConfigFileName:(nullable NSString *)configFileName extraDirectories:(nullable NSArray<NSString *> *)extraDirectories luaHooks:(nullable NSArray<NSString *> *)luaHooks meshLod:(BOOL)meshLod progressReporter:(void (NS_NOESCAPE ^)(NSString *))reporter NS_SWIFT_NAME(startSimulation(configFileName:extraDirectories:luaHooks:meshLod:progress:));

- (BOOL)startRendererWithShadowMapSize:(NSInteger)shadowMapSize samples:(NSInteger)samples systemFonts:(BOOL)systemFonts NS_SWIFT_NAME(startRenderer(shadowMapSize:samples:systemFonts:));

- (void)setStartURL:(nullable NSString *)startURL;
- (void)start;
- (void)start:(NSDate *)date NS_SWIFT_NAME(start(at:));

- (void)runDemo;

// MARK: Drawing

- (void)draw;
- (void)tick;
- (void)tick:(NSTimeInterval)elapsedTime;
+ (void)finish;
- (void)resize:(CGSize)size NS_SWIFT_NAME(resize(to:));
- (void)setPhysicalSize:(CGSize)size;
- (void)setSceneDepthRequired:(BOOL)required;
- (void)setSafeAreaInsetsWithLeft:(CGFloat)left top:(CGFloat)top right:(CGFloat)right bottom:(CGFloat)bottom NS_SWIFT_NAME(setSafeAreaInsets(left:top:right:bottom:));
- (void)setHudFont:(NSString *)fontPath collectionIndex:(NSInteger)collectionIndex fontSize:(NSInteger)fontSize;
- (void)setHudTitleFont:(NSString *)fontPath collectionIndex:(NSInteger)collectionIndex fontSize:(NSInteger)fontSize;
- (void)setRendererFont:(NSString *)fontPath collectionIndex:(NSInteger)collectionIndex fontSize:(NSInteger)fontSize fontStyle:(CelestiaRendererFontStyle)fontStyle;
- (void)setPickTolerance:(CGFloat)pickTolerance;

// MARK: Other
@property (readonly) NSString *currentURL;
@property CelestiaTextEnterMode textEnterMode;

@property (readonly) NSArray<CelestiaDestination *> *destinations;

- (void)runScript:(NSString *)path NS_SWIFT_NAME(runScript(at:));
- (void)runScript:(NSString *)path mode:(CelestiaScriptRunMode)mode NS_SWIFT_NAME(runScript(at:mode:));
- (void)cancelScript;
- (void)goToURL:(NSString *)url NS_SWIFT_NAME(go(to:));

- (BOOL)screenshot:(NSString *)filePath withFileSize:(CelestiaScreenshotFileType)type NS_SWIFT_NAME(screenshot(to:type:));

@property (class, readonly) NSString *language;

+ (void)setUpLocale;
+ (void)setLocaleDirectory:(NSString *)localeDirectory;

// MARK: Simulation
@property (readonly) CelestiaSimulation *simulation;

- (void)setHudMessagesEnabled:(BOOL)enabled;
- (void)enableSelectionPointer;
- (void)disableSelectionPointer;
- (void)setHudOverlayImageEnabled:(BOOL)enabled;

- (NSString *)currentMessageText;

- (void)setCustomPerspectiveProjectionLeft:(float)left right:(float)right top:(float)top bottom:(float)bottom nearZ:(float)nearZ farZ:(float)farZ;
- (void)setCameraTransform:(simd_float4x4)cameraTransform;

- (void)touchDown:(simd_float3)focus;
- (void)touchMove:(simd_float3)focus from:(simd_double3)from to:(simd_double3)to;
- (void)touchUp:(simd_float3)focus;

@end

NS_ASSUME_NONNULL_END
