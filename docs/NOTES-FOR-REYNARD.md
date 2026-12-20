# Notes for Reynard

FireGecko is built on Reynard's Gecko port for iOS. While putting the Firefox iOS
interface on top of it, we changed a few things in the engine side and the
GeckoView Swift layer. This page lists them, with where to look in this
repository, in case some of them are useful upstream. Thank you, Minh Ton, for
the work this all stands on.

Each item says whether it has been checked on a device yet (reference device:
iPhone SE 1st generation, A9, iOS 15.8, TrollStore).

## What comes from the interface, not the engine

FireGecko runs Reynard's engine under the interface of Firefox for iOS, which
Mozilla has maintained for years. A good part of what testers describe as
faster or smoother in FireGecko is not an engine change and is not listed
below: it comes from that interface.

- **Tabs only get a GeckoView when they are shown.** At launch Firefox restores
  the tab list from its store in the background and creates a web view for the
  selected tab only; every other tab is restored from its saved session when it
  is selected (`selectTabWithSession` in `TabManagerImplementation.swift`). Fifty
  open tabs cost one session at launch. FireGecko adds that a closed tab closes
  its Gecko window (they kept running).
- **History, bookmarks, passwords and sync live in Mozilla's application-services**
  (Rust over SQLite, off the main thread), so the home page, the address bar
  suggestions and the library don't wait on the database.
- **Tab screenshots are stored on disk** and shown by the tab tray, which never
  asks Gecko for a picture of a tab that isn't loaded.
- **The home page, toolbar, menus and settings are Firefox's native UIKit code**,
  already tuned for scrolling and rotation on older iPhones.

Reynard's recent interface work (home page caching and deferred sections, tab
overview layout, toolbar animations, preloading the home page) addresses the
same areas in Reynard's own interface. None of it applies to FireGecko, which
doesn't use that interface, and the reverse is true too: comparing how smooth
the two browsers feel compares their interfaces as much as Gecko. What FireGecko
changed on the engine side, and in the GeckoView Swift layer, follows.

## Page loads

### Show progress as soon as a load starts
*Checked: yes (iPhone SE, iOS 15).*

Gecko keeps painting the previous page until it can paint the new one, and the
progress UI only moved once `onPageStart` / `onProgressChange` arrived. On a slow
connection or a cold content process, nothing visible happens for a while after
tapping a link, which feels like the tap was missed.

FireGecko marks the view as loading (progress at 5 %) at the moment the load is
requested: in `load`, `reload`, `goBack`, `goForward`, and in `onLoadRequest` once
a top-level navigation is allowed. Gecko's own progress events then take over.

Where: `beginLoading()` in `app/GeckoEngine/GeckoWebView.swift`.

### Apply the user agent before the request, not after the page starts
*Checked: yes (iPhone SE, iOS 15): sites now consistently get their mobile or
desktop page, and the tester reports that the lag when opening pages is gone.*

Reynard picks the website mode (user agent, viewport) per site. When the host
changes and the settings differ, `TabSessionHandler.onPageStart` calls
`load(url)` again with the new settings. The first request has already left with
the old user agent, so the page is requested twice and the first response is
thrown away.

FireGecko computes the setting in `onLoadRequest`, calls
`GeckoSession.updateSettings` and only then returns `.allow`. Document channels
are opened in the parent after the decision, from the canonical browsing context,
so the first request already carries the right user agent. It is also applied in
`load` / `reload` for loads started by the app.

Gecko doesn't ask `onLoadRequest` about every navigation (in our journal: some
links, redirects, history). FireGecko also applies the setting in `onPageStart`,
so what the page reads (`navigator.userAgent`) and loads from then on matches
the site even when the first request could not.

Where: `applyWebsiteMode(for:)` in `app/GeckoEngine/GeckoWebView.swift`, policy in
`app/GeckoEngine/GeckoWebsiteMode.swift`.

### Google sign-in refuses the Chrome user agent
*Checked: the refusal yes; the fix not yet (next FireGecko build).*

Reynard's `UserAgentPolicy` gives every `*.google.*` host the Chrome-for-Android
user agent. On `accounts.google.com` that makes Google's sign-in (including
"Sign in with Google" pop-ups) answer "This browser or app may not be secure":
the page checks that the browser really is Chrome. With Firefox for Android's
user agent the sign-in works. FireGecko keeps the Chrome user agent for the
other Google pages and excludes `accounts.google.com`.

