// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at http://mozilla.org/MPL/2.0/

import Foundation
import WebKit

/// Starts a content process right after launch, while the home page is shown,
/// so the first page the user opens does not wait for it.
///
/// On iOS a content process is an extension process that also needs the JIT
/// attached; done on the first load, that made it take several seconds.
/// Like Firefox for Android's speculative session, FireGecko opens a hidden
/// session on about:blank, applies its Gecko prefs, and closes the session
/// once a real page has taken over. `dom.ipc.keepProcessesAlive.web` keeps the
/// process for the next page.
@MainActor
enum GeckoWarmup {
    private static var webView: GeckoWebView?
    private static var didRun = false

    static func start() {
        guard !didRun else { return }
        didRun = true
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) {
            MainActor.assumeIsolated { warm() }
        }
    }

    private static func warm() {
        let webView = GeckoWebView(frame: .zero, configuration: WKWebViewConfiguration())
        webView.load(URLRequest(url: URL(string: "about:blank")!))
        webView.geckoSession.setActive(false)
        self.webView = webView
        // Closing the session (deinit) leaves the process alive for the next page.
        DispatchQueue.main.asyncAfter(deadline: .now() + 20) {
            MainActor.assumeIsolated { self.webView = nil }
        }
    }
}
