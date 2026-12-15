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
