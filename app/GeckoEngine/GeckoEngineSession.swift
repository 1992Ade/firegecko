// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at http://mozilla.org/MPL/2.0/

import Foundation
import GeckoView
import UIKit
import WebEngine

struct GeckoBackForwardListItem: EngineSessionBackForwardListItem {
    let url: URL
    let title: String?
    let index: Int
}

/// `EngineSession` wrapping a `GeckoSession`; translates GeckoView delegate
/// callbacks into `EngineSessionDelegate` events.
@MainActor
public final class GeckoEngineSession: NSObject, EngineSession {
    public weak var delegate: EngineSessionDelegate?
    nonisolated(unsafe) public var telemetryProxy: EngineTelemetryProxy?

    let geckoSession: GeckoSession
    private var canGoBack = false
    private var canGoForward = false
    private var sessionState: GeckoSessionState?
    private var pageZoom = PageZoomSetting.default

    public var isActive = false {
        didSet {
            guard isActive != oldValue else { return }
            geckoSession.setActive(isActive)
            geckoSession.setFocused(isActive)
        }
    }

    init(isPrivate: Bool, contextId: String?, displayMode: GeckoDisplayMode) {
        let base = GeckoSessionSettings.default
        geckoSession = GeckoSession(
            settings: GeckoSessionSettings(
                websiteMode: base.websiteMode,
                pageZoom: base.pageZoom,
                language: base.language,
                contextId: contextId,
                displayMode: displayMode
            ),
            isPrivateMode: isPrivate
        )
        super.init()
        attachDelegates()
        geckoSession.open()
    }

    private init(adopting session: GeckoSession) {
        geckoSession = session
        super.init()
        attachDelegates()
    }

    private func attachDelegates() {
        let handler = GeckoSessionEventHandler(owner: self)
        geckoSession.navigationDelegate = handler
        geckoSession.progressDelegate = handler
        geckoSession.contentDelegate = handler
    }

    // MARK: - Navigation

    public func load(browserURL: BrowserURL) {
        geckoSession.load(browserURL.url.absoluteString)
    }

    public func stopLoading() {
        geckoSession.stop()
    }

    public func reload(bypassCache: Bool) {
        geckoSession.reload(flags: bypassCache ? GeckoSessionLoadFlags.bypassCache : GeckoSessionLoadFlags.none)
    }

    public func goBack() {
        geckoSession.goBack()
    }

    public func goForward() {
        geckoSession.goForward()
    }

    public func scrollToTop() {
        geckoSession.scrollTo(.zero)
    }

    @available(iOS 16.0, *)
    public func showFindInPage(withSearchText searchText: String?) {
        guard let searchText, !searchText.isEmpty else { return }
        Task {
            _ = try? await geckoSession.findInPage(searchText)
            geckoSession.setFindInPageMatchHighlighting(true)
        }
    }

    // MARK: - History

    public func goToHistory(item: EngineSessionBackForwardListItem) {
        guard let item = item as? GeckoBackForwardListItem else { return }
        geckoSession.goToHistoryIndex(item.index)
    }

    public func currentHistoryItem() -> EngineSessionBackForwardListItem? {
        guard let state = sessionState, let index = state.currentHistoryIndex else { return nil }
        return historyItems(state)[safe: index]
    }

    public func getBackListItems() -> [EngineSessionBackForwardListItem] {
        guard let state = sessionState, let index = state.currentHistoryIndex else { return [] }
        return Array(historyItems(state).prefix(index))
    }

    public func getForwardListItems() -> [EngineSessionBackForwardListItem] {
        guard let state = sessionState, let index = state.currentHistoryIndex else { return [] }
        return Array(historyItems(state).dropFirst(index + 1))
    }

    private func historyItems(_ state: GeckoSessionState) -> [GeckoBackForwardListItem] {
        state.history.enumerated().compactMap { index, entry in
            guard let url = URL(string: entry.url) else { return nil }
            return GeckoBackForwardListItem(url: url, title: entry.title, index: index)
        }
    }

    /// `state` is what `serializedState()` returned.
    public func restore(state: Data) {
        guard let string = String(data: state, encoding: .utf8),
              let geckoState = GeckoSessionState(serializedString: string) else { return }
        geckoSession.restoreState(geckoState)
    }

    public func serializedState() -> Data? {
        sessionState?.serializedString()?.data(using: .utf8)
    }

    public func close() {
        geckoSession.close()
        delegate = nil
    }

    // MARK: - Tracking protection, images, zoom

    public func switchToStandardTrackingProtection() {
        GeckoRuntime.setDefaultPrefs([
            "privacy.trackingprotection.enabled": false,
            "privacy.trackingprotection.pbmode.enabled": true,
            "privacy.trackingprotection.socialtracking.enabled": true,
        ])
    }

    public func switchToStrictTrackingProtection() {
        GeckoRuntime.setDefaultPrefs([
            "privacy.trackingprotection.enabled": true,
            "privacy.trackingprotection.pbmode.enabled": true,
            "privacy.trackingprotection.socialtracking.enabled": true,
        ])
    }

    public func disableTrackingProtection() {
        GeckoRuntime.setDefaultPrefs([
            "privacy.trackingprotection.enabled": false,
            "privacy.trackingprotection.pbmode.enabled": false,
            "privacy.trackingprotection.socialtracking.enabled": false,
        ])
    }

