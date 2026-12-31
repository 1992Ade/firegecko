// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at http://mozilla.org/MPL/2.0/

import UIKit

/// Shows web apps full screen, in a window above the browser.
///
/// A web app's home screen icon opens `firegecko-webapp://open?id=…`. When
/// FireGecko comes back to the foreground any other way (its own icon, its card
/// in the app switcher), the browser is shown again; the web app stays in
/// memory for the next time. Unlocking the device keeps the web app.
///
/// iOS shows the last picture of the app until it answers, which takes seconds
/// when it has to start again: leaving a web app, that picture is a plain one,
/// or the web app would seem to open each time instead of the browser.
@MainActor
final class WebAppPresenter {
    static let shared = WebAppPresenter()

    private var window: UIWindow?
    private var controllers: [String: WebAppViewController] = [:]
    private var lastOpen = Date.distantPast
    private var lockedWhileShowing = false
    private var wentToBackground = false
    private var backgroundDate = Date.distantPast
    private var cover: UIView?
    private init() {
        CFNotificationCenterAddObserver(
            CFNotificationCenterGetDarwinNotifyCenter(),
            nil,
            { _, _, _, _, _ in
                DispatchQueue.main.async {
                    MainActor.assumeIsolated { WebAppPresenter.shared.deviceDidLock() }
                }
            },
            "com.apple.springboard.lockcomplete" as CFString,
            nil,
            .deliverImmediately
        )
    }

    private func deviceDidLock() {
        guard isShowing else { return }
        // Locking puts the app in the background at the same moment. Later, the
        // web app had already been left (often told only on coming back).
        if wentToBackground, Date().timeIntervalSince(backgroundDate) > 2 { return }
        lockedWhileShowing = true
    }

    var isShowing: Bool { window.map { !$0.isHidden } ?? false }

    /// Returns true when the URL was a web app link.
    func handle(_ url: URL, scene: UIScene?) -> Bool {
        guard url.scheme?.lowercased() == WebAppInstaller.urlScheme else { return false }
        let id = URLComponents(url: url, resolvingAgainstBaseURL: false)?
            .queryItems?.first(where: { $0.name == "id" })?.value
        guard let id, let app = WebAppStore.shared.apps[id], let scene = scene as? UIWindowScene else { return true }
        lastOpen = Date()
        show(app, in: scene)
        return true
    }

    func sceneDidEnterBackground() {
        guard isShowing, let window else { return }
        wentToBackground = true
        backgroundDate = Date()
        // iOS takes the picture right after this.
        uncover()
        let cover = UIView(frame: window.bounds)
        cover.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        cover.backgroundColor = .systemBackground
        window.addSubview(cover)
        self.cover = cover
    }

    private func uncover() {
        cover?.removeFromSuperview()
        cover = nil
    }

    /// Only a return from the background counts: Face ID, the password AutoFill
    /// sheet, Control Center or a call make the app inactive without leaving it.
    func sceneDidBecomeActive() {
        guard isShowing, wentToBackground else { return }
        wentToBackground = false
        Task { @MainActor [self] in
            // The web app's link or the end of a lock may come just after.
            if !lockedWhileShowing { try? await Task.sleep(nanoseconds: 250_000_000) }
            defer {
                lockedWhileShowing = false
                uncover()
            }
            guard isShowing, Date().timeIntervalSince(lastOpen) > 1.5, !lockedWhileShowing else { return }
            hide()
        }
    }

    func hide() {
        window?.isHidden = true
        window?.rootViewController = nil
        UIApplication.shared.connectedScenes
            .compactMap { $0 as? UIWindowScene }
            .flatMap(\.windows)
            .first { $0 !== window && !$0.isHidden }?
            .makeKey()
    }

    func forget(_ id: String) {
        if let controller = controllers.removeValue(forKey: id), window?.rootViewController === controller {
            hide()
        }
    }

    private func show(_ app: WebApp, in scene: UIWindowScene) {
        let controller = controllers[app.id] ?? WebAppViewController(app: app)
        controllers[app.id] = controller
        let window = self.window ?? UIWindow(windowScene: scene)
        window.windowLevel = .normal + 1
        if window.rootViewController !== controller {
            window.rootViewController = controller
        }
        self.window = window
        uncover()
        window.makeKeyAndVisible()
    }
}
