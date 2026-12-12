// ResourceItem.swift
//
// Copyright (C) 2025, Celestia Development Team
//
// This program is free software; you can redistribute it and/or
// modify it under the terms of the GNU General Public License
// as published by the Free Software Foundation; either version 2
// of the License, or (at your option) any later version.

import Foundation

public struct ResourceItem: Codable, Hashable, Sendable {
    public let name: String
    let description: String
    let type: String?
    public let id: String
    let item: URL
    let checksum: String?
    let publishTime: Date?
    let objectName: String?
    let mainScriptName: String?
    let minVersion: Int?
    let maxVersion: Int?
    let preservedPaths: [String]?

    func supports(apiVersion: Int) -> Bool {
        (minVersion.map { apiVersion >= $0 } ?? true) && (maxVersion.map { apiVersion <= $0 } ?? true)
    }
}
