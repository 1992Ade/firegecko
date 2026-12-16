// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at http://mozilla.org/MPL/2.0/

import Common
import Darwin
import Foundation
import GeckoView
import Shared
import UIKit

/// Gecko prefs FireGecko sets at startup and when Firefox's settings change.
/// Device prefs and the content blocking pref sets come from Reynard
/// (RuntimePreferences.swift, TrackingProtectionPolicy.swift).
@MainActor
enum GeckoRuntimePreferences {
    private static var isApplied = false

    static func applyOnce() {
        guard !isApplied else { return }
        isApplied = true

        var systemInfo = utsname()
        uname(&systemInfo)
        let hardware = withUnsafePointer(to: &systemInfo.machine) {
            $0.withMemoryRebound(to: CChar.self, capacity: 1) { String(cString: $0) }
        }
        // AGX driver crashes with PBO uploads on the A8X (see Reynard).
        if hardware == "iPad5,3" || hardware == "iPad5,4" {
            GeckoRuntime.setDefaultPrefs([
                "gfx.webrender.pbo-uploads": false,
                "gfx.webrender.batched-texture-uploads": true,
            ])
        }
        if UIDevice.current.userInterfaceIdiom == .pad {
            GeckoRuntime.setDefaultPrefs(["dom.meta-viewport.enabled": false])
        }

        GeckoRuntime.setDefaultPrefs([
            // Open PDFs in Gecko's viewer instead of only offering a download.
            "pdfjs.disabled": false,
            "browser.download.open_pdf_attachments_inline": true,
            "privacy.globalprivacycontrol.functionality.enabled": true,
            "privacy.globalprivacycontrol.pbmode.enabled": true,
        ])

        applyContentBlocking()
        NotificationCenter.default.addObserver(
            forName: .contentBlockerTabSetupRequired, object: nil, queue: .main
        ) { _ in
            MainActor.assumeIsolated { applyContentBlocking() }
        }
    }

    /// Firefox's Enhanced Tracking Protection setting, applied to Gecko.
    /// Standard blocks the ad, analytics and social tracker lists in every tab
    /// (as Firefox for iOS does), which also saves content process memory.
    static func applyContentBlocking() {
        let prefs = (AppContainer.shared.resolve() as Profile).prefs
        let enabled = FirefoxTabContentBlocker.isTrackingProtectionEnabled(prefs: prefs)
        let strength = prefs.stringForKey(ContentBlockingConfig.Prefs.StrengthKey)
            .flatMap(BlockingStrength.init(rawValue:)) ?? .basic
        if !enabled {
            GeckoRuntime.setDefaultPrefs(off)
        } else if strength == .strict {
            GeckoRuntime.setDefaultPrefs(strict)
        } else {
            GeckoRuntime.setDefaultPrefs(standard)
        }
    }

    private static let trackers = "moztest-track-simple,ads-track-digest256,analytics-track-digest256,social-track-digest256"

    private static var standard: [String: Any] {
        preferences(category: "standard", trackingTable: trackers, strict: false, blockTrackingContent: true,
                    cookieBehavior: 5, enabled: true)
    }

    private static var strict: [String: Any] {
        preferences(category: "strict", trackingTable: trackers + ",content-track-digest256", strict: true,
                    blockTrackingContent: true, cookieBehavior: 5, enabled: true)
    }

    private static var off: [String: Any] {
        preferences(category: "custom", trackingTable: "", strict: false, blockTrackingContent: false,
                    cookieBehavior: 0, enabled: false)
    }

    private static func preferences(category: String, trackingTable: String, strict: Bool,
                                    blockTrackingContent: Bool, cookieBehavior: Int, enabled: Bool) -> [String: Any] {
        [
            "browser.contentblocking.category": category,
            "urlclassifier.trackingTable": trackingTable,
            "privacy.trackingprotection.cryptomining.enabled": enabled,
            "urlclassifier.features.cryptomining.blacklistTables": enabled ? "base-cryptomining-track-digest256" : "",
            "privacy.trackingprotection.fingerprinting.enabled": enabled,
            "urlclassifier.features.fingerprinting.blacklistTables": enabled ? "base-fingerprinting-track-digest256" : "",
            "privacy.socialtracking.block_cookies.enabled": enabled,
            "urlclassifier.features.socialtracking.annotate.blacklistTables": enabled
                ? "social-tracking-protection-facebook-digest256,social-tracking-protection-linkedin-digest256,social-tracking-protection-twitter-digest256"
                : "",
            "privacy.trackingprotection.emailtracking.enabled": strict,
            "urlclassifier.features.emailtracking.blocklistTables": strict ? "base-email-track-digest256" : "",
            "network.cookie.cookieBehavior": cookieBehavior,
            "network.cookie.cookieBehavior.pbmode": cookieBehavior,
            "privacy.trackingprotection.annotate_channels": enabled,
            "privacy.annotate_channels.strict_list.enabled": strict,
            "privacy.purge_trackers.enabled": enabled,
            "privacy.trackingprotection.socialtracking.enabled": strict,
            "privacy.trackingprotection.enabled": blockTrackingContent,
            "privacy.trackingprotection.pbmode.enabled": blockTrackingContent,
            "privacy.fingerprintingProtection": strict,
            "privacy.fingerprintingProtection.pbmode": enabled,
            "privacy.bounceTrackingProtection.mode": strict ? 1 : 2,
            "privacy.trackingprotection.allow_list.baseline.enabled": true,
            "privacy.trackingprotection.allow_list.convenience.enabled": !strict,
        ]
    }
}
