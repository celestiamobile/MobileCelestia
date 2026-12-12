// ResourceManager.swift
//
// Copyright (C) 2025, Celestia Development Team
//
// This program is free software; you can redistribute it and/or
// modify it under the terms of the GNU General Public License
// as published by the Free Software Foundation; either version 2
// of the License, or (at your option) any later version.

import CelestiaFoundation
import Foundation
import ZipUtils

@MainActor
public final class ResourceManager: @unchecked Sendable {
    private let extraAddonDirectory: URL?
    private let extraScriptDirectory: URL?
    private let extraHookDirectory: URL?
    private let userDefaults: UserDefaults

    // Notification names
    static let downloadProgress = Notification.Name("ResourceDownloadManagerDownloadProgress")
    static let downloadSuccess = Notification.Name("ResourceDownloadManagerDownloadSuccess")
    static let resourceError = Notification.Name("ResourceDownloadManagerResourceError")
    static let unzipSuccess = Notification.Name("ResourceDownloadManagerUnzipSuccess")
    static let uninstallSuccess = Notification.Name("ResourceDownloadManagerUninstallSuccess")

    // Notification user info keys
    static let downloadIdentifierKey = "ResourceDownloadManagerDownloadIdentifierKey"
    static let downloadProgressKey = "ResourceDownloadManagerDownloadProgressKey"
    static let resourceErrorKey = "ResourceDownloadManagerResourceErrorKey"

    private var tasks: [String: URLSessionTask] = [:]
    private var installations: [String: Task<Void, Never>] = [:]
    private var cancelledIdentifiers: Set<String> = []

    private var observations: [String: NSKeyValueObservation] = [:]

    public init(extraAddonDirectory: URL?, extraScriptDirectory: URL?, extraHookDirectory: URL?, userDefaults: UserDefaults) {
        self.extraAddonDirectory = extraAddonDirectory
        self.extraScriptDirectory = extraScriptDirectory
        self.extraHookDirectory = extraHookDirectory
        self.userDefaults = userDefaults
    }

    func isDownloading(identifier: String) -> Bool {
        return tasks[identifier] != nil
    }

    func isInstalled(item: ResourceItem) -> Bool {
        guard let directory = contextDirectory(forAddon: item) else { return false }
        if item.type == "hook" {
            return installedHook(at: directory) != nil
        }
        return FileManager.default.fileExists(atPath: directory.path)
    }

    func contextDirectory(forAddon item: ResourceItem) -> URL? {
        if item.type == "script" {
            return extraScriptDirectory?.appendingPathComponent(item.id)
        }
        if item.type == "hook" {
            for parent in hookSearchDirectories {
                let directory = parent.appendingPathComponent(item.id)
                if installedHook(at: directory) != nil {
                    return directory
                }
            }
            return extraHookDirectory?.appendingPathComponent(item.id)
        }
        return extraAddonDirectory?.appendingPathComponent(item.id)
    }

    func installedResource(item: ResourceItem) -> ResourceItem? {
        guard let directory = contextDirectory(forAddon: item) else { return nil }
        let descriptionFile = directory.appendingPathComponent("description.json")
        if let data = try? Data(contentsOf: descriptionFile), let content = try? JSONDecoder().decode(ResourceItem.self, from: data) {
           return content
        }
        return nil
    }

    public nonisolated func installedResources() -> [ResourceItem] {
        var items = [ResourceItem]()
        let fm = FileManager.default
        // Parse script folder first, because add-on folder might need migration
        if let scriptDirectory = extraScriptDirectory, let folders = try? fm.contentsOfDirectory(atPath: scriptDirectory.path) {
            for folder in folders {
                let descriptionFile = scriptDirectory.appendingPathComponent(folder).appendingPathComponent("description.json")
                if let data = try? Data(contentsOf: descriptionFile),
                   let content = try? JSONDecoder().decode(ResourceItem.self, from: data),
                   content.id == folder, content.type == "script" {
                    items.append(content)
                }
            }
        }
        if let addonDirectory = extraAddonDirectory, let folders = try? fm.contentsOfDirectory(atPath: addonDirectory.path) {
            for folder in folders {
                let folderURL = addonDirectory.appendingPathComponent(folder)
                let descriptionFile = folderURL.appendingPathComponent("description.json")
                if let data = try? Data(contentsOf: descriptionFile),
                   let content = try? JSONDecoder().decode(ResourceItem.self, from: data),
                   content.id == folder, content.type != "script", content.type != "hook" {
                    items.append(content)
                }
            }
        }
        items.append(contentsOf: installedHookResources().map { $0.item })
        return items.sorted(by: { $0.name.localizedStandardCompare($1.name) == .orderedAscending })
    }

    private nonisolated var hookSearchDirectories: [URL] {
        [extraHookDirectory, extraAddonDirectory].compactMap { $0 }
    }

