// MobileCelestiaTests.swift
//
// Copyright (C) 2025, Celestia Development Team
//
// This program is free software; you can redistribute it and/or
// modify it under the terms of the GNU General Public License
// as published by the Free Software Foundation; either version 2
// of the License, or (at your option) any later version.

import XCTest
@testable import CelestiaUI

class CelestiaMobileTests: XCTestCase {

    func testDistributionUsesBuildConfigurationAndOptionalStorefrontRegion() {
        switch AppDistribution.base {
        case "appStore":
            XCTAssertEqual(AppDistribution.value(regionCode: nil), "appStore")
            XCTAssertEqual(AppDistribution.value(regionCode: "USA"), "appStore.USA")
            XCTAssertEqual(AppDistribution.value(regionCode: "GBR"), "appStore.GBR")
            for region in ["", "US", "usa", "U1A"] {
                XCTAssertEqual(AppDistribution.value(regionCode: region), "appStore")
            }
        case "sideload":
            XCTAssertEqual(AppDistribution.value(regionCode: nil), "sideload")
            XCTAssertEqual(AppDistribution.value(regionCode: "USA"), "sideload")
        default:
            XCTFail("Unexpected build distribution: \(AppDistribution.base)")
        }
    }

    @MainActor
    func testInAppURLsIncludeDistributionWithoutChangingShareURLs() {
        for url in [
            URL.fromGuide(guideItemID: "test", language: "en"),
            URL.fromGuideShort(path: "/help/welcome", language: "en"),
            URL.fromAddon(addonItemID: "test", language: "en"),
        ] {
            let components = URLComponents(url: url, resolvingAgainstBaseURL: false)!
            XCTAssertEqual(
                components.queryItems?.first(where: { $0.name == "distribution" })?.value,
                AppDistribution.base)
            let updated = URLComponents(
                url: url.withDistribution("appStore.USA"), resolvingAgainstBaseURL: false)!
            XCTAssertEqual(
                updated.queryItems?.filter { $0.name == "distribution" }.map(\.value),
                ["appStore.USA"])
            XCTAssertEqual(
                updated.queryItems?.first(where: { $0.name == "lang" })?.value, "en")
        }
        let shareURL = URL.fromAddonForSharing(addonItemID: "test", language: "en")
        XCTAssertEqual(shareURL.withDistribution("appStore.USA"), shareURL)
        let externalURL = URL(string: "https://example.com/?platform=ios")!
        XCTAssertEqual(externalURL.withDistribution("appStore.USA"), externalURL)
    }

    @MainActor
    func testUpdatesPreserveGeneratedPathsButUninstallRemovesThem() throws {
        let fm = FileManager.default
        let root = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try fm.createDirectory(at: root, withIntermediateDirectories: true)
        defer { XCTAssertNoThrow(try fm.removeItem(at: root)) }
        for type in ["script", "hook"] {
            let installed = root.appendingPathComponent(type)
            let staging = root.appendingPathComponent("\(type)-staging")
            try fm.createDirectory(at: installed.appendingPathComponent("generated"), withIntermediateDirectories: true)
            try fm.createDirectory(at: staging, withIntermediateDirectories: true)
            try Data("settings".utf8).write(to: installed.appendingPathComponent("settings.json"))
            try Data("cache".utf8).write(to: installed.appendingPathComponent("generated/cache"))
            try Data("old".utf8).write(to: installed.appendingPathComponent("obsolete.lua"))
            try Data("new".utf8).write(to: staging.appendingPathComponent("main.lua"))
            let metadata = Data("""
                {"id":"\(type)","name":"Script","description":"","type":"\(type)","item":"https://example.com/addon.zip","preservedPaths":["generated/cache","settings.json","generated","missing"]}
                """.utf8)
            let item = try JSONDecoder().decode(ResourceItem.self, from: metadata)
            try JSONEncoder().encode(item).write(to: staging.appendingPathComponent("description.json"))

            try ResourceManager.commitInstallation(item: item, stagingURL: staging, destinationURL: installed)

            XCTAssertEqual(try String(contentsOf: installed.appendingPathComponent("settings.json"), encoding: .utf8), "settings")
            XCTAssertEqual(try String(contentsOf: installed.appendingPathComponent("generated/cache"), encoding: .utf8), "cache")
            XCTAssertEqual(try String(contentsOf: installed.appendingPathComponent("main.lua"), encoding: .utf8), "new")
            XCTAssertFalse(fm.fileExists(atPath: installed.appendingPathComponent("obsolete.lua").path))
            XCTAssertFalse(fm.fileExists(atPath: installed.appendingPathComponent("missing").path))
            let manager = ResourceManager(extraAddonDirectory: nil, extraScriptDirectory: root, extraHookDirectory: root, userDefaults: .standard)
            try manager.uninstall(item: item)
            XCTAssertFalse(fm.fileExists(atPath: installed.path))
        }
    }