Where: `app/GeckoEngine/GeckoWebsiteMode.swift`.

### Open pop-up windows right away
*Checked: yes (sign-in pop-ups no longer stay blank).*

When a page calls `window.open`, the opener waits for the new window. If the
new session is only opened when its view is added to a window (for example a
background tab), the pop-up stays blank. FireGecko opens the new `GeckoSession`
as soon as `onNewSession` returns it.

Where: `newWindow(uri:windowId:target:)` in `app/GeckoEngine/GeckoWebView.swift`.

### An iPhone user agent instead of Firefox for Android's
*Checked: not yet (next FireGecko build).*

With Firefox for Android's user agent, a page sees an Android phone whose GPU
is Apple's, with an iPhone screen and Apple fonts. Bot protections (DataDome)
compare these signals and blocked the browser on some sites. FireGecko now
presents itself as Gecko on an iPhone (`iPhone; CPU iPhone OS 15_8_8 like Mac
OS X; Mobile; rv:162.0) Gecko/162.0 Firefox/162.0`, `navigator.platform`
"iPhone") and reports the GPU as Safari does on iOS (`webgl.override-unmasked-renderer`
"Apple GPU", `webgl.override-unmasked-vendor` "Apple Inc.",
`webgl.sanitize-unmasked-renderer` false, instead of "Apple M1, or similar").
Google keeps the Chrome-for-Android user agent, Google's sign-in and
addons.mozilla.org Firefox for Android's.

Where: `app/GeckoEngine/GeckoWebsiteMode.swift`, `GeckoRuntimePreferences.swift`.

### DataDome blocks: the address, not the browser
*Checked: yes (iPhone SE, iOS 15, TheFork, Leboncoin, BlaBlaCar).*

