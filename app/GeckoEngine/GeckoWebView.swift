// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at http://mozilla.org/MPL/2.0/

import GeckoView
import UIKit
import WebEngine
import WebKit

/// Returned by the navigation methods in place of `WKNavigation`.
final class GeckoNavigation: NSObject {}

final class GeckoBackForwardItem: NSObject, EngineSessionBackForwardListItem {
    let url: URL
    let initialURL: URL
    let title: String?
    let index: Int

    init(url: URL, title: String?, index: Int) {
        self.url = url
        self.initialURL = url
        self.title = title
        self.index = index
    }
}

@MainActor
final class GeckoBackForwardList: NSObject {
    let backList: [GeckoBackForwardItem]
    let forwardList: [GeckoBackForwardItem]
    let currentItem: GeckoBackForwardItem?

    var backItem: GeckoBackForwardItem? { backList.last }
    var forwardItem: GeckoBackForwardItem? { forwardList.first }

    init(state: GeckoSessionState?) {
        let items = (state?.history ?? []).enumerated().compactMap { index, entry -> GeckoBackForwardItem? in
            let address = entry.url == GeckoWebView.homeStandIn ? "internal://local/about/home" : entry.url
            guard let url = URL(string: address) else { return nil }
            return GeckoBackForwardItem(url: url, title: entry.title, index: index)
        }
        let current = state?.currentHistoryIndex ?? items.count - 1
        backList = Array(items.prefix(max(current, 0)))
        forwardList = current + 1 < items.count ? Array(items.suffix(from: current + 1)) : []
        currentItem = items.indices.contains(current) ? items[current] : nil
    }

    func item(at offset: Int) -> GeckoBackForwardItem? {
        if offset == 0 { return currentItem }
        if offset < 0 { return backList.indices.contains(backList.count + offset) ? backList[backList.count + offset] : nil }
        return forwardList.indices.contains(offset - 1) ? forwardList[offset - 1] : nil
    }
}

/// Navigation events of a `GeckoWebView`, the Gecko counterpart of the parts of
/// `WKNavigationDelegate` / `WKUIDelegate` Firefox relies on.
@MainActor
protocol GeckoWebViewNavigationDelegate: AnyObject {
    func geckoWebView(_ webView: GeckoWebView, decidePolicyFor url: URL, isUserGesture: Bool, opensNewWindow: Bool) async -> Bool
    func geckoWebView(_ webView: GeckoWebView, didStartLoading url: URL?)
    func geckoWebView(_ webView: GeckoWebView, didCommit url: URL)
    func geckoWebView(_ webView: GeckoWebView, didFinishLoading success: Bool)
    func geckoWebView(_ webView: GeckoWebView, didFailWith error: NSError)
    func geckoWebView(_ webView: GeckoWebView, createWebViewFor url: URL, background: Bool) -> GeckoWebView?
    func geckoWebViewDidClose(_ webView: GeckoWebView)
    func geckoWebViewContentProcessDidTerminate(_ webView: GeckoWebView)
    func geckoWebView(_ webView: GeckoWebView, contextMenuFor element: ContextElement, at point: CGPoint)
    func geckoWebView(_ webView: GeckoWebView, didReceiveDownload response: WebResponse)
}

/// A Gecko-backed web view exposing the subset of the `WKWebView` API that
/// Firefox's Client uses (KVO-observable `url`, `title`, `isLoading`,
/// `estimatedProgress`, `canGoBack`, `canGoForward`), so `TabWebView` can
/// subclass it instead of `WKWebView`.
class GeckoWebView: UIView {
    let configuration: WKWebViewConfiguration
    let geckoSession: GeckoSession
    private let geckoView = GeckoView(frame: .zero)
    private var pullToRefresh: GeckoPullToRefresh?
    private var keyboardAvoidance: GeckoKeyboardAvoidance?
    private var sessionState: GeckoSessionState?
    private var eventHandler: GeckoWebViewEventHandler?
    private var isSecure = true
    private var pendingWindowId: String?
    /// Opened by a page (target=_blank, window.open), so closing it when its
    /// only navigation went to another app leaves no blank tab behind.
    private var isPopup = false
    private var promptHandler: GeckoWebViewPromptHandler?

    /// Kept for source compatibility; Gecko reports through `geckoNavigationDelegate`.
    weak var navigationDelegate: WKNavigationDelegate?
    weak var uiDelegate: WKUIDelegate?
    weak var geckoNavigationDelegate: GeckoWebViewNavigationDelegate?

    @objc dynamic private(set) var url: URL?
    @objc dynamic private(set) var title: String?
    @objc dynamic private(set) var isLoading = false
    @objc dynamic private(set) var estimatedProgress: Double = 0
    @objc dynamic private(set) var canGoBack = false
    @objc dynamic private(set) var canGoForward = false
    @objc dynamic var hasOnlySecureContent: Bool { isSecure }