    private nonisolated func installedHook(at directory: URL) -> ResourceItem? {
        let descriptionFile = directory.appendingPathComponent("description.json")
        guard FileManager.default.fileExists(atPath: descriptionFile.path) else { return nil }
        do {
            let item = try JSONDecoder().decode(ResourceItem.self, from: Data(contentsOf: descriptionFile))
            return item.id == directory.lastPathComponent && item.type == "hook" ? item : nil
        } catch {
            NSLog("Unable to read hook add-on %@: %@", directory.path, String(describing: error))
            return nil
        }
    }

    private nonisolated func installedHookResources() -> [(item: ResourceItem, directory: URL)] {
        var hooks: [(item: ResourceItem, directory: URL)] = []
        var identifiers = Set<String>()
        for parent in hookSearchDirectories {
            let folders: [String]
            do {
                folders = try FileManager.default.contentsOfDirectory(atPath: parent.path)
            } catch {
                NSLog("Unable to list hook add-on directory %@: %@", parent.path, String(describing: error))
                continue
            }
            for folder in folders {
                let directory = parent.appendingPathComponent(folder)
                if let item = installedHook(at: directory), identifiers.insert(item.id).inserted {
                    hooks.append((item, directory))
                }
            }
        }
        return hooks
    }

    public nonisolated func installedLuaHooks() -> [String] {
        installedHookResources()
            .filter { isHookEnabled(identifier: $0.item.id) }
            .sorted { $0.item.id < $1.item.id }
            .compactMap { hook in
                let item = hook.item
                guard let mainScriptName = item.mainScriptName, !mainScriptName.isEmpty else {
                    NSLog("Unable to load hook add-on %@: mainScriptName is missing", item.id)
                    return nil
                }
                return hook.directory.appendingPathComponent(mainScriptName).path
            }
    }

    nonisolated func isHookEnabled(identifier: String) -> Bool {
        let hooks: [String: [String: Any]] = userDefaults[.installedHooks] ?? [:]
        return hooks[identifier]?["enabled"] as? Bool ?? true
    }

    func setHookEnabled(_ enabled: Bool, identifier: String) {
        var hooks: [String: [String: Any]] = userDefaults[.installedHooks] ?? [:]
        var configuration = hooks[identifier] ?? [:]
        configuration["enabled"] = enabled
        hooks[identifier] = configuration
        userDefaults[.installedHooks] = hooks
    }

    func uninstall(item: ResourceItem) throws {
        try uninstallInternally(item: item)
        NotificationCenter.default.post(name: Self.uninstallSuccess, object: nil, userInfo: [Self.downloadIdentifierKey: item.id])
    }

    private func uninstallInternally(item: ResourceItem) throws {
        if item.type == "hook" {
            let directories = hookSearchDirectories.map { $0.appendingPathComponent(item.id) }
                .filter { installedHook(at: $0) != nil }
            if !directories.isEmpty {
                for directory in directories {
                    try FileManager.default.removeItem(at: directory)
                }
                return
            }
        }
        guard let folder = contextDirectory(forAddon: item) else { return }
        try FileManager.default.removeItem(at: folder)
    }

    func reinstall(item: ResourceItem) {
        download(item: item)
    }

    func download(item: ResourceItem) {
        guard !isDownloading(identifier: item.id) else { return }
        guard let destinationURL = contextDirectory(forAddon: item) else { return }

        let downloadTask = URLSession.shared.downloadTask(with: item.item) { [weak self] url, response, error in
            guard let self else { return }
            self.handleDownloadResult(item: item, url: url, response: response, error: error, destinationURL: destinationURL)
        }
        let observation = downloadTask.progress.observe(\.fractionCompleted) { progress, _ in
            // Download progress
            Task.detached { @MainActor in
                NotificationCenter.default.post(name: Self.downloadProgress, object: nil, userInfo: [Self.downloadIdentifierKey: item.id, Self.downloadProgressKey: progress.fractionCompleted])
            }
        }
        observations[item.id] = observation
        tasks[item.id] = downloadTask
        downloadTask.resume()
    }

    func cancel(identifier: String) {
        guard isDownloading(identifier: identifier) else { return }
        cancelledIdentifiers.insert(identifier)
        tasks[identifier]?.cancel()
        installations[identifier]?.cancel()
    }

    private nonisolated func handleDownloadResult(url: URL?, response: URLResponse?, error: Error?) throws -> URL {
        if let e = error {
            throw e
        }
        if let response = response as? HTTPURLResponse, !(200..<300).contains(response.statusCode) {
            throw ResourceError.download
        }
        guard let url else { throw ResourceError.download }
        // We have to move immediately after the download task
        return try moveTemporaryFile(url: url)
    }