    func testInvalidOrConflictingPreservedPathsLeaveInstalledDataUntouched() throws {
        let fm = FileManager.default
        let root = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let installed = root.appendingPathComponent("installed")
        let staging = root.appendingPathComponent("staging")
        try fm.createDirectory(at: installed, withIntermediateDirectories: true)
        try fm.createDirectory(at: staging, withIntermediateDirectories: true)
        defer { XCTAssertNoThrow(try fm.removeItem(at: root)) }
        try Data("user".utf8).write(to: installed.appendingPathComponent("settings.json"))
        try Data("packaged".utf8).write(to: staging.appendingPathComponent("settings.json"))
        for path in ["", ".", "..", "../outside", "/absolute", "generated/../cache", "generated//cache",
                     "generated/", "generated\\cache", "C:/file", "generated./cache", "generated /cache", "settings.json"] {
            let paths = try JSONSerialization.data(withJSONObject: [path])
            let metadata = Data("""
                {"id":"installed","name":"Script","description":"","type":"script","item":"https://example.com/addon.zip","preservedPaths":\(String(decoding: paths, as: UTF8.self))}
                """.utf8)
            let item = try JSONDecoder().decode(ResourceItem.self, from: metadata)
            XCTAssertThrowsError(try ResourceManager.commitInstallation(item: item, stagingURL: staging, destinationURL: installed))
            XCTAssertEqual(try String(contentsOf: installed.appendingPathComponent("settings.json"), encoding: .utf8), "user")
            XCTAssertEqual(try String(contentsOf: staging.appendingPathComponent("settings.json"), encoding: .utf8), "packaged")
        }
    }

    func testOmittedPreservedPathsStillRemoveOldFilesDuringUpdates() throws {
        let fm = FileManager.default
        let root = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let installed = root.appendingPathComponent("installed")
        let staging = root.appendingPathComponent("staging")
        try fm.createDirectory(at: installed, withIntermediateDirectories: true)
        try fm.createDirectory(at: staging, withIntermediateDirectories: true)
        defer { XCTAssertNoThrow(try fm.removeItem(at: root)) }
        try Data("old".utf8).write(to: installed.appendingPathComponent("settings.json"))
        try Data("new".utf8).write(to: staging.appendingPathComponent("main.lua"))
        let item = try JSONDecoder().decode(ResourceItem.self, from: Data("""
            {"id":"installed","name":"Script","description":"","type":"script","item":"https://example.com/addon.zip"}
            """.utf8))
        try ResourceManager.commitInstallation(item: item, stagingURL: staging, destinationURL: installed)
        XCTAssertFalse(fm.fileExists(atPath: installed.appendingPathComponent("settings.json").path))
        XCTAssertTrue(fm.fileExists(atPath: installed.appendingPathComponent("main.lua").path))
    }

    func testPreservesCaseAliasesWithoutDroppingDistinctCaseSensitivePaths() throws {
        let fm = FileManager.default
        let root = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let installed = root.appendingPathComponent("installed")
        let staging = root.appendingPathComponent("staging")
        for directory in [installed.appendingPathComponent("Generated"), installed.appendingPathComponent("generated"), staging] {
            try fm.createDirectory(at: directory, withIntermediateDirectories: true)
        }
        defer { XCTAssertNoThrow(try fm.removeItem(at: root)) }
        for (path, contents) in [
            ("Settings.json", "upper"), ("settings.json", "lower"),
            ("Generated/cache", "upper cache"), ("generated/cache", "lower cache"),
        ] {
            try Data(contents.utf8).write(to: installed.appendingPathComponent(path))
        }
        let paths = ["Settings.json", "settings.json", "Generated/cache", "generated/cache"]
        let expected = try paths.map { try String(contentsOf: installed.appendingPathComponent($0), encoding: .utf8) }
        let item = try JSONDecoder().decode(ResourceItem.self, from: Data("""
            {"id":"installed","name":"Script","description":"","type":"script","item":"https://example.com/addon.zip","preservedPaths":["Generated","generated/cache","Settings.json","settings.json"]}
            """.utf8))

        try ResourceManager.commitInstallation(item: item, stagingURL: staging, destinationURL: installed)

        for (index, path) in paths.enumerated() {
            XCTAssertEqual(try String(contentsOf: installed.appendingPathComponent(path), encoding: .utf8), expected[index])
        }
    }

    override func setUp() {
        // Put setup code here. This method is called before the invocation of each test method in the class.
    }

    override func tearDown() {
        // Put teardown code here. This method is called after the invocation of each test method in the class.
    }

    func testExample() {
        // This is an example of a functional test case.
        // Use XCTAssert and related functions to verify your tests produce the correct results.
    }

    func testPerformanceExample() {
        // This is an example of a performance test case.
        self.measure {
            // Put the code you want to measure the time of here.
        }
    }

}
