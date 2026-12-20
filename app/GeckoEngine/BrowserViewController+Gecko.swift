// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at http://mozilla.org/MPL/2.0/

import Common
import GeckoView
import Shared
import UIKit
import WebKit

/// Gecko counterpart of BrowserViewController's WKNavigationDelegate / WKUIDelegate
/// (BrowserViewController+WebViewDelegates.swift). Page state (URL, title,
/// progress, back/forward) already reaches the BVC through KVO on TabWebView.
extension BrowserViewController: GeckoWebViewNavigationDelegate {
    private static let geckoSchemes: Set<String> = [
        "http", "https", "about", "data", "blob", "file", "view-source", "moz-extension", "javascript",
    ]

    func geckoWebView(_ webView: GeckoWebView, decidePolicyFor url: URL, isUserGesture: Bool,
                      opensNewWindow: Bool) async -> Bool {
        let scheme = url.scheme?.lowercased() ?? ""
        if Self.geckoSchemes.contains(scheme) {
            // A tap on a t.me link with Telegram installed: ask to open the
            // channel in Telegram (as Safari does); otherwise show the page.
            if isUserGesture || opensNewWindow, let appURL = GeckoExternalApps.telegramAppURL(for: url),
               !(profile.prefs.boolForKey(PrefsKeys.BlockOpeningExternalApps) ?? false),
               await GeckoExternalApps.askToOpenInstead(appURL, from: self) {
                return false
            }
            if !opensNewWindow, scheme == "http" || scheme == "https", let tab = tabManager[webView] {
                tab.changedUserAgent = Tab.ChangeUserAgent.contains(url: url, isPrivate: tab.isPrivate)
            }
            return true
        }

        guard let tab = tabManager[webView] else { return false }
        switch scheme {
        case "internal", "resource", "chrome", "moz-icon":
            // Firefox's own pages (the home page is drawn over Gecko): never another app.
            break
        case "mailto":
            handleMailToNavigation(url: url)
        case "tel", "sms", "facetime", "facetime-audio":
            handleSpecialSchemeNavigation(url: url, tab: tab)
        default:
            let blockExternalApps = profile.prefs.boolForKey(PrefsKeys.BlockOpeningExternalApps) ?? false
            guard !blockExternalApps else { break }
            await GeckoExternalApps.open(url, from: self) { webView.load(URLRequest(url: $0)) }
        }
        return false
    }

    func geckoWebView(_ webView: GeckoWebView, didStartLoading url: URL?) {
        guard tabManager.selectedTab?.webView === webView else { return }
        tabManager[webView]?.contentBlocker?.clearPageStats()
        updateFindInPageVisibility(isVisible: false)
        updateZoomPageBarVisibility(visible: false)
        if let url, !url.isReaderModeURL {
            hideReaderModeBar(animated: false)
        }
    }

    func geckoWebView(_ webView: GeckoWebView, didCommit url: URL) {
        guard let tab = tabManager[webView] else { return }
        let previous = tab.url
        let wasBlank = previous == nil || previous?.absoluteString == "about:blank"
        let wasHome = previous.flatMap { InternalURL($0)?.isAboutHomeURL } ?? false
        let isHome = InternalURL(url)?.isAboutHomeURL ?? false
        tab.url = url
        tab.consecutiveCrashes = 0
        guard tab === tabManager.selectedTab else { return }
        let isBlank = url.absoluteString == "about:blank"
        if wasHome != isHome || (wasBlank && !isHome && !isBlank) {
            // From the home page to a page (or back): swap the native home
            // panel for the web view as soon as the page commits, as Firefox
            // does with WebKit in webView(_:didCommit:). Without this, the
            // home panel covered a loaded page until something else refreshed
            // the screen (opening the menu).
            updateUIForReaderHomeStateForTab(tab, focusUrlBar: true)
            updateInContentHomePanel(url, focusUrlBar: true)
        } else if wasBlank, !isBlank {
            // A new tab opened by a page starts on about:blank, and Firefox only
            // replaces that address in the toolbar once the page has finished
            // loading: show the page's address as soon as it commits.
            updateUIForReaderHomeStateForTab(tab)
        }
    }

    func geckoWebView(_ webView: GeckoWebView, didFinishLoading success: Bool) {
        guard let tab = tabManager[webView], tab === tabManager.selectedTab else { return }
        if let url = webView.url, !url.isReaderModeURL {
            updateUIForReaderHomeStateForTab(tab)
        }
    }

