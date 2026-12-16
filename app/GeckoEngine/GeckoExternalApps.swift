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
    static func open(_ url: URL, from presenter: UIViewController, loadFallback: (URL) -> Void) async {
        let intent = AndroidIntentURL(url)
        guard let target = intent == nil ? url : intent?.appURL else {
            if let fallback = intent?.fallbackURL { loadFallback(fallback) }
            return
        }
        guard await confirm(target, from: presenter) else { return }
        let opened = await UIApplication.shared.open(target)
        if !opened, let fallback = intent?.fallbackURL {
            loadFallback(fallback)
        }
    }

    private static func confirm(_ url: URL, from presenter: UIViewController) async -> Bool {
        var top = presenter
        while let presented = top.presentedViewController, !presented.isBeingDismissed { top = presented }
        return await withCheckedContinuation { continuation in
            let alert = UIAlertController(
                title: fgLocalized("Open in another app?", "Ouvrir dans une autre app ?"),
                message: url.scheme.map { "\($0)://" },
                preferredStyle: .alert
            )
            alert.addAction(UIAlertAction(title: fgLocalized("Cancel", "Annuler"), style: .cancel) { _ in
                continuation.resume(returning: false)
            })
            alert.addAction(UIAlertAction(title: fgLocalized("Open", "Ouvrir"), style: .default) { _ in
                continuation.resume(returning: true)
            })
            top.present(alert, animated: true)
        }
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