    private nonisolated func handleDownloadResult(item: ResourceItem, url: URL?, response: URLResponse?, error: Error?, destinationURL: URL) {
        let tempURL: URL
        do {
            tempURL = try handleDownloadResult(url: url, response: response, error: error)
        } catch {
            Task { @MainActor in
                self.tasks.removeValue(forKey: item.id)
                self.observations.removeValue(forKey: item.id)?.invalidate()
                self.cancelledIdentifiers.remove(item.id)

                if let e = error as? URLError, e.errorCode == URLError.cancelled.rawValue {
                    // Canceled
                    NotificationCenter.default.post(name: Self.resourceError, object: nil, userInfo: [Self.downloadIdentifierKey: item.id, Self.resourceErrorKey: ResourceError.cancelled])
                } else {
                    // Download error or moving to temp location error
                    NotificationCenter.default.post(name: Self.resourceError, object: nil, userInfo: [Self.downloadIdentifierKey: item.id, Self.resourceErrorKey: ResourceError.download])
                }
            }
            return
        }

        // Download and move success
        Task { @MainActor in
            let installation = Task { @MainActor in
                let installationError: ResourceError?
                do {
                    defer { Self.removeTemporaryItem(at: tempURL) }
                    if self.cancelledIdentifiers.contains(item.id) {
                        throw CancellationError()
                    }
                    try Task.checkCancellation()
                    NotificationCenter.default.post(name: Self.downloadSuccess, object: nil, userInfo: [Self.downloadIdentifierKey: item.id])
                    try await self.install(item: item, zipFileURL: tempURL, destinationURL: destinationURL)
                    installationError = nil
                } catch is CancellationError {
                    installationError = .cancelled
                } catch let error as ResourceError {
                    installationError = error
                } catch {
                    NSLog("Unable to install add-on %@: %@", item.id, String(describing: error))
                    installationError = .writeFile(contextPath: destinationURL.path)
                }

                self.tasks.removeValue(forKey: item.id)
                self.installations.removeValue(forKey: item.id)
                self.observations.removeValue(forKey: item.id)?.invalidate()
                self.cancelledIdentifiers.remove(item.id)
                if let installationError {
                    NotificationCenter.default.post(name: Self.resourceError, object: nil, userInfo: [Self.downloadIdentifierKey: item.id, Self.resourceErrorKey: installationError])
                } else {
                    NotificationCenter.default.post(name: Self.unzipSuccess, object: nil, userInfo: [Self.downloadIdentifierKey: item.id])
                }
            }
            self.installations[item.id] = installation
        }
    }

    private nonisolated static func removeTemporaryItem(at url: URL) {
        guard FileManager.default.fileExists(atPath: url.path) else { return }
        do {
            try FileManager.default.removeItem(at: url)
        } catch {
            NSLog("Unable to remove temporary add-on file %@: %@", url.path, String(describing: error))
        }
    }

    private nonisolated func install(item: ResourceItem, zipFileURL: URL, destinationURL: URL) async throws {
        let stagingURL = destinationURL.deletingLastPathComponent().appendingPathComponent(".\(item.id).\(UUID().uuidString).staging")
        defer { Self.removeTemporaryItem(at: stagingURL) }

        try await unzip(zipFileURL: zipFileURL, destinationURL: stagingURL)
        try Task.checkCancellation()
        let descriptionURL = stagingURL.appendingPathComponent("description.json")
        do {
            let json = try JSONEncoder().encode(item)
            try await json.write(to: descriptionURL, options: .atomic)
        } catch {
            throw ResourceError.writeFile(contextPath: descriptionURL.path)
        }
        try Task.checkCancellation()
        if item.type == "hook", !hookSearchDirectories.contains(where: {
            installedHook(at: $0.appendingPathComponent(item.id)) != nil
        }) {
            await MainActor.run {
                self.setHookEnabled(false, identifier: item.id)
            }
        }
        try Task.checkCancellation()
        try Self.commitInstallation(item: item, stagingURL: stagingURL, destinationURL: destinationURL)
    }

    nonisolated static func commitInstallation(item: ResourceItem, stagingURL: URL, destinationURL: URL) throws {
        let fm = FileManager.default
        if item.type == "script" || item.type == "hook" {
            try preservePaths(item.preservedPaths ?? [], from: destinationURL, to: stagingURL)
        }
        try Task.checkCancellation()
        do {
            if fm.fileExists(atPath: destinationURL.path) {
                _ = try fm.replaceItemAt(destinationURL, withItemAt: stagingURL, options: .usingNewMetadataOnly)
            } else {
                try fm.moveItem(at: stagingURL, to: destinationURL)
            }
        } catch {
            throw ResourceError.writeFile(contextPath: destinationURL.path)
        }
    }