    /// Gecko scrolls its own content; this view mirrors the page's scroll offset
    /// for the toolbar and pull-to-refresh code.
    let scrollView = UIScrollView()

    var customUserAgent: String?
    var allowsBackForwardNavigationGestures = false {
        didSet { updateNavigationGestures() }
    }
    /// The page's processed web app manifest, if it has one.
    fileprivate(set) var webAppManifest: [String: Any]?
    /// Desktop site requested for this tab; applied on the next load.
    var prefersDesktopSite = false
    private var navigationGestures: [UIScreenEdgePanGestureRecognizer] = []
    private lazy var swipeIndicator = GeckoSwipeIndicator()
    var allowsLinkPreview = true
    var isInspectable = false
    var isFindInteractionEnabled = false
    @available(iOS 16.0, *)
    var findInteraction: UIFindInteraction? { nil }
    var serverTrust: SecTrust? { nil }
    var underPageBackgroundColor: UIColor? = nil
    var obscuredContentInsets: UIEdgeInsets = .zero

    var backForwardList: GeckoBackForwardList { GeckoBackForwardList(state: sessionState) }

    /// Session history as Data (replaces `WKWebView.interactionState`).
    var interactionState: Any? {
        get { sessionState?.serializedString()?.data(using: .utf8) }
        set {
            guard let data = newValue as? Data,
                  let string = String(data: data, encoding: .utf8),
                  let state = GeckoSessionState(serializedString: string) else { return }
            geckoSession.restoreState(state)
        }
    }

    init(frame: CGRect, configuration: WKWebViewConfiguration, isPrivate: Bool = false, settings: GeckoSessionSettings = .default) {
        self.configuration = configuration
        geckoSession = GeckoSession(settings: settings, isPrivateMode: isPrivate)
        super.init(frame: frame)

        scrollView.isUserInteractionEnabled = false
        scrollView.isHidden = true
        addSubview(scrollView)

        geckoView.translatesAutoresizingMaskIntoConstraints = false
        addSubview(geckoView)
        NSLayoutConstraint.activate([
            geckoView.topAnchor.constraint(equalTo: topAnchor),
            geckoView.leadingAnchor.constraint(equalTo: leadingAnchor),
            geckoView.bottomAnchor.constraint(equalTo: bottomAnchor),
            geckoView.trailingAnchor.constraint(equalTo: trailingAnchor),
        ])
        keyboardAvoidance = GeckoKeyboardAvoidance(geckoView: geckoView)
        pullToRefresh = GeckoPullToRefresh(geckoView: geckoView, in: self) { [weak self] in
            _ = self?.reload()
        }

        eventHandler = GeckoWebViewEventHandler(owner: self)
        let prompts = GeckoWebViewPromptHandler(window: { [weak self] in self?.window })
        promptHandler = prompts
        attachDelegates()
        NotificationCenter.default.addObserver(self, selector: #selector(applicationDidBecomeActive),
                                               name: UIApplication.didBecomeActiveNotification, object: nil)
    }

    /// Closing a session drops its delegates: set again before it reopens
    /// (Gecko also reads then which events are wanted).
    private func attachDelegates() {
        geckoSession.navigationDelegate = eventHandler
        geckoSession.progressDelegate = eventHandler
        geckoSession.contentDelegate = eventHandler
        geckoSession.scrollDelegate = eventHandler
        geckoSession.promptDelegate = promptHandler
        geckoSession.permissionDelegate = promptHandler
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    deinit {
        // A closed tab or web app must close its Gecko window too: otherwise
        // its page keeps running in a content process (scripts, timers,
        // memory) for as long as FireGecko runs. Reynard closes its sessions
        // the same way when a tab is closed.
        nonisolated(unsafe) let session = geckoSession
        DispatchQueue.main.async {
            if session.isOpen() { session.close() }
        }
    }

    /// Opens the Gecko window and shows it; `windowId` is set when Gecko asked
    /// for this view as a new window (target=_blank / window.open).
    func openSessionIfNeeded() {
        guard !geckoSession.isOpen() else { return }
        GeckoRuntimePreferences.applyOnce()
        attachDelegates()
        geckoSession.open(windowId: pendingWindowId)
        pendingWindowId = nil
        geckoView.session = geckoSession
    }

    /// Where the user last touched the page, for anchoring pickers and menus
    /// next to the element they tapped.
    private(set) var lastTouch: (point: CGPoint, time: Date)?

    override func hitTest(_ point: CGPoint, with event: UIEvent?) -> UIView? {
        if event?.type == .touches { lastTouch = (point, Date()) }
        return super.hitTest(point, with: event)
    }

    /// The last touch in `view`'s coordinates, if it happened in the last seconds.
    func recentTouch(in view: UIView, within seconds: TimeInterval = 3) -> CGPoint? {
        guard let lastTouch, Date().timeIntervalSince(lastTouch.time) < seconds else { return nil }
        return convert(lastTouch.point, to: view)
    }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        if !needsRestore { openSessionIfNeeded() }
        if geckoSession.isOpen() { geckoSession.setActive(window != nil) }
        if window != nil { GeckoRuntimePreferences.matchIdentity(desktop: prefersDesktopSite) }
        if window != nil, needsRestore { restorePage() }
    }