TheFork's DataDome puzzle passed, then the next page was blocked again. We first
tried other identities and turned tracking protection off on those sites; none
of it helped on the home Wi-Fi. The cause was the address: Safari on another
phone was blocked there too and needed 4G to get through, and both bot-test
pages (deviceandbrowserinfo, CreepJS) see FireGecko as human. On 4G, FireGecko
with the iPhone identity loads and reloads these sites without a block, so
tracking protection is back on everywhere. One remark: on an address DataDome
had already flagged, a single FireGecko visit flagged it again, where Safari
did slightly better, so Gecko on iOS may still look a little unusual to it
(perhaps Firefox's TLS fingerprint next to an iPhone user agent; not verified).
### Pop-up windows get their user agent before loading
*Checked: not confirmed on a device yet.*

`window.open` loads the new window without going through `onLoadRequest`, so a
per-site user agent applied there never reached sign-in pop-ups. FireGecko puts
it in the new session's settings before opening it, so the window opens with it.

### window.open() without an address
*Checked: not yet (next FireGecko build).*

`window.open()` (then `w.location = url`, as Telegram does) reaches
`onNewSession` with an empty URI. Refusing it returns null to the page and
nothing opens. FireGecko opens the new tab on about:blank and lets the page
navigate it. As a safety net, a new tab opened for an http(s) link whose page
hasn't started after four seconds loads the link itself.

Where: `newWindow(uri:windowId:target:)` in `app/GeckoEngine/GeckoWebView.swift`.

## Links to other apps

### Android intent links
*Checked: yes (YouTube "Open app").*

Because Reynard presents itself as Firefox for Android, sites send Android
intent links (`intent://…#Intent;scheme=…;package=…;S.browser_fallback_url=…;end`)
where iOS sites would use the app's URL scheme. Reynard issue #99 was closed
because of this. FireGecko translates the intent to `scheme://…` and opens the
app if it is installed, otherwise loads `browser_fallback_url`.

Where: `AndroidIntentURL` in `app/GeckoEngine/GeckoExternalApps.swift`.

### One confirmation, with the app's name
*Checked: the double confirmation yes; the fix not yet (next FireGecko build).*

The same link can arrive twice, through `onLoadRequest` and through Reynard's
`onPreNavigation`, and showed two confirmations. FireGecko asks once per link
(a link asked about in the last three seconds is ignored) and names the app
("Open in “YouTube”?") using `LSApplicationWorkspace
applicationsAvailableForOpeningURL:`, available without a sandbox.

Note: Firefox's own `internal://` pages reach `onPreNavigation` too and must
not be treated as links to other apps.

### Links to apps from iframes, redirects and new windows
*Checked: the redirect and new-window cases yes (Telegram); the rest not yet (next FireGecko build).*

A link to another app doesn't always arrive as a top-level `onLoadRequest`: it
can come from a hidden iframe (`onSubframeLoadRequest`), from a redirect (it
then ends as an `unknownProtocol` load error), or as a `target=_blank` new
window. FireGecko asks to open the app in all three cases, without leaving an
empty tab, and closes a pop-up whose only navigation went to another app. When
no installed app opens the link, it asks nothing (t.me's own button without
Telegram asked five times). `tg:resolve?…`, the form t.me writes, is retried as
`tg://resolve?…` if iOS refuses it.

Where: `app/GeckoEngine/GeckoExternalApps.swift`, `decidePolicy` and
`newWindow` in `app/GeckoEngine/GeckoWebView.swift`.

### `onSubframeLoadRequest` never seen for web iframes
*An observation, not a change.*

FireGecko's diagnostic journal logs every `onSubframeLoadRequest`; in the
journals sent so far from the reference device there is none for http(s) iframes, including
DataDome's challenge iframe (`geo.captcha-delivery.com`). Detecting a
bot-protection block from its iframe, as FireGecko tries to, therefore doesn't
fire. Worth checking whether GeckoView 162 still sends subframe load requests
on iOS.

## Prompts

### Anchor pickers at the touch
*Checked: the wrong position yes; the fix not yet (next FireGecko build).*

Prompt anchors come from `windowUtils.toScreenRectInCSSUnits()`. When the
GeckoView does not start at the top of the screen (under an address bar) or the
page is zoomed, that rect does not match where the element is on screen. The
user just touched the element, so FireGecko anchors menus and pickers at the
last touch on the view when it is less than three seconds old, and falls back
to the rect otherwise.

Where: `recentTouch(in:)` in `app/GeckoEngine/GeckoWebView.swift`,
`promptAnchor(for:session:)` in `app/GeckoEngine/Prompts/PromptPresenter.swift`.

## Web apps

### Home Screen web clips
*Checked: yes (iPhone SE, iOS 15, TrollStore).*

Reynard declined web apps (#490, #491, #594) as better suited to a fork. In
FireGecko, "Add to Home Screen" creates a web clip whose URL is
`firegecko-webapp://open?id=…`. It is installed with
`-[MCProfileConnection installProfileData:outError:]` and the
`com.apple.managedconfiguration.profiled-access` entitlement, which TrollStore
can grant. SpringBoard shows the icon immediately (no respring), and tapping
it opens the browser straight into the site, full screen, in its own
`sessionContextId` with the `standalone` display mode.

A first version installed a small launcher app per web app through
`trollstorehelper install`; it worked but showed the launcher before the
browser, so it was dropped.

Where: `app/GeckoEngine/WebApps/`.

### Web app metadata through Gecko
*Checked: yes.*

Fetching a site's page and icons with `URLSession` (another TLS stack, another
user agent, no cookies) from the same address made a bot protection (DataDome)
block the site. FireGecko fetches them with `GeckoWebExecutor.fetch`, with the
same user agent as the page.

### Inactive is not background
*Checked: yes.*

Face ID and the password AutoFill sheet make the app inactive and active again
without going to the background. Code that reacts to "became active" as if the
user came back to the app (FireGecko hides a web app when its own icon is
tapped) must check that the scene really entered the background first.

## Embedding

### Let the embedder choose the app delegate
*Checked: yes (FireGecko 15+ runs with Firefox's AppDelegate).*

Gecko's `nsAppShell` calls `UIApplicationMain` itself with Reynard's delegate.
An app that already has its own `AppDelegate` (Firefox iOS) cannot use it.

- `nsAppShell` reads the delegate class name from the `MOZ_APP_DELEGATE_CLASS`
  environment variable, set by `GeckoRuntime.main(argc:argv:appDelegateClass:)`.
- Two exported hooks, `GeckoAppShellApplicationWillTerminate` and
  `GeckoAppShellDidReceiveMemoryWarning`, let that delegate forward the events
  Gecko was listening for. `GeckoRuntime.applicationWillTerminate()` and
  `applicationDidReceiveMemoryWarning()` call them.

Where: `patches/widget/uikit/nsAppShell.mm.patch`,
`browser/GeckoView/Runtime/GeckoRuntime.swift`.

### Isolated session contexts and display mode
*Checked: builds; isolation not tested yet.*

GeckoView Android has `sessionContextId` (separate cookies and storage per
context) and `displayMode` (the CSS `display-mode` media feature). Both already
exist in the JavaScript modules; the Swift layer did not expose them.

- `GeckoSessionSettings` gains `contextId` and `displayMode` (`GeckoDisplayMode`:
  browser, minimal-ui, standalone, fullscreen).
- `GeckoSession.open()` sends `sessionContextId` (hashed the same way as Android,
  `GeckoSessionSettings.safeSessionContextId`), `unsafeSessionContextId` and
  `displayMode`.
- `GeckoStorageController.clearData(sessionContextId:)` sends
  `GeckoView:ClearSessionContextData`.

FireGecko uses this for web apps added to the home screen, each in its own
context. It would also allow container tabs.

Where: `browser/GeckoView/Session/GeckoSessionSettings.swift`,
`GeckoSession.swift`, `Controllers/GeckoStorageController.swift`.

### The helper extension name is fixed
*Not a change, a pitfall.*

`patches/ipc/glue/NSExtensionUtils.mm` looks for `Reynard Helper.appex` by name.
We renamed it once while rebranding and got a blank page with no error. Reading
the name from the main bundle's Info.plist (with the current name as default)
would make forks less fragile.

### Clearing the browser's data without touching other session contexts
*Checked: clearing yes; keeping web apps not yet (next FireGecko build).*

Firefox's "Clear private data" only cleared WebKit's data store; FireGecko
calls `GeckoStorageController.clearData` for cookies, site storage, sign-in
sessions and caches. `Services.clearData.deleteData` clears every origin
attributes, so it also signed web apps out. `GeckoView:ClearData` and
`GeckoView:ClearBaseDomainData` now take `defaultContextOnly`: cookies go
through `Services.cookies.removeCookiesWithOriginAttributes` and storage
through `Services.qms.clearStoragesForOriginAttributesPattern` with
`{ geckoViewSessionContextId: "" }`, so sessions with a context id keep
theirs; the rest is cleared as before.

Where: `patches/mobile/shared/modules/geckoview/GeckoViewStorageController.sys.mjs.patch`,
`browser/GeckoView/Controllers/GeckoStorageController.swift`.

### Copy a site's cookies into a session context
*Checked: builds; not confirmed on a device yet.*

A web app in its own `sessionContextId` started with an empty cookie jar: signed
out, and with no bot-protection clearance, so DataDome challenged it at once.
`GeckoView:CopySiteCookiesToSessionContext` copies the default context's
cookies for one site into a session context; FireGecko calls it when a web app
is created (and once for existing ones).

Where: `patches/mobile/shared/modules/geckoview/GeckoViewStorageController.sys.mjs.patch`,
`browser/GeckoView/Controllers/GeckoStorageController.swift`.

### Close the Gecko window of a closed tab
*Checked: builds; memory not measured yet.*

Removing a `GeckoView` from the screen doesn't close its session: closed tabs
and closed web apps kept their window and kept running in the content process.
FireGecko calls `GeckoSession.close()` when the tab or web app is closed.

### Utilities that left the framework
*Not a problem in Reynard, a note for embedders.*

Since b411cff4 (jetsam control replaced by RunningBoard), GeckoView no longer
needs `Shared/Utils.m`, so it is no longer built into GeckoView.framework; the
Reynard app compiles it itself. An app that only links the framework and
attaches the JIT itself (`getEntitlementValue`, `spawnRoot`) gets a link error
and must compile those helpers too. FireGecko does, in
`app/GeckoEngine/Support/GeckoUtils.m`, the same code as Reynard's current
`Utils.m`.
### WebGL2 through EAGL when ANGLE has no config
*Checked: yes (A9: webglreport.com reports WebGL 2, renderer "Apple A9 GPU",
"OpenGL ES 3.0 Metal", WSI EAGL).*

On older Apple GPUs ANGLE's Metal backend finds no EGL config for a WebGL2
context (`FEATURE_FAILURE_EGL_NO_CONFIG`) and Gecko gave up, although iOS's own
OpenGL ES 3 (EAGL, itself on Metal) supports it. On iOS, when the ANGLE attempt
fails, `WebGLContext::CreateAndInitGL` now tries the native provider
(`GLContextProvider::CreateHeadless`) before failing.

Where: `patches/dom/canvas/WebGLContext.cpp.patch`.

### No driver blocklist and no performance caveat refusal
*Checked: yes (same device; "Major Performance Caveat: No").*

Gecko's GPU blocklist has no entries for Apple GPUs on iOS and refused WebGL2
("video card driver not supported"). FireGecko sets `webgl.ignore-blocklist`
(mobile.js) and, at runtime, `webgl.force-enabled` and
`webgl.disable-fail-if-major-performance-caveat`, so pages asking for
`failIfMajorPerformanceCaveat` still get a context on older GPUs.

Where: `patches/mobile/ios/app/mobile.js.patch`,
`app/GeckoEngine/GeckoRuntimePreferences.swift`.

## Default browser

### Not possible without an Apple profile (checked)

TrollStore keeps the `com.apple.developer.web-browser` entitlement in the
signature, but LaunchServices reports `profileValidated = 0`, drops the app's
`http`/`https` URL schemes, and `LSApplicationRecord.isWebBrowser` is false.
iOS Settings then shows no "Default Browser App" row. Calling
`-[LSApplicationWorkspace setDefaultWebBrowserToApplicationRecord:completionHandler:]`
directly raises `NSInternalInconsistencyException: Invalid parameter not
satisfying: appRecord.webBrowser` (FireGecko 1.7.2, iOS 15.8.8). A completion
block built inside a `@MainActor` function also crashes under Swift 6, because
LaunchServices calls it off the main thread. FireGecko removed the option; only
an Apple-approved profile (or a jailbreak tweak) can make a Gecko browser the
default.

## PDF

### pdf.js without its download bar on iOS
*Checked: not confirmed on a device yet.*

In GeckoView, pdf.js shows a floating bar whose only useful button downloads
the file, which iOS handles through the share sheet. FireGecko hides it, and
the empty bar left behind, on iOS.

Where: `patches/toolkit/components/pdfjs/content/PdfStreamConverter.sys.mjs.patch`,
`patches/toolkit/components/pdfjs/content/web/viewer-geckoview.css.patch`.

## Building

### Build with older SDKs (Xcode 16)
*Checked: yes (Gecko builds for iOS 12 with Xcode 16.4).*

`cubeb_audiounit_ios.mm` uses `AVAudioSessionCategoryOptionAllowBluetoothHFP` and
`AVAudioSessionAvailableInputsChangeNotification`, which only exist in the
iOS 26 SDK. With an older SDK the build fails after hours. A guard maps them to
their older equivalents:

```objc
#if __IPHONE_OS_VERSION_MAX_ALLOWED < 260000
#define AVAudioSessionCategoryOptionAllowBluetoothHFP AVAudioSessionCategoryOptionAllowBluetooth
#define AVAudioSessionAvailableInputsChangeNotification AVAudioSessionRouteChangeNotification
#endif
```

The deployment target in `tools/development/build-gecko.sh` is also read from
`GECKO_IOS_TARGET` instead of being fixed.

Where: `patches/media/libcubeb/src/cubeb_audiounit_ios.mm.patch` and
`tools/development/build-gecko.sh` on the `gecko-ios12-probe` branch.

### Cache the Gecko build in CI
*Checked: yes.*

A Gecko build takes about four hours on GitHub's macOS runners. The workflow
hashes everything the engine build depends on (`patches/`, the Firefox revision,
the build scripts) and keeps the resulting `dist` in the Actions cache under that
key. App-only changes reuse it and build in minutes. The engine build itself is
split into three jobs that hand over a checkpoint, so none hits the six-hour job
limit.

Where: `.github/workflows/build.yml`, `build-gecko.yml`.

## Processes

### Site isolation (Fission) off on iOS
*Checked: not yet (next FireGecko build).*

`fission.autostart` defaults to true in StaticPrefList.yaml and nothing turns
it off for iOS, so each site gets its own content process. GeckoView for
Android only enables it when the app asks. On iOS a process launch means an
extension process plus a JIT attach, which is the slow first load of a site
users report, and memory grows per site. FireGecko sets
`fission.autostart = false`, `dom.ipc.processCount = 3` and
`dom.ipc.keepProcessesAlive.web = 1` in mobile.js. Cross-origin iframes then
render in the page's process, which may also fix corners of cookie dialogs
shown in cross-origin iframes, to be confirmed.

Where: `patches/mobile/ios/app/mobile.js.patch`.

### Content process warm-up at launch
*Checked: not yet (next FireGecko build).*

A hidden session loads about:blank 0.8 s after launch and closes after 20 s,
so the first page does not wait for a content process.

Where: `app/GeckoEngine/GeckoWarmup.swift`.
