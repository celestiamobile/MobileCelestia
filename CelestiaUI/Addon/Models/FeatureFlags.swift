// FeatureFlags.swift
//
// Copyright (C) 2025, Celestia Development Team
//
// This program is free software; you can redistribute it and/or
// modify it under the terms of the GNU General Public License
// as published by the Free Software Foundation; either version 2
// of the License, or (at your option) any later version.

import Foundation

public struct FeatureFlags: Sendable {
    public let dummy: Bool
    public let systemFonts: Bool
    public let interactionInertia: Bool
    public let sheetCloseButton: Bool
    public let meshLod: Bool
    public let reverseZ: Bool
    public let diffractionSpikes: Bool
    public let lensFlare: Bool

    public init(
        dummy: Bool = false,
        systemFonts: Bool = false,
        interactionInertia: Bool = false,
        sheetCloseButton: Bool = false,
        meshLod: Bool = false,
        reverseZ: Bool = false,
        diffractionSpikes: Bool = false,
        lensFlare: Bool = false
    ) {
        self.dummy = dummy
        self.systemFonts = systemFonts
        self.interactionInertia = interactionInertia
        self.sheetCloseButton = sheetCloseButton
        self.meshLod = meshLod
        self.reverseZ = reverseZ
        self.diffractionSpikes = diffractionSpikes
        self.lensFlare = lensFlare
    }
}