    private static var imagesBlocked = false

    public func toggleNoImageMode() {
        Self.imagesBlocked.toggle()
        GeckoRuntime.setDefaultPrefs(["permissions.default.image": Self.imagesBlocked ? 2 : 1])
    }

    public func updatePageZoom(_ change: ZoomChangeValue) {
        let step = 10
        let level: Int
        switch change {
        case .increase: level = pageZoom.level + step
        case .decrease: level = pageZoom.level - step
        case .reset: level = PageZoomSetting.default.level
        case .set(let scale): level = Int((scale * 100).rounded())
        }
        pageZoom = PageZoomSetting(level: min(max(level, 30), 300))
        let current = geckoSession.settings
        geckoSession.updateSettings(GeckoSessionSettings(
            websiteMode: current.websiteMode,
            pageZoom: pageZoom,
            language: current.language,
            contextId: current.contextId,
            displayMode: current.displayMode
        ))
    }

    // MARK: - Events from GeckoSessionEventHandler

    fileprivate func onLocationChange(_ url: String?) {
        guard let url else { return }
        delegate?.onLocationChange(url: url)
    }

    fileprivate func onCanGoBack(_ value: Bool) {
        canGoBack = value
        delegate?.onNavigationStateChange(canGoBack: canGoBack, canGoForward: canGoForward)
    }

    fileprivate func onCanGoForward(_ value: Bool) {
        canGoForward = value
        delegate?.onNavigationStateChange(canGoBack: canGoBack, canGoForward: canGoForward)
    }

    fileprivate func onPageStart() {
        delegate?.onLoadingStateChange(loading: true)
        delegate?.onProgress(progress: 0)
    }

    fileprivate func onPageStop() {
        delegate?.onLoadingStateChange(loading: false)
        delegate?.onProgress(progress: 1)
    }

    fileprivate func onProgress(_ percent: Int) {
        delegate?.onProgress(progress: Double(percent) / 100)
    }

    fileprivate func onSessionState(_ state: GeckoSessionState) {
        sessionState = state
    }

    fileprivate func onTitle(_ title: String) {
        delegate?.onTitleChange(title: title)
    }

    fileprivate func onLoadError(_ error: WebRequestError) {
        let nsError = NSError(
            domain: "GeckoView.WebRequestError",
            code: 0,
            userInfo: [
                NSLocalizedDescriptionKey: error.kind.rawValue,
                NSURLErrorFailingURLStringErrorKey: error.uri ?? "",
            ]
        )
        delegate?.onErrorPageRequest(error: nsError)
    }

    fileprivate func onNewSession() -> GeckoSession {
        let session = GeckoSession(settings: geckoSession.settings, isPrivateMode: geckoSession.isPrivateMode)
        let engineSession = GeckoEngineSession(adopting: session)
        delegate?.onRequestOpenNewSession(engineSession)
        return session
    }

    fileprivate func onCloseRequest() {
        isActive = false
    }
}

/// Holds the GeckoView delegate conformances (GeckoSession retains its
/// delegates, so the owner is weak to avoid a cycle).
private final class GeckoSessionEventHandler: NavigationDelegate, ProgressDelegate, ContentDelegate {
    weak var owner: GeckoEngineSession?

    init(owner: GeckoEngineSession) {
        self.owner = owner
    }

    /// GeckoView delivers delegate calls on the main thread.
    private func onMain(_ body: @MainActor (GeckoEngineSession) -> Void) {
        MainActor.assumeIsolated {
            guard let owner else { return }
            body(owner)
        }
    }

    func onLocationChange(session: GeckoSession, url: String?, permissions: [ContentPermission]) {
        onMain { $0.onLocationChange(url) }
    }

    func onCanGoBack(session: GeckoSession, canGoBack: Bool) {
        onMain { $0.onCanGoBack(canGoBack) }
    }

    func onCanGoForward(session: GeckoSession, canGoForward: Bool) {
        onMain { $0.onCanGoForward(canGoForward) }
    }

    func onLoadError(session: GeckoSession, error: WebRequestError) -> String? {
        onMain { $0.onLoadError(error) }
        return nil
    }

    func onNewSession(session: GeckoSession, uri: String, windowId: String,
                      target: LoadRequestTarget) async -> GeckoSession? {
        await MainActor.run { owner?.onNewSession() }
    }

    func onPageStart(session: GeckoSession, url: String) {
        onMain { $0.onPageStart() }
    }

    func onPageStop(session: GeckoSession, success: Bool) {
        onMain { $0.onPageStop() }
    }

    func onProgressChange(session: GeckoSession, progress: Int) {
        onMain { $0.onProgress(progress) }
    }

    func onSessionStateChange(session: GeckoSession, sessionState: GeckoSessionState) {
        onMain { $0.onSessionState(sessionState) }
    }

    func onTitleChange(session: GeckoSession, title: String) {
        onMain { $0.onTitle(title) }
    }

    func onCloseRequest(session: GeckoSession) {
        onMain { $0.onCloseRequest() }
    }
}

private extension Array {
    subscript(safe index: Int) -> Element? {
        indices.contains(index) ? self[index] : nil
    }
}
