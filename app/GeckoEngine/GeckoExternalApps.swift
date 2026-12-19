// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at http://mozilla.org/MPL/2.0/

import UIKit

/// Links that leave the browser (tg://, whatsapp://, intent://…): FireGecko
/// asks before opening the other app, as Safari does.
@MainActor
enum GeckoExternalApps {
    /// Asks, then opens the app. For an Android intent link without the app,
    /// loads its fallback page through `loadFallback`.
    private static var askingSince: Date?
    private static var lastAsked: (url: String, time: Date)?
    private static var pendingTarget: URL?

    /// t.me links as Telegram's own link (tg://), so Telegram opens the channel,
    /// post or invitation itself, as Safari does through universal links.
    static func telegramAppURL(for url: URL) -> URL? {
        guard let host = url.host?.lowercased(), ["t.me", "telegram.me", "www.t.me"].contains(host) else { return nil }
        var parts = url.path.split(separator: "/").map(String.init)
        if parts.first == "s" { parts.removeFirst() }
        guard let first = parts.first, !first.isEmpty else { return nil }
        var components = URLComponents()
        components.scheme = "tg"
        if first == "joinchat", parts.count > 1 {
            components.host = "join"
            components.queryItems = [URLQueryItem(name: "invite", value: parts[1])]
        } else if first.hasPrefix("+") {
            components.host = "join"
            components.queryItems = [URLQueryItem(name: "invite", value: String(first.dropFirst()))]
        } else if ["share", "addstickers", "addemoji", "proxy", "socks", "setlanguage", "login", "c"].contains(first) {
            return nil
        } else {
            components.host = "resolve"
            var items = [URLQueryItem(name: "domain", value: first)]
            if parts.count > 1, Int(parts[1]) != nil { items.append(URLQueryItem(name: "post", value: parts[1])) }
            components.queryItems = items
        }
        guard let appURL = components.url else { return nil }
        let name = appName(for: appURL)
        GeckoDiagnostics.log("apps", "\(GeckoDiagnostics.short(url)) → \(appURL) app=\(name ?? "none")")
        guard name != nil else { return nil }
        return appURL
    }

    /// Asks whether to open `appURL` instead of loading the page; true if opened.
    static func askToOpenInstead(_ appURL: URL, from presenter: UIViewController) async -> Bool {
        let key = appURL.scheme?.lowercased() ?? appURL.absoluteString
        if let askingSince, Date().timeIntervalSince(askingSince) < 30 { return false }
        lastAsked = (key, Date())
        askingSince = Date()
        let confirmed = await confirm(appURL, from: presenter)
        askingSince = nil
        lastAsked = (key, Date())
        guard confirmed else {
            GeckoDiagnostics.log("apps", "declined \(appURL)")
            return false
        }
        let opened = await openApp(appURL)
        GeckoDiagnostics.log("apps", "opened \(appURL) → \(opened)")
        return opened
    }

    static func open(_ url: URL, from presenter: UIViewController, loadFallback: (URL) -> Void) async {
        let intent = AndroidIntentURL(url)
        guard let target = intent == nil ? url : intent?.appURL else {
            if let fallback = intent?.fallbackURL { loadFallback(fallback) }
            return
        }
        // The same link can reach us several ways (load request, pre-navigation,
        // hidden iframe, redirect), sometimes with slightly different URLs: ask
        // once per app, and not again just after the question was answered.
        let key = target.scheme?.lowercased() ?? target.absoluteString
        GeckoDiagnostics.log("apps", "request \(GeckoDiagnostics.short(target))")
        // While the question is shown, a fuller link to the same app (one path
        // reports "tg://resolve", another "tg://resolve?domain=channel")
        // replaces the one that will be opened.
        if let askingSince, Date().timeIntervalSince(askingSince) < 30 {
            if let pending = pendingTarget, pending.scheme?.lowercased() == key,
               target.absoluteString.count > pending.absoluteString.count {
                pendingTarget = target
            }
            return
        }
        if let lastAsked, lastAsked.url == key, Date().timeIntervalSince(lastAsked.time) < 5 { return }
        // No app installed for this link (Telegram's "Open in Telegram" button
        // without Telegram): nothing to ask; an Android intent link loads its
        // fallback page.
        if hasNoApp(for: target) {
            GeckoDiagnostics.log("apps", "no app for \(GeckoDiagnostics.short(target))")
            if let fallback = intent?.fallbackURL { loadFallback(fallback) }
            return
        }
        lastAsked = (key, Date())
        askingSince = Date()
        pendingTarget = target
        let confirmed = await confirm(target, from: presenter)
        askingSince = nil
        lastAsked = (key, Date())
        let chosen = pendingTarget ?? target
        pendingTarget = nil
        guard confirmed else { return }
        let opened = await openApp(chosen)
        GeckoDiagnostics.log("apps", "opened \(GeckoDiagnostics.short(chosen)) → \(opened)")
        if !opened, let fallback = intent?.fallbackURL {
            loadFallback(fallback)
        }
    }

