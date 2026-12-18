// URL.swift
//
// Copyright (C) 2025, Celestia Development Team
//
// This program is free software; you can redistribute it and/or
// modify it under the terms of the GNU General Public License
// as published by the Free Software Foundation; either version 2
// of the License, or (at your option) any later version.

import CelestiaCore
import Foundation

public extension URL {
    static let apiPrefixURL = URL(string: "https://celestia.mobi/api/2")!

    internal func withDistribution(_ distribution: String) -> URL {
        guard scheme == "https", host == "celestia.mobi",
              var components = URLComponents(url: self, resolvingAgainstBaseURL: false),
              components.queryItems?.contains(where: { $0.name == "platform" }) == true else {
            return self
        }
        var queryItems = components.queryItems ?? []
        queryItems.removeAll { $0.name == "distribution" }
        queryItems.append(URLQueryItem(name: "distribution", value: distribution))
        components.queryItems = queryItems
        return components.url!
    }

    @MainActor
    static func fromGuide(guideItemID: String, language: String, shareable: Bool? = nil, subscriptionManager: SubscriptionManager? = nil, collapseTitle: Bool = false) -> URL {
        let baseURL = "https://celestia.mobi/resources/guide"
        var components = URLComponents(string: baseURL)!
        #if os(visionOS)
        let platform = "visionos"
        #else
        #if targetEnvironment(macCatalyst)
        let platform = "catalyst"
        #else
        let platform = "ios"
        #endif
        #endif
        var queryItems = [
            URLQueryItem(name: "guide", value: guideItemID),
            URLQueryItem(name: "lang", value: language),
            URLQueryItem(name: "platform", value: platform),
            URLQueryItem(name: "distribution", value: AppDistribution.base),
            URLQueryItem(name: "transparentBackground", value: "true"),
            URLQueryItem(name: "api", value: String(AppCore.apiVersion())),
        ]
        if collapseTitle || CommonWebViewController.supportsNativeGuideHeader {
            queryItems.append(URLQueryItem(name: "titleVisibility", value: "collapsed"))
        }
        #if !os(visionOS) && APPSTORE_BUILD
        if let subscriptionManager {
            if let (transactionID, isSandbox, productType) = subscriptionManager.transactionInfo() {
                queryItems.append(URLQueryItem(name: "transactionIdApple", value: "\(transactionID)"))
                queryItems.append(URLQueryItem(name: "isSandboxApple", value: isSandbox ? "1" : "0"))
                queryItems.append(URLQueryItem(name: "productType", value: productType.rawValue))
            } else {
                queryItems.append(URLQueryItem(name: "transactionIdApple", value: ""))
                queryItems.append(URLQueryItem(name: "isSandboxApple", value: "1"))
            }
        }
        #endif
        if let shareable = shareable {
            queryItems.append(URLQueryItem(name: "share", value: shareable ? "true" : "false"))
        }
        components.queryItems = queryItems
        return components.url!
    }

    static func fromGuideShort(path: String, language: String, shareable: Bool? = nil, collapseTitle: Bool = false) -> URL {
        let baseURL = "https://celestia.mobi"
        var components = URLComponents(string: baseURL)!
        components.path = path
        #if os(visionOS)
        let platform = "visionos"
        #else
        #if targetEnvironment(macCatalyst)
        let platform = "catalyst"
        #else
        let platform = "ios"
        #endif
        #endif
        var queryItems = [
            URLQueryItem(name: "lang", value: language),
            URLQueryItem(name: "platform", value: platform),
            URLQueryItem(name: "distribution", value: AppDistribution.base),
            URLQueryItem(name: "transparentBackground", value: "true"),
            URLQueryItem(name: "api", value: String(AppCore.apiVersion())),
        ]
        if collapseTitle || CommonWebViewController.supportsNativeGuideHeader {
            queryItems.append(URLQueryItem(name: "titleVisibility", value: "collapsed"))
        }
        if let shareable = shareable {
            queryItems.append(URLQueryItem(name: "share", value: shareable ? "true" : "false"))
        }
        components.queryItems = queryItems
        return components.url!
    }

    static func fromAddon(addonItemID: String, language: String) -> URL {
        let baseURL = "https://celestia.mobi/resources/item"
        var components = URLComponents(string: baseURL)!
        #if os(visionOS)
        let platform = "visionos"
        #else
        #if targetEnvironment(macCatalyst)
        let platform = "catalyst"
        #else
        let platform = "ios"
        #endif
        #endif
        components.queryItems = [
            URLQueryItem(name: "item", value: addonItemID),
            URLQueryItem(name: "lang", value: language),
            URLQueryItem(name: "platform", value: platform),
            URLQueryItem(name: "distribution", value: AppDistribution.base),
            URLQueryItem(name: "titleVisibility", value: "collapsed"),
            URLQueryItem(name: "transparentBackground", value: "true"),
            URLQueryItem(name: "api", value: String(AppCore.apiVersion())),
        ]
        return components.url!
    }

    static func fromAddonForSharing(addonItemID: String, language: String) -> URL {
        let baseURL = "https://celestia.mobi/resources/item/\(addonItemID)"
        var components = URLComponents(string: baseURL)!
        components.queryItems = [
            URLQueryItem(name: "lang", value: language),
        ]
        return components.url!
    }

    static let addonMetadata = apiPrefixURL.appendingPathComponent("resource/item")
    static let latestGuideMetadata = apiPrefixURL.appendingPathComponent("resource/latest")
    static let updates = apiPrefixURL.appendingPathComponent("resource/updates")
    static let features = apiPrefixURL.appendingPathComponent("resource/features")
}
