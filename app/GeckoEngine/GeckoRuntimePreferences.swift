// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at http://mozilla.org/MPL/2.0/

import Common
import Darwin
import Foundation
import GeckoView
import Shared
import SiteImageView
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

        GeckoRuntime.setDefaultPrefs(mobileTuning)
        GeckoRuntime.setDefaultPrefs(webGLIdentity)
        applyContentBlocking()
        SiteImagePageLoader.load = GeckoSitePage.data(for:)
        GeckoBlockedSites.cleanUp()
        GeckoDiagnostics.logDefaultBrowserProbe()
        NotificationCenter.default.addObserver(
            forName: .contentBlockerTabSetupRequired, object: nil, queue: .main
        ) { _ in
            MainActor.assumeIsolated { applyContentBlocking() }
        }
    }

    /// Prefs GeckoView sets for Android phones that Reynard's iOS build does not
    /// (mobile/android/app/geckoview-prefs.js and the ANDROID blocks of
    /// StaticPrefList.yaml). See docs/GECKO-TUNING.md.
    private static let mobileTuning: [String: Any] = [
        // Keep one content process alive and one prelaunched, so opening a page
        // does not wait for a new process (and its JIT attach).
        "dom.ipc.keepProcessesAlive.web": 1,
        "dom.ipc.processPrelaunch.fission.number": 1,
        // Taps a little beside a small link still hit it.
        "ui.touch.radius.enabled": true,
        "ui.touch.radius.topmm": 2,
        "ui.touch.radius.rightmm": 3,
        "ui.touch.radius.bottommm": 2,
        "ui.touch.radius.leftmm": 3,
        "ui.mouse.radius.enabled": true,
        // Render more of the page above and below the screen: less blank area
        // while flinging.
        "apz.y_skate_size_multiplier": "1.5",
        "apz.y_stationary_size_multiplier": "1.5",
        "apz.zoom_animation_duration_ms": 250,
        // Older GPUs (A9: iPhone 6s, SE): don't refuse a WebGL context only
        // because it would be slow; sites then start with what the GPU has.
        "webgl.disable-fail-if-major-performance-caveat": true,
        // Gecko's driver blocklist refuses WebGL2 on some Apple GPUs ("video
        // card driver not supported") even though Metal handles it.
        "webgl.force-enabled": true,
        "gfx.webrender.low-quality-pinch-zoom": true,
        "layout.framevisibility.numscrollportwidths": 1,
        "layout.scroll_fixed_content_into_view_visually": true,
        "zoom.maxPercent": 400,
        "widget.double-click.threshold": 4,
        "widget.double-click.timeout": 500,
        "widget.double-click.min": 40,
        // Selection handles behave like on a phone.
        "layout.accessiblecaret.hapticfeedback": true,
        "layout.accessiblecaret.always_tilt": true,
        "layout.accessiblecaret.extend_selection_for_phone_number": true,
        "layout.accessiblecaret.caret_shown_when_long_tapping_on_empty_content": true,
        // Memory: fewer cached pages per tab.
        "browser.sessionhistory.max_entries": 50,
        "browser.sessionhistory.contentViewerTimeout": 360,
        // Network and startup.
        "network.buffer.cache.size": 16384,
        "network.http.largeKeepaliveFactor": 10,
        "network.http.keep-alive.timeout": 109,
        "urlclassifier.delay_prefixes_crc32_check": true,
        "dom.max_script_run_time": 20,
        "layout.css.report_errors": false,
    ]

    /// The GPU name pages read through WebGL (WEBGL_debug_renderer_info): the
    /// one Safari gives on an iPhone or iPad, "Apple GPU" by "Apple Inc.",
    /// instead of Gecko's "Apple M1, or similar" (a Mac's), so it agrees with
    /// FireGecko's iPhone identity.
    private static let webGLIdentity: [String: Any] = [
        "webgl.override-unmasked-renderer": "Apple GPU",
        "webgl.override-unmasked-vendor": "Apple Inc.",
        "webgl.sanitize-unmasked-renderer": false,
    ]

    /// The GPU name Firefox gives on a Mac with Apple silicon (its renderer
    /// names are generic), for pages asked in their desktop version: with a
    /// Mac's user agent, an iPhone's GPU doesn't add up.
    private static let desktopWebGLIdentity: [String: Any] = [
        "webgl.override-unmasked-renderer": "Apple M1, or similar",
        "webgl.override-unmasked-vendor": "Apple",
        "webgl.sanitize-unmasked-renderer": false,
    ]
    private static var isDesktopIdentity = false

    /// The GPU name follows the page on screen, mobile or desktop.
    static func matchIdentity(desktop: Bool) {
        guard isApplied, desktop != isDesktopIdentity else { return }
        isDesktopIdentity = desktop
        GeckoRuntime.setDefaultPrefs(desktop ? desktopWebGLIdentity : webGLIdentity)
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

/// A site's page, read by Gecko so Firefox's interface can find its icon
/// (SiteImageView): the same browser, for the site, as the one on screen.
@MainActor
enum GeckoSitePage {
    private struct Unreadable: Error {}

    static func data(for url: URL) async throws -> Data {
        let windows: WindowManager = AppContainer.shared.resolve()
        let tabs = windows.allWindowTabManagers().flatMap { $0.tabs }.filter { $0.url?.host == url.host }
        // The site's open tab, if any: its mode, and its cookies. Without one
        // (bookmarks, history), nothing says who is asking.
        let tab = tabs.first { !$0.isPrivate } ?? tabs.first
        let flags: GeckoFetchFlags
        if let tab { flags = tab.isPrivate ? .private : [] } else { flags = .anonymous }
        var request = WebRequest(uri: url.absoluteString)
        let desktop = tab?.webView?.prefersDesktopSite ?? false
        if let agent = GeckoWebsiteMode.setting(for: url, desktop: desktop).userAgentOverride {
            request.header("User-Agent", agent)
        }
        let response = try await GeckoWebExecutor.fetch(request, flags: flags)
        guard response.statusCode < 400, let body = response.body else { throw Unreadable() }
        response.setReadTimeout(10)
        nonisolated(unsafe) let input = body
        return await withCheckedContinuation { continuation in
            DispatchQueue.global(qos: .utility).async {
                input.open()
                defer { input.close() }
                var data = Data()
                var buffer = [UInt8](repeating: 0, count: 32768)
                while data.count < 2_000_000 {
                    let count = input.read(&buffer, maxLength: buffer.count)
                    if count <= 0 { break }
                    data.append(contentsOf: buffer[0..<count])
                }
                continuation.resume(returning: data)
            }
        }
    }
}