    /// Opens the app; a link written without "//" ("tg:resolve?domain=…", as
    /// t.me's own button writes it) is tried again as "tg://resolve?domain=…".
    private static func openApp(_ url: URL) async -> Bool {
        if await UIApplication.shared.open(url) { return true }
        let string = url.absoluteString
        guard let scheme = url.scheme, !string.hasPrefix(scheme + "://"),
              let slashed = URL(string: scheme + "://" + String(string.dropFirst(scheme.count + 1))) else { return false }
        return await UIApplication.shared.open(slashed)
    }

    private static func confirm(_ url: URL, from presenter: UIViewController) async -> Bool {
        var top = presenter
        while let presented = top.presentedViewController, !presented.isBeingDismissed { top = presented }
        // If nothing can show the question, answer no rather than waiting forever
        // (a lost question blocked every later link to an app).
        guard top.viewIfLoaded?.window != nil, !top.isBeingDismissed, !top.isBeingPresented else { return false }
        return await withCheckedContinuation { continuation in
            let title: String
            if let name = appName(for: url) {
                title = fgLocalized("Open in “\(name)”?", "Ouvrir dans « \(name) » ?")
            } else {
                title = fgLocalized("Open in another app?", "Ouvrir dans une autre app ?")
            }
            let alert = UIAlertController(title: title, message: nil, preferredStyle: .alert)
            alert.addAction(UIAlertAction(title: fgLocalized("Cancel", "Annuler"), style: .cancel) { _ in
                continuation.resume(returning: false)
            })
            alert.addAction(UIAlertAction(title: fgLocalized("Open", "Ouvrir"), style: .default) { _ in
                continuation.resume(returning: true)
            })
            top.present(alert, animated: true) {
                if alert.presentingViewController == nil { continuation.resume(returning: false) }
            }
        }
    }
}

extension GeckoExternalApps {
    /// The installed app that handles `url`, from LaunchServices
    /// (LSApplicationWorkspace, available without a sandbox).
    static func appName(for url: URL) -> String? {
        guard let app = installedApps(for: url)?.first else { return nil }
        return app.value(forKey: "localizedName") as? String
    }

    /// True only when LaunchServices answered and no other app opens `url`
    /// (false when it couldn't be asked: then the question is still shown).
    static func hasNoApp(for url: URL) -> Bool {
        installedApps(for: url)?.isEmpty == true
    }

    /// The other apps that open `url`, or nil if LaunchServices can't be asked.
    private static func installedApps(for url: URL) -> [NSObject]? {
        guard let workspaceClass = NSClassFromString("LSApplicationWorkspace") as? NSObject.Type else { return nil }
        let defaultSelector = NSSelectorFromString("defaultWorkspace")
        let appsSelector = NSSelectorFromString("applicationsAvailableForOpeningURL:")
        guard workspaceClass.responds(to: defaultSelector),
              let workspace = workspaceClass.perform(defaultSelector)?.takeUnretainedValue() as? NSObject,
              workspace.responds(to: appsSelector),
              let apps = workspace.perform(appsSelector, with: url)?.takeUnretainedValue() as? [NSObject]
        else { return nil }
        return apps.filter { ($0.value(forKey: "bundleIdentifier") as? String) != Bundle.main.bundleIdentifier }
    }
}

/// `intent://host/path#Intent;scheme=tg;package=…;S.browser_fallback_url=…;end`
struct AndroidIntentURL {
    let appURL: URL?
    let fallbackURL: URL?

    init?(_ url: URL) {
        let string = url.absoluteString
        guard string.lowercased().hasPrefix("intent:"),
              let hashIndex = string.firstIndex(of: "#") else { return nil }
        let target = String(string[string.index(string.startIndex, offsetBy: "intent:".count)..<hashIndex])
        var fields: [String: String] = [:]
        for part in string[string.index(after: hashIndex)...].split(separator: ";") {
            let pair = part.split(separator: "=", maxSplits: 1).map(String.init)
            if pair.count == 2 { fields[pair[0]] = pair[1].removingPercentEncoding ?? pair[1] }
        }
        appURL = fields["scheme"].flatMap { URL(string: "\($0):\(target)") }
        fallbackURL = fields["S.browser_fallback_url"].flatMap { URL(string: $0) }
            .flatMap { ["http", "https"].contains($0.scheme?.lowercased() ?? "") ? $0 : nil }
    }
}
