// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at http://mozilla.org/MPL/2.0/

import Foundation
import GeckoView

/// Picks the user agent and viewport for a page, mobile or desktop.
///
/// Gecko on iOS is a combination websites don't expect: left to its default
/// user agent, some sites serve their mobile page and others their desktop page.
/// FireGecko presents itself as what it is, Gecko on an iPhone, in mobile mode
/// (so the user agent agrees with the Apple GPU, screen and fonts a page can
/// read), and as Firefox for macOS in desktop mode. Google services get the
/// Chrome-for-Android user agent they test against, and Google's sign-in and
/// add-on pages Firefox for Android's, which they support (Reynard's
/// UserAgentPolicy.swift used Firefox for Android everywhere).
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
        if desktop { return self.desktop() }
        // The identity the user chose for this site (see GeckoBlockedSites).
        if let host, let identity = siteIdentity(for: host) {
            switch identity {
            case .iPhone: return iPhone()
            case .desktop: return self.desktop()
            case .android: return mobile()
            }
        }
        if let host, host.split(separator: ".").contains("google") {
            // Google's sign-in refuses a browser that says it is Chrome but is
            // not ("This browser or app may not be secure"), and doesn't know
            // Gecko on an iPhone: it gets Firefox for Android's user agent,
            // which Google supports.
            let isGoogleSignIn = host == "accounts.google.com" || host.hasSuffix(".accounts.google.com")
            return isGoogleSignIn ? mobile() : mobile(userAgent: googleMobileUserAgent)
        }
        return iPhone()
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
        /// Gecko on an iPhone, as it really is (the default since 1.5.1):
        /// every signal a bot protection reads (Apple GPU, iPhone screen, Apple
        /// fonts) then agrees with the user agent.
        case iPhone = "iphone"
        /// Firefox for macOS, also consistent with Apple hardware.
        case desktop
        /// Firefox for Android, FireGecko's default identity until 1.5.0.
        case android
    }

    static let siteIdentitiesKey = "FireGeckoSiteIdentities"
    /// A site put back to the default identity.
    static let defaultIdentityValue = "default"

    static var storedIdentities: [String: String] {
        UserDefaults.standard.dictionary(forKey: siteIdentitiesKey) as? [String: String] ?? [:]
    }

    /// The identity the user chose for a host ("thefork.fr"), matching
    /// subdomains too; nil for the default identity.
    static func siteIdentity(for host: String) -> SiteIdentity? {
        func matches(_ site: String) -> Bool { host == site || host.hasSuffix("." + site) }
        // The longest match wins ("m.example.com" before "example.com").
        let match = storedIdentities.filter { matches($0.key) }.max { $0.key.count < $1.key.count }
        return match.flatMap { SiteIdentity(rawValue: $0.value) }
    }

    /// nil puts the site back to the default identity (iPhone).
    static func setSiteIdentity(_ identity: SiteIdentity?, for site: String) {
        var identities = storedIdentities
        // iPhone is the default: stored as such, so the site follows the
        // default if it changes again.
        identities[site] = identity == nil || identity == .iPhone ? defaultIdentityValue : identity?.rawValue
        UserDefaults.standard.set(identities, forKey: siteIdentitiesKey)
    }

    /// Sites with an identity other than the default, for the settings list.
    static var sitesWithIdentity: [String] {
        storedIdentities.filter { siteIdentity(for: $0.key) != nil && $0.value != defaultIdentityValue }
            .map(\.key).sorted()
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