    func geckoWebView(_ webView: GeckoWebView, didFailWith error: NSError) {
        // Gecko shows its own error page inside the content (about:neterror / about:certerror).
    }

    func geckoWebView(_ webView: GeckoWebView, createWebViewFor url: URL, background: Bool) -> GeckoWebView? {
        guard let parentTab = tabManager[webView],
              parentTab.popupThrottler.canShowAlert(type: .popupWindow) else { return nil }
        parentTab.popupThrottler.willShowAlert(type: .popupWindow)

        let newTab = tabManager.addPopupForParentTab(
            profile: profile,
            parentTab: parentTab,
            configuration: WKWebViewConfiguration()
        )
        newTab.url = URL(string: "about:blank")
        if !background {
            tabManager.selectTab(newTab)
        }
        return newTab.webView
    }

    func geckoWebViewDidClose(_ webView: GeckoWebView) {
        guard let tab = tabManager[webView] else { return }
        tabsPanelTelemetry.tabClosed(mode: tab.isPrivate ? .private : .normal)
        tabManager.removeTab(tab.tabUUID)
    }

    func geckoWebViewContentProcessDidTerminate(_ webView: GeckoWebView) {
        guard let tab = tabManager.selectedTab, tab.webView === webView else { return }
        tab.consecutiveCrashes += 1
        if tab.consecutiveCrashes < 3 {
            tabsTelemetry.trackConsecutiveCrashTelemetry(attemptNumber: tab.consecutiveCrashes)
            webView.reload()
        } else {
            tab.consecutiveCrashes = 0
        }
    }

    func geckoWebView(_ webView: GeckoWebView, contextMenuFor element: ContextElement, at point: CGPoint) {
        guard let link = element.linkUri.flatMap(URL.init(string:)), let tab = tabManager[webView] else { return }
        let alert = UIAlertController(title: link.absoluteString, message: nil, preferredStyle: .actionSheet)
        alert.addAction(UIAlertAction(title: .ContextMenuOpenInNewTab, style: .default) { [weak self] _ in
            guard let self else { return }
            _ = self.tabManager.addTab(URLRequest(url: link), afterTab: tab, isPrivate: false)
        })
        alert.addAction(UIAlertAction(title: .ContextMenuOpenInNewPrivateTab, style: .default) { [weak self] _ in
            guard let self else { return }
            _ = self.tabManager.addTab(URLRequest(url: link), afterTab: tab, isPrivate: true)
        })
        alert.addAction(UIAlertAction(title: .ContextMenuCopyLink, style: .default) { _ in
            UIPasteboard.general.url = link
        })
        alert.addAction(UIAlertAction(title: .CancelString, style: .cancel))
        alert.popoverPresentationController?.sourceView = webView
        alert.popoverPresentationController?.sourceRect = CGRect(origin: point, size: .zero)
        present(alert, animated: true)
    }

    func geckoWebView(_ webView: GeckoWebView, didReceiveDownload response: WebResponse) {
        guard tabManager[webView] != nil else { return }
        let download = GeckoDownload(originWindow: windowUUID, response: response)
        if response.skipConfirmation {
            downloadQueue.enqueue(download)
            return
        }

        let host = URL(string: response.uri)?.host ?? ""
        var detail = host
        if let size = download.totalBytesExpected {
            detail = "\(ByteCountFormatter.string(fromByteCount: size, countStyle: .file)) — \(host)"
        }
        let filenameItem = SingleActionViewModel(title: download.filename,
                                                 text: detail,
                                                 iconString: "file",
                                                 iconAlignment: .right,
                                                 bold: true,
                                                 customRender: { label, _ in
            label.numberOfLines = 2
            label.font = FXFontStyles.Bold.body.scaledFont()
            label.lineBreakMode = .byCharWrapping
        }, customHeight: { _ in
            return 80
        })
        let downloadItem = SingleActionViewModel(title: .OpenInDownloadHelperAlertDownloadNow,
                                                 iconString: StandardImageIdentifiers.Large.download) { [weak self] _ in
            self?.downloadQueue.enqueue(download)
        }
        let viewModel = PhotonActionSheetViewModel(actions: [[filenameItem.items], [downloadItem.items]],
                                                   closeButtonTitle: .CancelString,
                                                   title: download.filename,
                                                   modalStyle: .overCurrentContext)
        presentSheetWith(viewModel: viewModel, from: addressToolbarContainer)
    }
}

