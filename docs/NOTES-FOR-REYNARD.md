# Notes for Reynard

FireGecko is built on Reynard's Gecko port for iOS. While putting the Firefox iOS
interface on top of it, we changed a few things in the engine side and the
GeckoView Swift layer. This page lists them, with where to look in this
repository, in case some of them are useful upstream. Thank you, Minh Ton, for
the work this all stands on.

Each item says whether it has been checked on a device yet.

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

Where: `applyWebsiteMode(for:)` in `app/GeckoEngine/GeckoWebView.swift`, policy in
`app/GeckoEngine/GeckoWebsiteMode.swift` (same user agents as Reynard's
`UserAgentPolicy`).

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

### Pop-up windows get their user agent before loading
*Checked: not yet (next FireGecko build).*

`window.open` loads the new window without going through `onLoadRequest`, so a
per-site user agent applied there never reached sign-in pop-ups. FireGecko sets
it right after opening the new session.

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
addons.mozilla.org Firefox for Android's. Each site can still be switched to
the computer or Android identity.

Where: `app/GeckoEngine/GeckoWebsiteMode.swift`, `GeckoRuntimePreferences.swift`.

### Bot protections need their script: tracking protection off for those sites
*Checked: not yet (next FireGecko build).*

On TheFork the DataDome puzzle passed, then the next page was blocked again.
DataDome checks the browser with its script on every page; with tracking
protection on in every tab, the fingerprinting and tracker lists can hold that
script back and the clearance is withdrawn. FireGecko adds the
`trackingprotection` permission (Firefox's shield switch) for the sites known to
use DataDome and for any site that showed a DataDome block.

Where: `allowTrackers(on:)` in `app/GeckoEngine/GeckoBlockedSites.swift`.

### window.open() without an address
*Checked: not yet (next FireGecko build).*

`window.open()` (then `w.location = url`, as Telegram does) reaches
`onNewSession` with an empty URI. Refusing it returns null to the page and
nothing opens. FireGecko opens the new tab on about:blank and lets the page
navigate it.

Where: `newWindow(uri:windowId:target:)` in `app/GeckoEngine/GeckoWebView.swift`.
