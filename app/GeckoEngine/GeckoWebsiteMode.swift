// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at http://mozilla.org/MPL/2.0/

import Foundation
import GeckoView

/// Picks the user agent and viewport for a page, mobile or desktop.
///
/// Gecko on iOS is a combination websites don't expect: left to its default
/// user agent, some sites serve their mobile page and others their desktop page.
/// Like Reynard (UserAgentPolicy.swift), FireGecko presents itself as Firefox
/// for Android in mobile mode and as Firefox for macOS in desktop mode, and
/// gives Google services the Chrome-for-Android user agent they test against.
enum GeckoWebsiteMode {
    private static let mobileMode = 0
    private static let desktopMode = 1

    private static var geckoMajorVersion: String {
        GeckoRuntime.version.split(whereSeparator: { !$0.isNumber }).first.map(String.init) ?? "0"
    }

    static func setting(for url: URL?, desktop: Bool) -> WebsiteModeSetting {
        let host = url?.host?.lowercased()
        let scheme = url?.scheme?.lowercased()

        // Add-on pages only work with the Android user agent.
        if host == "addons.mozilla.org" || scheme == "moz-extension" {
            return mobile()
        }
        // Google's sign-in refuses a browser that says it is Chrome but is not
        // ("This browser or app may not be secure"): it gets Firefox's own
        // user agent, which Google supports.
        // Sites whose bot protection blocked the Android identity: their own
        // identity (see GeckoBlockedSites), until the user resets it.
        if !desktop, let host, let identity = siteIdentity(for: host) {
            switch identity {
            case .iPhone: return iPhone()
            case .desktop: return self.desktop()
            }
        }
        let isGoogleSignIn = host == "accounts.google.com" || host?.hasSuffix(".accounts.google.com") == true
        if !desktop, !isGoogleSignIn, let host, host.split(separator: ".").contains("google") {
            return mobile(userAgent: googleMobileUserAgent)
        }
        return desktop ? self.desktop() : mobile()
    }

    private static var googleMobileUserAgent: String {
        let gecko = geckoMajorVersion
        let chrome = (Int(gecko) ?? 0) + 4
        return "Mozilla/5.0 (Linux; Android 15; Nexus 5 Build/MRA58N) FxQuantum/\(gecko).0 "
            + "AppleWebKit/537.36 (KHTML, like Gecko) Chrome/\(chrome).0.0.0 Mobile Safari/537.36"
    }

    private static func mobile(userAgent: String? = nil) -> WebsiteModeSetting {
        let gecko = geckoMajorVersion
        return WebsiteModeSetting(
            userAgentOverride: userAgent
                ?? "Mozilla/5.0 (Android 15; Mobile; rv:\(gecko).0) Gecko/\(gecko).0 Firefox/\(gecko).0",
            platformOverride: "Linux armv81",
            appVersionOverride: "5.0 (Android 15)",
            oscpuOverride: "Linux armv81",
            buildIDOverride: nil,
            userAgentMode: mobileMode,
            viewportMode: mobileMode
        )
    }

    // MARK: - Per-site identity

    enum SiteIdentity: String {
        /// Gecko on an iPhone, as it really is: every signal a bot protection
        /// reads (Apple GPU, iPhone screen, Apple fonts, Gecko's JavaScript)
        /// then agrees with the user agent, unlike the Android identity.
        case iPhone = "iphone"
        /// Firefox for macOS, also consistent with Apple hardware.
        case desktop
    }

    static let siteIdentitiesKey = "FireGeckoSiteIdentities"
    /// What the user chose explicitly to keep the default (Android) identity
    /// for a site that has a built-in one.
    static let defaultIdentityValue = "default"

    /// Sites known to block the Android identity on an iPhone (DataDome).
    static let builtInIdentities: [String: SiteIdentity] = [
        "thefork.fr": .iPhone, "thefork.com": .iPhone, "thefork.it": .iPhone,
        "thefork.es": .iPhone, "thefork.be": .iPhone, "thefork.ch": .iPhone,
        "thefork.co.uk": .iPhone, "lafourchette.com": .iPhone,
    ]

    static var storedIdentities: [String: String] {
        UserDefaults.standard.dictionary(forKey: siteIdentitiesKey) as? [String: String] ?? [:]
    }

    /// Site identities by host ("thefork.fr"), matching subdomains too: the
    /// user's choice first, then the built-in list.
    static func siteIdentity(for host: String) -> SiteIdentity? {
        func matches(_ site: String) -> Bool { host == site || host.hasSuffix("." + site) }
        for (site, raw) in storedIdentities where matches(site) {
            return SiteIdentity(rawValue: raw)
        }
        return builtInIdentities.first { matches($0.key) }?.value
    }

    /// nil puts the site back to the default identity (Android).
    static func setSiteIdentity(_ identity: SiteIdentity?, for site: String) {
        var identities = storedIdentities
        identities[site] = identity?.rawValue ?? defaultIdentityValue
        UserDefaults.standard.set(identities, forKey: siteIdentitiesKey)
    }

    /// Sites with an identity other than the default, for the settings list.
    static var sitesWithIdentity: [String] {
        var sites = Set(builtInIdentities.keys)
        for (site, raw) in storedIdentities {
            if raw == defaultIdentityValue { sites.remove(site) } else { sites.insert(site) }
        }
        return sites.sorted()
    }

    private static func iPhone() -> WebsiteModeSetting {
        let gecko = geckoMajorVersion
        let os = ProcessInfo.processInfo.operatingSystemVersion
        let version = os.patchVersion > 0
            ? "\(os.majorVersion)_\(os.minorVersion)_\(os.patchVersion)"
            : "\(os.majorVersion)_\(os.minorVersion)"
        return WebsiteModeSetting(
            userAgentOverride: "Mozilla/5.0 (iPhone; CPU iPhone OS \(version) like Mac OS X; Mobile; rv:\(gecko).0) Gecko/\(gecko).0 Firefox/\(gecko).0",
            platformOverride: "iPhone",
            appVersionOverride: "5.0 (iPhone)",
            oscpuOverride: "iPhone OS \(version) like Mac OS X",
            buildIDOverride: nil,
            userAgentMode: mobileMode,
            viewportMode: mobileMode
        )
    }

    private static func desktop() -> WebsiteModeSetting {
        let gecko = geckoMajorVersion
        return WebsiteModeSetting(
            userAgentOverride: "Mozilla/5.0 (Macintosh; Intel Mac OS X 10.15; rv:\(gecko).0) Gecko/20100101 Firefox/\(gecko).0",
            platformOverride: "MacIntel",
            appVersionOverride: "5.0 (Macintosh)",
            oscpuOverride: "Intel Mac OS X 10.15",
            buildIDOverride: nil,
            userAgentMode: desktopMode,
            viewportMode: desktopMode
        )
    }
}
