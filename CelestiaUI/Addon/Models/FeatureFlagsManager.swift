// FeatureFlagsManager.swift
//
// Copyright (C) 2025, Celestia Development Team
//
// This program is free software; you can redistribute it and/or
// modify it under the terms of the GNU General Public License
// as published by the Free Software Foundation; either version 2
// of the License, or (at your option) any later version.

import CelestiaFoundation
import Foundation

public final class FeatureFlagsManager: @unchecked Sendable {
    enum Override: Int {
        case server, on, off
    }

    static let labFlags: [(name: String, key: UserDefaultsKey)] = [
        ("systemFonts", .labSystemFonts),
        ("interactionInertia", .labInteractionInertia),
        ("sheetCloseButton", .labSheetCloseButton),
        ("meshLod", .labMeshLod),
        ("reverseZ", .labReverseZ),
        ("diffractionSpikes", .labDiffractionSpikes),
        ("lensFlare", .labLensFlare)
    ]
    private static let flagKeys = ["dummy"] + labFlags.map { $0.name }

    @MainActor private static var launchFlags: FeatureFlags?
    @MainActor private(set) static var labVisible = false

    private static let storageKey = "FeatureFlagsData"
    private static let deviceIDKey = "FeatureFlagsDeviceID"

    private let requestHandler: RequestHandler
    private let userDefaults: UserDefaults
    private let platform: String
    private let bundle: Bundle

    public init(requestHandler: RequestHandler, userDefaults: UserDefaults, platform: String, bundle: Bundle) {
        self.requestHandler = requestHandler
        self.userDefaults = userDefaults
        self.platform = platform
        self.bundle = bundle
    }

    public func update(language: String) async {
        do {
            let result = try await requestHandler.getFeatureFlags(platform: platform, language: language, version: bundle.shortVersion)

            let deviceId: String
            if let stored = userDefaults.string(forKey: Self.deviceIDKey) {
                deviceId = stored
            } else {
                let newId = UUID().uuidString
                userDefaults.set(newId, forKey: Self.deviceIDKey)
                deviceId = newId
            }

            var evaluated = [String: Bool]()
            for key in Self.flagKeys {
                guard let progress = result[key] else { continue }
                let combined = deviceId + key
                let seed = Double(stableHash(combined)) / Double(UInt64.max)
                evaluated[key] = seed < progress
            }

            var json = [String: Any]()
            for key in Self.flagKeys {
                json[key] = evaluated[key] ?? false
            }
            if let data = try? JSONSerialization.data(withJSONObject: json),
               let jsonString = String(data: data, encoding: .utf8) {
                userDefaults.set(jsonString, forKey: Self.storageKey)
            }
        } catch {}
    }

    @MainActor public func flagsAtLaunch() -> FeatureFlags {
        if let flags = Self.launchFlags { return flags }
        Self.labVisible = userDefaults.bool(forKey: UserDefaultsKey.labUnlocked.rawValue)
        let flags = get()
        Self.launchFlags = flags
        return flags
    }

    public func get() -> FeatureFlags {
        var json = [String: Any]()
        if let jsonString = userDefaults.string(forKey: Self.storageKey),
           let data = jsonString.data(using: .utf8),
           let stored = try? JSONSerialization.jsonObject(with: data) as? [String: Any] {
            json = stored
        }
        for flag in Self.labFlags {
            let value = Override(rawValue: userDefaults.integer(forKey: flag.key.rawValue)) ?? .server
            if value != .server {
                json[flag.name] = value == .on
            }
        }
        return FeatureFlags(
            dummy: json["dummy"] as? Bool ?? false,
            systemFonts: json["systemFonts"] as? Bool ?? false,
            interactionInertia: json["interactionInertia"] as? Bool ?? false,
            sheetCloseButton: json["sheetCloseButton"] as? Bool ?? false,
            meshLod: json["meshLod"] as? Bool ?? false,
            reverseZ: json["reverseZ"] as? Bool ?? false,
            diffractionSpikes: json["diffractionSpikes"] as? Bool ?? false,
            lensFlare: json["lensFlare"] as? Bool ?? false
        )
    }

    private func stableHash(_ string: String) -> UInt64 {
        var hash: UInt64 = 5381
        for byte in string.utf8 {
            hash = (hash &* 33) &+ UInt64(byte)
        }
        return hash
    }
}