    // MARK: - Lost pages

    /// The page's process died (iOS kills it when memory runs short, or after
    /// a while in the background). It can't be reloaded: its Gecko window must
    /// be opened again, otherwise the tab stays white.
    private var needsRestore = false
    private var recentLosses: [Date] = []
    /// The page being opened again, until it is really back: the new window
    /// starts on about:blank, which must not replace it.
    private var lostPage: (url: URL?, state: GeckoSessionState?)?
    private var stateSinceLoss: GeckoSessionState?
    private var isReopening = false
    private var lossNotice: UIButton?

    private func rememberLostPage() {
        needsRestore = true
        if lostPage == nil { lostPage = (url, sessionState) }
        stateSinceLoss = nil
    }

    private func forgetLostPage() {
        guard lostPage != nil else { return }
        lostPage = nil
        if let stateSinceLoss { sessionState = stateSinceLoss }
        stateSinceLoss = nil
    }

    /// Instead of an empty page, once FireGecko stops trying.
    private func showLossNotice() {
        guard lossNotice == nil else { return }
        let notice = UIButton(type: .system)
        notice.setTitle(fgLocalized("This page stopped several times.\nTap to try again.",
                                    "Cette page s’est arrêtée plusieurs fois.\nTouchez pour réessayer."), for: .normal)
        notice.titleLabel?.numberOfLines = 0
        notice.titleLabel?.textAlignment = .center
        notice.frame = bounds
        notice.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        notice.addTarget(self, action: #selector(retryLostPage), for: .touchUpInside)
        addSubview(notice)
        lossNotice = notice
    }

    @objc private func retryLostPage() {
        recentLosses = []
        restorePage()
    }

    @objc private func applicationDidBecomeActive() {
        if needsRestore, window != nil { restorePage() }
    }

    /// Opens a lost page again, with its history, scroll position and forms.
    private func restorePage() {
        // Processes started in the background are killed again.
        guard needsRestore, UIApplication.shared.applicationState != .background else { return }
        needsRestore = false
        isReopening = true
        defer { isReopening = false }
        lossNotice?.removeFromSuperview()
        lossNotice = nil
        let page = lostPage ?? (url, sessionState)
        lostPage = page
        geckoSession.close()
        openSessionIfNeeded()
        geckoSession.setActive(window != nil)
        beginLoading()
        applyWebsiteMode(for: page.url)
        if let state = page.state, !state.history.isEmpty {
            geckoSession.restoreState(state)
        } else if let url = page.url {
            load(URLRequest(url: url))
        }
        GeckoDiagnostics.log("restore", GeckoDiagnostics.short(page.url))
    }

    fileprivate func onCrash() {
        GeckoDiagnostics.log("crash", GeckoDiagnostics.short(lostPage?.url ?? url))
        rememberLostPage()
        isLoading = false
        // A page that keeps dying: stop here, Reload still opens it again.
        recentLosses = recentLosses.filter { $0.timeIntervalSinceNow > -60 } + [Date()]
        if recentLosses.count <= 3 {
            geckoNavigationDelegate?.geckoWebViewContentProcessDidTerminate(self)
        }
        if needsRestore, window != nil, UIApplication.shared.applicationState != .background { showLossNotice() }
    }

    // MARK: - Navigation

    /// Immediate feedback (progress bar) while Gecko starts the load.
    private func beginLoading() {
        if !isLoading { isLoading = true }
        if estimatedProgress >= 1 || estimatedProgress == 0 { estimatedProgress = 0.05 }
    }

    @discardableResult
    func load(_ request: URLRequest) -> GeckoNavigation? {
        guard let url = request.url else { return nil }
        if !isReopening {
            lostPage = nil
            stateSinceLoss = nil
            lossNotice?.removeFromSuperview()
            lossNotice = nil
        }
        if needsRestore {
            needsRestore = false
            geckoSession.close()
        }
        openSessionIfNeeded()
        beginLoading()
        if Self.isHome(url) {
            homeURL = url
            geckoSession.load(Self.homeStandIn)
            return GeckoNavigation()
        }
        applyWebsiteMode(for: url)
        let bypass = request.cachePolicy == .reloadIgnoringLocalAndRemoteCacheData
        geckoSession.load(url.absoluteString, flags: bypass ? GeckoSessionLoadFlags.bypassCache : GeckoSessionLoadFlags.none)
        return GeckoNavigation()
    }

    @discardableResult
    func loadFileURL(_ url: URL, allowingReadAccessTo readAccessURL: URL) -> GeckoNavigation? {
        load(URLRequest(url: url))
    }

    @discardableResult
    func loadHTMLString(_ string: String, baseURL: URL?) -> GeckoNavigation? {
        let encoded = Data(string.utf8).base64EncodedString()
        guard let url = URL(string: "data:text/html;charset=utf-8;base64,\(encoded)") else { return nil }
        return load(URLRequest(url: url))
    }

    @discardableResult
    func reload() -> GeckoNavigation? {
        if needsRestore {
            restorePage()
            return GeckoNavigation()
        }
        beginLoading()
        applyWebsiteMode(for: url)
        geckoSession.reload()
        return GeckoNavigation()
    }

    @discardableResult
    func reloadFromOrigin() -> GeckoNavigation? {
        if needsRestore {
            restorePage()
            return GeckoNavigation()
        }
        beginLoading()
        applyWebsiteMode(for: url)
        geckoSession.reload(flags: GeckoSessionLoadFlags.bypassCache)
        return GeckoNavigation()
    }

    func stopLoading() {
        geckoSession.stop()
    }

    @discardableResult
    func goBack() -> GeckoNavigation? {
        guard canGoBack else { return nil }
        beginLoading()
        geckoSession.goBack()
        return GeckoNavigation()
    }

    @discardableResult
    func goForward() -> GeckoNavigation? {
        guard canGoForward else { return nil }
        beginLoading()
        geckoSession.goForward()
        return GeckoNavigation()
    }

    @discardableResult
    func go(to item: GeckoBackForwardItem) -> GeckoNavigation? {
        geckoSession.goToHistoryIndex(item.index)
        return GeckoNavigation()
    }

    /// The request of a link carried the identity of the page it was on: from
    /// Google's results (Chrome for Android's), a site was asked for as Chrome,
    /// then read Firefox for iPhone in the page. Bot protections see that.
    fileprivate func prepareIdentity(for url: URL) { applyWebsiteMode(for: url) }

    fileprivate func applyWebsiteMode(for url: URL?) {
        guard let url, ["http", "https", "moz-extension"].contains(url.scheme?.lowercased() ?? "") else { return }
        let mode = GeckoWebsiteMode.setting(for: url, desktop: prefersDesktopSite)
        let current = geckoSession.settings
        if window != nil { GeckoRuntimePreferences.matchIdentity(desktop: prefersDesktopSite) }
        guard current.websiteMode != mode else { return }
        GeckoDiagnostics.log("identity", "\(url.host ?? "?") → \(mode.userAgentOverride ?? "default UA")")
        geckoSession.updateSettings(GeckoSessionSettings(
            websiteMode: mode,
            pageZoom: current.pageZoom,
            language: current.language,
            contextId: current.contextId,
            displayMode: current.displayMode
        ))
    }

    // MARK: - Back/forward swipe

    private func updateNavigationGestures() {
        navigationGestures.forEach(removeGestureRecognizer)
        navigationGestures = []
        guard allowsBackForwardNavigationGestures else { return }
        for edge in [UIRectEdge.left, .right] {
            let gesture = UIScreenEdgePanGestureRecognizer(target: self, action: #selector(handleEdgeSwipe(_:)))
            gesture.edges = edge
            addGestureRecognizer(gesture)
            navigationGestures.append(gesture)
        }
    }

    @objc private func handleEdgeSwipe(_ gesture: UIScreenEdgePanGestureRecognizer) {
        let isBack = gesture.edges == .left
        guard isBack ? canGoBack : canGoForward else { return }
        let distance = abs(gesture.translation(in: self).x)
        let threshold = min(bounds.width * 0.3, 120)
        switch gesture.state {
        case .began:
            swipeIndicator.attach(to: self, isBack: isBack)
        case .changed:
            swipeIndicator.update(progress: distance / threshold)
        case .ended:
            let velocity = abs(gesture.velocity(in: self).x)
            if distance >= threshold || (distance > threshold / 3 && velocity > 800) {
                _ = isBack ? goBack() : goForward()
            }
            swipeIndicator.finish()
        default:
            swipeIndicator.finish()
        }
    }

    func setPageZoom(_ scale: CGFloat) {
        let current = geckoSession.settings
        geckoSession.updateSettings(GeckoSessionSettings(
            websiteMode: current.websiteMode,
            pageZoom: PageZoomSetting(level: Int((scale * 100).rounded())),
            language: current.language,
            contextId: current.contextId,
            displayMode: current.displayMode
        ))
    }

    // MARK: - Scripts
    // Gecko has no direct script evaluation from the embedder; features that
    // depend on it get no result until they move to a built-in WebExtension.

    func evaluateJavaScript(_ javaScriptString: String,
                            completionHandler: (@MainActor (Any?, (any Error)?) -> Void)? = nil) {
        completionHandler?(nil, GeckoWebViewError.scriptsUnsupported)
    }

    func evaluateJavascriptInDefaultContentWorld(_ javascript: String) {}

    func evaluateJavascriptInDefaultContentWorld(_ javascript: String,
                                                 _ frame: WKFrameInfo? = nil,
                                                 _ completion: @escaping @MainActor (Any?, Error?) -> Void) {
        completion(nil, GeckoWebViewError.scriptsUnsupported)
    }

    func evaluateJavascriptInCustomContentWorld(_ javascript: String, in contentWorld: WKContentWorld) {}

    func callAsyncJavaScriptInDefaultContentWorld(_ script: String,
                                                  arguments: [String: Any] = [:],
                                                  completionHandler: (@MainActor (Result<Any, Error>) -> Void)? = nil) {
        completionHandler?(.failure(GeckoWebViewError.scriptsUnsupported))
    }

    func evaluateJavaScript(_ javaScript: String, in frame: WKFrameInfo?, in contentWorld: WKContentWorld,
                            completionHandler: (@MainActor (Result<Any, Error>) -> Void)? = nil) {
        completionHandler?(.failure(GeckoWebViewError.scriptsUnsupported))
    }

    func evaluateJavaScript(_ javaScript: String, in frame: WKFrameInfo? = nil,
                            contentWorld: WKContentWorld) async throws -> Any? {
        throw GeckoWebViewError.scriptsUnsupported
    }

    func callAsyncJavaScript(_ functionBody: String, arguments: [String: Any] = [:], in frame: WKFrameInfo? = nil,
                             contentWorld: WKContentWorld) async throws -> Any? {
        throw GeckoWebViewError.scriptsUnsupported
    }

    // MARK: - PDF

    func pdf(configuration: WKPDFConfiguration = WKPDFConfiguration()) async throws -> Data {
        let fileURL = try await geckoSession.printToPDF()
        return try Data(contentsOf: fileURL)
    }

    func createPDF(configuration: WKPDFConfiguration = WKPDFConfiguration(),
                   completionHandler: @escaping @MainActor (Result<Data, Error>) -> Void) {
        Task { @MainActor in
            do {
                completionHandler(.success(try await pdf(configuration: configuration)))
            } catch {
                completionHandler(.failure(error))
            }
        }
    }

    func replaceLocation(with url: URL) {
        if Self.isHome(url) { homeURL = url }
        let address = Self.isHome(url) ? Self.homeStandIn : url.absoluteString
        geckoSession.load(address, flags: GeckoSessionLoadFlags.replaceHistory)
    }

    func setAllMediaPlaybackSuspended(_ suspended: Bool, completionHandler: (@MainActor () -> Void)? = nil) {
        suspended ? geckoSession.mediaSession.pause() : geckoSession.mediaSession.play()
        completionHandler?()
    }

    func pauseAllMediaPlayback() async {
        geckoSession.mediaSession.pause()
    }

    // MARK: - Snapshots

    func takeSnapshot(with configuration: WKSnapshotConfiguration?,
                      completionHandler: @escaping @MainActor (UIImage?, Error?) -> Void) {
        geckoSession.snapshot(scale: window?.screen.scale ?? UIScreen.main.scale) { image in
            MainActor.assumeIsolated { completionHandler(image, nil) }
        }
    }

    // MARK: - Events (from GeckoWebViewEventHandler)

    /// Firefox's home page (internal://local/about/home) is drawn natively over
    /// the web view; with WebKit, Firefox answers that address with an empty
    /// page. Gecko doesn't know the scheme and failed the load (unknownProtocol)
    /// in every new tab. Gecko gets an empty page of its own instead, and
    /// reports it back as the home address, so Back still returns home.
    static let homeStandIn = "about:blank#firegecko-home"
    private var homeURL = URL(string: "internal://local/about/home")!

    static func isHome(_ url: URL) -> Bool {
        url.scheme?.lowercased() == "internal" && url.path == "/about/home"
    }

    /// The address Firefox should see for what Gecko reports.
    private func firefoxAddress(_ string: String) -> String {
        string == Self.homeStandIn ? homeURL.absoluteString : string
    }

    fileprivate func onLocationChange(_ reported: String?) {
        guard let reported else { return }
        if lostPage != nil {
            if reported == "about:blank" { return }
            forgetLostPage()
        }
        let string = firefoxAddress(reported)
        guard let newURL = URL(string: string) else { return }
        if isPopup, url?.absoluteString != string { GeckoDiagnostics.log("popup", "location \(string.prefix(160))") }
        url = newURL
        geckoNavigationDelegate?.geckoWebView(self, didCommit: newURL)
        // From Gecko's first about:blank, the home stand-in is a jump within
        // the same page: Gecko reports no page start or stop for it.
        if reported == Self.homeStandIn, isLoading { onPageStop(true) }
    }

    fileprivate func onPageStart(_ reported: String) {
        let string = firefoxAddress(reported)
        webAppManifest = nil
        isLoading = true
        estimatedProgress = 0.1
        // Navigations Gecko doesn't ask about (some links, redirects, history)
        // still get the new site's identity, at least for what the page reads
        // and loads from here on.
        if let url = URL(string: string) { applyWebsiteMode(for: url) }
        if isPopup { GeckoDiagnostics.log("popup", "start \(string.prefix(160))") }
        geckoNavigationDelegate?.geckoWebView(self, didStartLoading: URL(string: string))
    }

    fileprivate func onPageStop(_ success: Bool) {
        estimatedProgress = 1
        isLoading = false
        geckoNavigationDelegate?.geckoWebView(self, didFinishLoading: success)
    }

    fileprivate func onProgress(_ percent: Int) {
        estimatedProgress = Double(percent) / 100
    }

    fileprivate func onSecurityChange(_ secure: Bool) {
        willChangeValue(for: \.hasOnlySecureContent)
        isSecure = secure
        didChangeValue(for: \.hasOnlySecureContent)
    }

    fileprivate func onSessionState(_ state: GeckoSessionState) {
        if lostPage != nil { stateSinceLoss = state } else { sessionState = state }
    }

    fileprivate func onTitle(_ newTitle: String) {
        title = newTitle
    }

    fileprivate func onCanGoBack(_ value: Bool) { canGoBack = value }
    fileprivate func onCanGoForward(_ value: Bool) { canGoForward = value }

    fileprivate func onScroll(x: Int, y: Int) {
        scrollView.contentOffset = CGPoint(x: x, y: y)
    }

    fileprivate func onLoadError(_ error: WebRequestError) {
        let nsError = NSError(
            domain: "GeckoView.WebRequestError",
            code: NSURLErrorUnknown,
            userInfo: [
                NSLocalizedDescriptionKey: error.kind.rawValue,
                NSURLErrorFailingURLStringErrorKey: error.uri ?? "",
            ]
        )
        geckoNavigationDelegate?.geckoWebView(self, didFailWith: nsError)
    }

    fileprivate func decidePolicy(for request: LoadRequest) async -> AllowOrDeny {
        guard let url = URL(string: request.uri), let delegate = geckoNavigationDelegate else { return .allow }
        let allowed = await delegate.geckoWebView(
            self, decidePolicyFor: url, isUserGesture: request.hasUserGesture, opensNewWindow: request.target != .current
        )
        GeckoDiagnostics.log("load", "\(GeckoDiagnostics.short(url)) target=\(request.target) gesture=\(request.hasUserGesture) popup=\(isPopup) → \(allowed ? "allow" : "deny")")
        if allowed, request.target != .current { lastLinkToNewTab = (url.absoluteString, Date()) }
        // A new window whose first navigation went to another app (tg://…):
        // close it instead of leaving an about:blank tab, as Safari does.
        if !allowed, isPopup, request.target == .current,
           !["http", "https"].contains(url.scheme?.lowercased() ?? ""),
           self.url == nil || self.url?.absoluteString == "about:blank" {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { [weak self] in
                MainActor.assumeIsolated {
                    guard let self, self.url == nil || self.url?.absoluteString == "about:blank" else { return }
                    self.geckoNavigationDelegate?.geckoWebViewDidClose(self)
                }
            }
        }
        if allowed, request.target == .current, ["http", "https"].contains(url.scheme?.lowercased() ?? "") {
            beginLoading()
            // Updated before the load is allowed, so the request already carries
            // the right user agent (no second load once the page has started).
            applyWebsiteMode(for: url)
        }
        return allowed ? .allow : .deny
    }

    /// A link the page asked to open in a new tab (target=_blank), just
    /// allowed: Gecko then opens the new window but, on iOS, never loads the
    /// link in it (journal, 2026-12-20: every such tab stayed on about:blank).
    private var lastLinkToNewTab: (uri: String, time: Date)?

    fileprivate func newWindow(uri: String, windowId: String, target: LoadRequestTarget) -> GeckoSession? {
        GeckoDiagnostics.log("newWindow", "\(uri.isEmpty ? "(empty)" : String(uri.prefix(160))) target=\(target)")
        // window.open() without an address (Telegram, many "open in a new tab"
        // scripts): the page then sets the new window's location itself. Gecko
        // sends an empty address; refusing it made window.open return null.
        guard let url = uri.isEmpty ? URL(string: "about:blank") : URL(string: uri) else { return nil }
        // A new window straight to another app (target=_blank href="tg://…"):
        // ask to open the app, without opening an empty tab.
        let scheme = url.scheme?.lowercased() ?? ""
        if !scheme.isEmpty, !["http", "https", "about", "data", "blob", "javascript", "file"].contains(scheme) {
            if let delegate = geckoNavigationDelegate {
                Task { @MainActor in
                    _ = await delegate.geckoWebView(self, decidePolicyFor: url, isUserGesture: true, opensNewWindow: false)
                }
            }
            return nil
        }
        guard let child = geckoNavigationDelegate?.geckoWebView(self, createWebViewFor: url, background: target == .background)
        else { return nil }
        child.isPopup = true
        child.pendingWindowId = windowId
        child.prefersDesktopSite = prefersDesktopSite
        // window.open loads without asking onLoadRequest: set the pop-up's user
        // agent first, so the window opens with it (Google's sign-in pop-up
        // flagged the default one).
        child.applyWebsiteMode(for: url)
        // The opener waits for the new window: open it now, not when its tab
        // is first shown (sign-in pop-ups stayed blank).
        child.openSessionIfNeeded()
        // A link opened in a new tab whose page never started (the tab stayed
        // on about:blank): load it in the tab ourselves, at once for a link
        // the page opened with target=_blank, after 4 s for anything else.
        let isLinkToNewTab = lastLinkToNewTab.map { $0.uri == url.absoluteString && Date().timeIntervalSince($0.time) < 2 } ?? false
        lastLinkToNewTab = nil
        if ["http", "https"].contains(scheme) {
            DispatchQueue.main.asyncAfter(deadline: .now() + (isLinkToNewTab ? 0.3 : 4)) { [weak child] in
                MainActor.assumeIsolated {
                    guard let child, !child.isLoading,
                          child.url == nil || child.url?.absoluteString == "about:blank" else { return }
                    GeckoDiagnostics.log("popup", "never started, loading \(GeckoDiagnostics.short(url))")
                    child.load(URLRequest(url: url))
                }
            }
        }
        return child.geckoSession
    }

    fileprivate func onClose() {
        geckoNavigationDelegate?.geckoWebViewDidClose(self)
    }

    fileprivate func onContextMenu(_ element: ContextElement, x: Int, y: Int) {
        geckoNavigationDelegate?.geckoWebView(self, contextMenuFor: element, at: CGPoint(x: x, y: y))
    }
}

enum GeckoWebViewError: Error {
    case scriptsUnsupported
}

private final class GeckoWebViewEventHandler: NavigationDelegate, ProgressDelegate, ContentDelegate, ScrollDelegate {
    weak var owner: GeckoWebView?

    init(owner: GeckoWebView) {
        self.owner = owner
    }

    private func onMain(_ body: @MainActor (GeckoWebView) -> Void) {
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

    func onLoadRequest(session: GeckoSession, request: LoadRequest) async -> AllowOrDeny {
        guard let owner = await MainActor.run(body: { [weak self] in self?.owner }) else { return .allow }
        return await owner.decidePolicy(for: request)
    }

    static let browserSchemes: Set<String> = [
        "", "http", "https", "about", "data", "blob", "javascript", "file", "view-source",
        "moz-extension", "resource", "chrome", "internal", "moz-icon",
    ]

    /// Reynard's engine reports links to other apps (tg://, intent://…) here,
    /// before Gecko tries to load them, instead of in onLoadRequest.
    func onPreNavigation(session: GeckoSession, request: LoadRequest) async -> AllowOrDeny {
        let scheme = URL(string: request.uri)?.scheme?.lowercased() ?? ""
        // Asked for the page itself only, before its request leaves.
        if scheme == "http" || scheme == "https", let url = URL(string: request.uri) {
            await MainActor.run { [weak self] in self?.owner?.prepareIdentity(for: url) }
            return .allow
        }
        // Then only links to other apps; Firefox's own pages (internal://) and
        // Gecko's schemes load as usual.
        guard !Self.browserSchemes.contains(scheme) else { return .allow }
        guard let owner = await MainActor.run(body: { [weak self] in self?.owner }) else { return .allow }
        return await owner.decidePolicy(for: request)
    }

    /// Pages often open an app from a hidden iframe (`<iframe src="tg://…">`):
    /// subframe loads don't reach onLoadRequest, so ask about the app here.
    func onSubframeLoadRequest(session: GeckoSession, request: LoadRequest) async -> AllowOrDeny {
        let frameURL = URL(string: request.uri)
        let scheme = frameURL?.scheme?.lowercased() ?? ""
        let frameText = String(request.uri.prefix(160))
        await MainActor.run { GeckoDiagnostics.log("subframe", frameText) }
        guard !Self.browserSchemes.contains(scheme) else { return .allow }
        guard let owner = await MainActor.run(body: { [weak self] in self?.owner }) else { return .deny }
        _ = await owner.decidePolicy(for: request)
        return .deny
    }

    func onLoadError(session: GeckoSession, error: WebRequestError) -> String? {
        let errorText = "\(error.uri?.prefix(160) ?? "?") \(error)"
        onMain { _ in GeckoDiagnostics.log("loadError", errorText) }
        // A redirect to another app (HTTP 302 to tg://…) ends here as an
        // unknown protocol: ask to open the app instead of a blank page.
        if let uri = error.uri, let url = URL(string: uri),
           let scheme = url.scheme?.lowercased(), !Self.browserSchemes.contains(scheme) {
            onMain { owner in
                Task { @MainActor in
                    _ = await owner.geckoNavigationDelegate?.geckoWebView(
                        owner, decidePolicyFor: url, isUserGesture: true, opensNewWindow: false
                    )
                }
            }
        }
        onMain { $0.onLoadError(error) }
        return nil
    }

    func onNewSession(session: GeckoSession, uri: String, windowId: String,
                      target: LoadRequestTarget) async -> GeckoSession? {
        await MainActor.run { [weak self] in self?.owner?.newWindow(uri: uri, windowId: windowId, target: target) }
    }

    func onPageStart(session: GeckoSession, url: String) {
        onMain { $0.onPageStart(url) }
    }

    func onPageStop(session: GeckoSession, success: Bool) {
        onMain { $0.onPageStop(success) }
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
        onMain { $0.onClose() }
    }

    func onCrash(session: GeckoSession) {
        onMain { $0.onCrash() }
    }

    func onKill(session: GeckoSession) {
        onMain { $0.onCrash() }
    }

    func onContextMenu(session: GeckoSession, screenX: Int, screenY: Int, element: ContextElement) {
        onMain { $0.onContextMenu(element, x: screenX, y: screenY) }
    }

    func onWebAppManifest(session: GeckoSession, manifest: Any) {
        onMain { $0.webAppManifest = manifest as? [String: Any] }
    }

    func onExternalResponse(session: GeckoSession, response: WebResponse) {
        onMain { $0.geckoNavigationDelegate?.geckoWebView($0, didReceiveDownload: response) }
    }

    func onScrollChanged(session: GeckoSession, scrollX: Int, scrollY: Int) {
        onMain { $0.onScroll(x: scrollX, y: scrollY) }
    }
}

/// Arrow that slides in from the screen edge while swiping back or forward.
private final class GeckoSwipeIndicator: UIImageView {
    private var isBack = true
    private var didReachThreshold = false
    private let feedback = UIImpactFeedbackGenerator(style: .light)

    init() {
        // Green at the screen edge, yellow towards the middle (mirrored for
        // forward by `attach`).
        super.init(image: UIImage.fireGeckoGradientSymbol("chevron.backward.circle.fill", pointSize: 34, edgeAt: .leading))
        alpha = 0
        isUserInteractionEnabled = false
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    func attach(to view: UIView, isBack: Bool) {
        self.isBack = isBack
        didReachThreshold = false
        transform = isBack ? .identity : CGAffineTransform(scaleX: -1, y: 1)
        sizeToFit()
        view.addSubview(self)
        center = CGPoint(x: isBack ? -bounds.width / 2 : view.bounds.width + bounds.width / 2, y: view.bounds.midY)
        feedback.prepare()
    }

    func update(progress: CGFloat) {
        guard let view = superview else { return }
        let clamped = min(max(progress, 0), 1)
        let offset = (bounds.width + 16) * clamped
        center.x = isBack ? -bounds.width / 2 + offset : view.bounds.width + bounds.width / 2 - offset
        alpha = 0.3 + 0.7 * clamped
        if clamped >= 1, !didReachThreshold {
            didReachThreshold = true
            feedback.impactOccurred()
        } else if clamped < 1 {
            didReachThreshold = false
        }
    }

    func finish() {
        UIView.animate(withDuration: 0.2, animations: { self.alpha = 0 }, completion: { _ in self.removeFromSuperview() })
    }
}
