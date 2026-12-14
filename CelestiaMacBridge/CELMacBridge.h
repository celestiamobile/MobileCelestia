// CELMacBridge.h
//
// Copyright (C) 2025, Celestia Development Team
//
// This program is free software; you can redistribute it and/or
// modify it under the terms of the GNU General Public License
// as published by the Free Software Foundation; either version 2
// of the License, or (at your option) any later version.

#import <AppKit/AppKit.h>

NS_ASSUME_NONNULL_BEGIN

@interface CELMacBridge : NSObject

+ (CGFloat)catalystScaleFactor;
+ (CGPoint)currentMouseLocation;
+ (BOOL)isOptionKeyPressed;
+ (nullable id)nsWindowForUIWindow:(id)uiWindow;
+ (void)disableRestorationForNSWindow:(NSWindow *)window;
+ (void)openFolder:(NSURL *)folderURL;
+ (void)terminateApp;

@end

NS_ASSUME_NONNULL_END
