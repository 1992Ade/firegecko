# Porting Firefox iOS to Gecko

Working notes on porting Firefox iOS to Gecko (done on the former `firefox-port` branch, merged into `main`). `app/` is Firefox iOS v159.1
(see `app/UPSTREAM.md`); the engine (Gecko, its patches, the GeckoView Swift
layer, the content/GPU helper extension, JIT) comes from Reynard (`engine/`,
`patches/`, `browser/GeckoView`, `browser/Helper`).

## Done

- **Startup.** Gecko starts first and runs `UIApplicationMain` itself
  (`nsAppShell`). Patch: `UIApplicationMain` uses the class named in
  `MOZ_APP_DELEGATE_CLASS`, so Firefox's `AppDelegate` stays the app delegate.
  `GeckoStartup.run` (JIT, Documents sandbox extension, `GeckoRuntime.main`)
  replaces `UIApplicationMain` in `Client/Application/main.swift`. The
  delegate forwards termination and memory warnings with
  `GeckoRuntime.applicationWillTerminate()` /
  `applicationDidReceiveMemoryWarning()`.
- **JIT.** `GeckoJIT`: TrollStore-only ptrace path (`ts_ptrace_jit`, bundled by
  `tools/firegecko/package-tipa.sh`). No pairing-file / idevice path.
- **WebEngine.** `app/GeckoEngine`: `GeckoEngine`, `GeckoEngineSession`,
  `GeckoEngineView` implement BrowserKit's `Engine` / `EngineSession` /
  `EngineView`, the same split as Android Components' concept-engine /
  browser-engine-gecko.
- **Session context / display mode** in `GeckoSessionSettings` (web apps get
  their own cookies/storage and `display-mode: standalone`);
  `GeckoStorageController.clearData(sessionContextId:)`.
- **Xcode.** `tools/firegecko/integrate_gecko_xcode.py` (plain text edits, re-run
  after an upstream update) adds the Gecko sources, `GeckoView.framework`, link
  flags and the helper/copy phases to the `Client` target.
- **CI.** Gecko is cached by a hash of the engine inputs; the app job builds
  `GeckoView.framework` + helper, Firefox (scheme `Firefox`) and
  `FireGecko-<version>-TrollStore.tipa`.

## Tabs on Gecko (first pass, builds)

`TabWebView` now subclasses `app/GeckoEngine/GeckoWebView.swift`, a Gecko-backed
view with the WKWebView members the Client uses. Page state reaches the BVC by
KVO as before; navigation decisions, popups, `window.close`, crashes and the
link context menu go through `BrowserViewController+Gecko.swift`
(`GeckoWebViewNavigationDelegate`). Private tabs use Gecko private mode.

Off under Gecko until they are rebuilt on Gecko APIs or a built-in
WebExtension (they depend on WebKit script injection): summarizer,
translations, form autofill / password manager scripts, reader mode scripts,
night mode, Relay email fill, WebCompat page reader, Firefox's WebKit error
pages (Gecko shows its own), typed-URL visit types in history. The old
WKNavigationDelegate / WKUIDelegate code in BVC is still there but no longer
called.

## Next: finish moving the Client from WKWebView to Gecko

Firefox's Client still talks to `WKWebView` directly (`Tab.webView` is a
`TabWebView: WKWebView`, ~330 references in ~70 files). Plan: turn
`TabWebView` into a Gecko-backed view that keeps the members the Client uses,
so most call sites do not change:

| WKWebView member (uses) | Gecko |
|---|---|
| `url`, `title`, `isLoading`, `estimatedProgress`, `canGoBack/Forward`, `hasOnlySecureContent` (~60) | state kept from Navigation/Progress/Content delegates, KVO-compatible |
| `load`, `reload`, `stopLoading`, `goBack/Forward`, `go(to:)`, `backForwardList` (~40) | `GeckoSession` navigation + `GeckoSessionState` history |
| `scrollView` (16) | proxy scroll view fed by `ScrollDelegate`; toolbar via `setDynamicToolbarMaxHeight` |
| `navigationDelegate` / `uiDelegate` (BVC+WebViewDelegates, 71) | a `TabWebViewDelegate` protocol with the decisions BVC needs (policy, new window, errors, context menu, prompts), fed by GeckoView delegates |
| `evaluateJavaScript` / `callAsyncJavaScript` (~30) | built-in WebExtension with content scripts + native messaging; until then features behind it are disabled |
| `configuration`, user scripts, `WKContentRuleList` | Gecko prefs, Enhanced Tracking Protection, add-ons |
| `interactionState` (session restore) | `GeckoSessionState.serializedString()` |
| `findInteraction` | `GeckoSession.findInPage` + Firefox's find bar |
| `viewPrintFormatter`, `createPDF` | `GeckoSession.printToPDF` |

Order: `TabWebView` + `Tab` → `TabManagerImplementation` → `BrowserViewController`
(+WebViewDelegates) → `BrowserCoordinator` → the rest, feature by feature.

## Prompts, permissions, downloads, web apps

- Page prompts and pickers (alert, confirm, prompt, `<select>`, file upload,
  color, date and time, HTTP auth, Web Share) come from Reynard's UI, copied to
  `app/GeckoEngine/Prompts/` and driven by `GeckoWebViewPromptHandler`.
- Site permissions: camera and microphone (with the iOS permission request),
  location, notifications, persistent storage, DRM. Media decisions are kept for
  the app session; the others are stored by Gecko's permission manager.
- Downloads: `GeckoDownload` (in `Download.swift`) streams the response Gecko
  hands over (`onExternalResponse`) into Firefox's download queue, toast and
  Downloads panel.
- Web apps (`app/GeckoEngine/WebApps/`): share sheet entry → metadata
  (`apple-touch-icon`, manifest, favicon, letter, fetched through Gecko) → a
  Home Screen web clip to `firegecko-webapp://open?id=`, installed through a
  configuration profile (`MCProfileConnection`, `profiled-access` entitlement)
  → the site full screen in a window above the browser, in its own session
  context, with the `standalone` display mode.

## Later (same branch, before merging to main)

- Web apps: a list in Settings to rename, clear data and remove.
- GeckoView: login storage / autocomplete delegate, autofill delegate.
- Branding: FireGecko, `com.1992ade.firegecko`, no Mozilla services; README
  TrollStore-only.
- PGO for Gecko in CI.

## Notes for the iOS 12 version (jailbreak + AppSync)

- First-run tour: no default-browser card (iOS 12 has no default browser
  setting). Any install or setup text there mentions AppSync, not TrollStore;
  the TrollStore version never mentions AppSync.
