//
//  GeckoSessionSettings.swift
//  Reynard
//
//  Created by Minh Ton on 28/6/26.
//

import UIKit

public struct WebsiteModeSetting: Equatable {
    public static let mobile = WebsiteModeSetting(
        userAgentOverride: nil,
        platformOverride: nil,
        appVersionOverride: nil,
        oscpuOverride: nil,
        buildIDOverride: nil,
        userAgentMode: 0,
        viewportMode: 0
    )
    
    public let userAgentOverride: String?
    public let platformOverride: String?
    public let appVersionOverride: String?
    public let oscpuOverride: String?
    public let buildIDOverride: String?
    public let userAgentMode: Int
    public let viewportMode: Int
    
    public init(
        userAgentOverride: String?,
        platformOverride: String?,
        appVersionOverride: String?,
        oscpuOverride: String?,
        buildIDOverride: String?,
        userAgentMode: Int,
        viewportMode: Int
    ) {
        self.userAgentOverride = userAgentOverride
        self.platformOverride = platformOverride
        self.appVersionOverride = appVersionOverride
        self.oscpuOverride = oscpuOverride
        self.buildIDOverride = buildIDOverride
        self.userAgentMode = userAgentMode
        self.viewportMode = viewportMode
    }
}

public struct PageZoomSetting: Equatable {
    public static let `default` = PageZoomSetting(level: 100)
    
    public let level: Int
    
    public var scale: CGFloat {
        return CGFloat(level) / 100
    }
    
    public init(level: Int) {
        self.level = level
    }
}

public struct LanguageSetting: Equatable {
    /// FireGecko: the device's languages, then English, as Firefox sends them
    /// ("fr-FR, fr, en-US, en"). With "en" alone, sites got an English browser
    /// on a French phone: wrong pages, and an identity that doesn't add up.
    public static let `default` = LanguageSetting(codes: deviceCodes(Locale.preferredLanguages))
    
    static func deviceCodes(_ preferred: [String]) -> [String] {
        var codes: [String] = []
        for tag in preferred.prefix(3) + ["en-US"] {
            // "zh-Hans-CN" → "zh-CN": websites know language and region.
            let parts = tag.split(separator: "-").map(String.init)
            guard let language = parts.first?.lowercased() else { continue }
            let region = parts.dropFirst().first { $0.count == 2 || Int($0) != nil }?.uppercased()
            for code in [region.map { "\(language)-\($0)" }, language].compactMap({ $0 }) where !codes.contains(code) {
                codes.append(code)
            }
        }
        return codes
    }
    
    public let codes: [String]
    
    public var acceptLanguages: String {
        return codes.joined(separator: ",")
    }
    
    public init(codes: [String]) {
        self.codes = codes
    }
}

/// How the page is presented. Mirrors GeckoView Android's DISPLAY_MODE_*:
/// it drives the CSS `display-mode` media feature.
public enum GeckoDisplayMode: Int, Equatable {
    case browser = 0
    case minimalUI = 1
    case standalone = 2
    case fullscreen = 3
}

public struct GeckoSessionSettings: Equatable {
    public static let `default` = GeckoSessionSettings(
        websiteMode: .mobile,
        pageZoom: .default,
        language: .default
    )
    
    public let websiteMode: WebsiteModeSetting
    public let pageZoom: PageZoomSetting
    public let language: LanguageSetting
    /// Storage context of the session. Sessions with the same id share cookies,
    /// storage, cache and permissions; nil is the default (regular tabs) context.
    /// Mirrors GeckoSessionSettings.Builder.contextId on Android.
    public let contextId: String?
    public let displayMode: GeckoDisplayMode
    
    public init(
        websiteMode: WebsiteModeSetting,
        pageZoom: PageZoomSetting,
        language: LanguageSetting,
        contextId: String? = nil,
        displayMode: GeckoDisplayMode = .browser
    ) {
        self.websiteMode = websiteMode
        self.pageZoom = pageZoom
        self.language = language
        self.contextId = contextId
        self.displayMode = displayMode
    }
    
    /// Gecko's on-disk form of a context id, as StorageController.createSafeSessionContextId()
    /// builds it on Android: "gvctx" followed by the hex of the UTF-8 bytes.
    public static func safeSessionContextId(_ contextId: String?) -> String? {
        guard let contextId else { return nil }
        if contextId.isEmpty { return "gvctxempty" }
        return "gvctx" + contextId.utf8.map { String(format: "%02x", $0) }.joined()
    }
}