    private nonisolated static func preservePaths(_ paths: [String], from installedURL: URL, to stagingURL: URL) throws {
        let fm = FileManager.default
        var selected: [String] = []
        for path in Set(paths).sorted(by: { $0.components(separatedBy: "/").count < $1.components(separatedBy: "/").count }) {
            let components = path.components(separatedBy: "/")
            guard !path.isEmpty, !path.contains("\\"), !path.contains(":"),
                  path.rangeOfCharacter(from: .controlCharacters) == nil,
                  components.allSatisfy({ !$0.isEmpty && !$0.hasSuffix(".") && !$0.hasSuffix(" ") }) else {
                throw ResourceError.writeFile(contextPath: path)
            }
            if !selected.contains(where: { path.hasPrefix($0 + "/") }) {
                selected.append(path)
            }
        }

        func copy(source: URL, target: URL) throws {
            try Task.checkCancellation()
            guard !fm.fileExists(atPath: target.path) else {
                throw ResourceError.writeFile(contextPath: target.path)
            }
            let values = try source.resourceValues(forKeys: [.isDirectoryKey, .isRegularFileKey])
            if values.isDirectory == true {
                try fm.createDirectory(at: target, withIntermediateDirectories: false)
                for child in try fm.contentsOfDirectory(at: source, includingPropertiesForKeys: nil) {
                    try copy(source: child, target: target.appendingPathComponent(child.lastPathComponent))
                }
            } else if values.isRegularFile == true {
                try fm.copyItem(at: source, to: target)
            } else {
                throw ResourceError.writeFile(contextPath: source.path)
            }
        }

        func identity(of url: URL) throws -> [NSNumber] {
            let attributes = try fm.attributesOfItem(atPath: url.path)
            guard let device = attributes[.systemNumber] as? NSNumber,
                  let inode = attributes[.systemFileNumber] as? NSNumber else {
                throw ResourceError.writeFile(contextPath: url.path)
            }
            return [device, inode]
        }

        var copiedPaths: [(source: URL, target: [NSNumber])] = []
        preserved: for path in selected {
            let source = installedURL.appendingPathComponent(path)
            guard fm.fileExists(atPath: source.path) else { continue }
            let target = stagingURL.appendingPathComponent(path)
            if fm.fileExists(atPath: target.path), !copiedPaths.isEmpty {
                var sourceAncestor = source
                var targetAncestor = target
                for _ in path.components(separatedBy: "/") {
                    let targetIdentity = try identity(of: targetAncestor)
                    if let copied = copiedPaths.first(where: { $0.target == targetIdentity }) {
                        guard try identity(of: sourceAncestor) == identity(of: copied.source) else {
                            throw ResourceError.writeFile(contextPath: target.path)
                        }
                        continue preserved
                    }
                    sourceAncestor.deleteLastPathComponent()
                    targetAncestor.deleteLastPathComponent()
                }
            }
            try fm.createDirectory(at: target.deletingLastPathComponent(), withIntermediateDirectories: true)
            try copy(source: source, target: target)
            copiedPaths.append((source, try identity(of: target)))
        }
    }

    private nonisolated func moveTemporaryFile(url: URL) throws -> URL {
        let fm = FileManager.default
        let movedURL = try URL.temp(for: url).appendingPathComponent("\(UUID().uuidString).zip")
        try fm.moveItem(at: url, to: movedURL)
        return movedURL
    }

    enum ResourceError: Error {
        case cancelled
        case download
        case zip
        case createDirectory(contextPath: String)
        case openFile(contextPath: String)
        case writeFile(contextPath: String)
    }

    private nonisolated func unzip(zipFileURL: URL, destinationURL: URL) async throws {
        let fm = FileManager.default
        if !fm.fileExists(atPath: destinationURL.path) {
            do {
                try fm.createDirectory(at: destinationURL, withIntermediateDirectories: true, attributes: nil)
            } catch {
                throw ResourceError.createDirectory(contextPath: destinationURL.path)
            }
        }
        try await Task.detached(priority: .background) {
            do {
                try ZipUtils.unzip(zipFileURL.path, to: destinationURL.path)
            } catch {
                if let e = error as? CEZZipError {
                    switch e.code {
                    case .createDirectory:
                        throw ResourceError.createDirectory(contextPath: e.userInfo[CEZZipErrorContextPathKey] as? String ?? "")
                    case .openFile:
                        throw ResourceError.openFile(contextPath: e.userInfo[CEZZipErrorContextPathKey] as? String ?? "")
                    case .writeFile:
                        throw ResourceError.writeFile(contextPath: e.userInfo[CEZZipErrorContextPathKey] as? String ?? "")
                    case .zip:
                        throw ResourceError.zip
                    @unknown default:
                        throw ResourceError.zip
                    }
                } else {
                    throw ResourceError.zip
                }
            }
        }.value
    }
}
