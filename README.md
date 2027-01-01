<p align="center"><img src="docs/firegecko-icon.png" width="160" alt="FireGecko icon"></p>

# FireGecko

FireGecko is a **Gecko-based** web browser for iOS, distributed for TrollStore:

- the interface of [Firefox for iOS](https://github.com/mozilla-mobile/firefox-ios), with its tabs, bookmarks, history, passwords and Firefox account sync;
- running on **Gecko**, the engine of Firefox, brought to iOS by [Reynard](https://github.com/minh-ton/reynard-browser) instead of WebKit;
- with **web apps**: any site on the Home Screen, opened full screen and kept separate from the browser.

Version 1.7.4 · iOS 15 and later · [what's new](docs/releases/1.7.4.md).

> **iPhone or iPad on iOS 12 or later, but older than iOS 15?** FireGecko's
> version for older iOS is in [**Versions for iOS 12 (Jailbreak + AppSync)**](https://github.com/1992Ade/Versions_for_iOS12_Jailbreak_and_AppSync),
> with the installation tutorial and the iOS versions it recommends. This
> repository covers the TrollStore version (iOS 15+) only.

## A huge thanks to Reynard

FireGecko would not exist without [**Reynard Browser**](https://github.com/minh-ton/reynard-browser) by **Minh Ton**. Reynard's work is the foundation of this browser: running Gecko on iOS without BrowserEngineKit (the engine patches, content and GPU processes as app extensions, Metal rendering, memory handling), the GeckoView Swift layer, the build system and the TrollStore JIT support all come from Reynard. FireGecko builds the Firefox interface and web apps on top of it. Huge thanks, Minh, for making this possible. ❤️

What we changed on the engine side along the way was shared with Reynard in an issue on [its tracker](https://github.com/minh-ton/reynard-browser/issues), in case it is useful upstream.

FireGecko is an independent project. It is not affiliated with or endorsed by Mozilla or by Reynard; please report FireGecko issues here, not to them.

## Installation

Builds are produced by GitHub Actions. Download `FireGecko-<version>-TrollStore.tipa`
from the [latest release](https://github.com/1992Ade/firegecko/releases/latest)
and open it with TrollStore.

| Method | Jailbreak | iOS version |
|---|---|---|
| [TrollStore](https://github.com/opa334/TrollStore) (native) | No | iOS 15.0 – 16.6.1, 16.7 RC, 17.0 |
| [TrollStore Lite](https://havoc.app/package/trollstorelite) | Yes (e.g. [Dopamine](https://ellekit.space/dopamine/), palera1n) | Jailbroken iOS 16.7 – 16.7.x, 17.0.1+ |

On iOS 15.0 – 17.0, install TrollStore natively (for example with [TrollInstallerX](https://github.com/alfiecg24/TrollInstallerX)); no jailbreak is needed.

### Why there is no sideloaded build (yet)

FireGecko is only built for TrollStore for now. A sideloaded IPA (AltStore,
SideStore, a developer certificate) only gets the permissions Apple grants
publicly, which makes it clearly worse:

- **JIT** (fast JavaScript) is not automatic: it needs StikDebug, with Wi-Fi
  and a local VPN active at every launch since iOS 17.4. Without it, heavy
  sites are much slower.
- The app must be **re-signed every 7 days** with a free Apple account.
- **Web apps** cannot be added silently: each one would need a configuration
  profile installed by hand in Settings.
- iOS keeps **less memory** for the app, so heavy pages are closed sooner.

The devices that cannot use TrollStore (iOS 17.0.1 and later without a
jailbreak) can update to a recent iOS where Safari works well, so a sideloaded
build is not a priority. It may come later.

### TrollStore registration: keep “System”

TrollStore registers apps as **System** by default; its app page can switch
an app to **User**. Keep (or set back) FireGecko on System: registered as User,
web app icons made as web clips (see below) open in Safari instead of FireGecko.

FireGecko **cannot be the default browser**. iOS only accepts a browser whose
permission an Apple provisioning profile confirms, and a TrollStore app has no
such profile: Settings doesn't list it, and when FireGecko asked iOS directly,
iOS refused ("Invalid parameter not satisfying: appRecord.webBrowser").

> [!NOTE]
> On a jailbroken device, disable tweak injection for the browser and its extensions using tools such as [Choicy](https://github.com/opa334/Choicy).

## Web apps

In a page, open **Share → Add to Home Screen**. FireGecko picks the name and
icon the way Safari does: the site's `apple-touch-icon`, then the icons of its
web app manifest, then its favicon, then a letter.

The icon is a **tiny app** that only opens
FireGecko on that site. FireGecko installs it with TrollStore, in one step and
without a respring. To remove it, delete it from the Home Screen like any
other app, or in TrollStore's **Apps** list.

If TrollStore can't install it, FireGecko adds a Home Screen **web clip**
instead, through a configuration profile listed in Settings → General → VPN &
Device Management as “FireGecko – <name>”. iOS hands web clips to Safari first,
so Safari shows for a moment before FireGecko opens. The method is described in
[docs/WEB-CLIPS.md](docs/WEB-CLIPS.md), for other browsers that would like it.

Icons made before this change (1.7.4, January 2027) are web clips. To replace one,
open the site and add it again: the web app keeps its page and its sign-ins.

Tapping the icon opens FireGecko straight into the site, full screen with no
address bar, in the `standalone` display mode, back on the page you left. Each
web app runs in its own Gecko session context: its cookies, storage, sign-ins
and history are separate from the browser's and from other web apps'. There is
still only one browser installed.

## How FireGecko presents itself to websites

FireGecko says what it is: **Gecko on an iPhone**, with your iOS version
(`Mozilla/5.0 (iPhone; CPU iPhone OS 15_8_8 like Mac OS X; Mobile; rv:162.0)
Gecko/162.0 Firefox/162.0`). Websites accept Firefox, so they serve their
normal mobile pages. Two exceptions, kept from Reynard: Google search gets
Chrome for Android's user agent (its full page), and Google's sign-in gets
Firefox for Android's (it refuses unknown browsers). **Request Desktop Site** in
the menu switches a tab to Firefox for macOS.

WebGL 2 works on older iPhones too (A9 and later): when the Metal backend
can't create a WebGL 2 context, Gecko uses iOS's OpenGL ES 3.

## Known issues

- **Default browser:** not possible with TrollStore (see above).
- **Sites protected by DataDome** (TheFork, Leboncoin, BlaBlaCar…) may block
  every browser on a network address they have flagged, Safari included. On
  mobile data they work. If a site keeps blocking you on Wi-Fi, stop visiting
  it from that address for a few hours.

## Reporting a problem

**Settings → Privacy → Diagnostic Journal** keeps the last few hundred
navigations, new windows, links to other apps, load errors and the identity
each site got, with the app's TrollStore registration on its first line. Copy
or share it into your [issue](https://github.com/1992Ade/firegecko/issues).
It stays on the device until you send it.

## Privacy

FireGecko sends no usage data or crash reports. See
[docs/PRIVACY.md](docs/PRIVACY.md). Only the optional Firefox (Mozilla)
account depends on Firefox; Mozilla's privacy notice applies to it.

## Building

> [!WARNING]
> Build instructions are included below for reference. Please be aware that I **do not** provide support for issues or errors encountered during the build process.

To build the project, you'll need Xcode, [Python 3](https://www.python.org/downloads/), and [Rust & Cargo](https://doc.rust-lang.org/cargo/getting-started/installation.html).

Clone the repository.

```bash
git clone --recursive https://github.com/1992Ade/firegecko
cd firegecko
```

Download Gecko and apply patches.

```bash
./tools/development/update-gecko.sh
./tools/development/apply-patches.sh
```

Build dependencies and the Gecko engine.

```bash
./tools/development/build-deps.sh
./tools/development/build-gecko.sh
```

The browser itself is the Firefox for iOS project in `app/` (scheme `Firefox`),
built with the GeckoView framework from `Reynard.xcodeproj`. The CI workflow
`.github/workflows/build-firegecko-app.yml` shows every step, and
[docs/PORTING.md](docs/PORTING.md) explains how Firefox's interface was moved
from WebKit to Gecko.

## Acknowledgements
- [Reynard Browser](https://github.com/minh-ton/reynard-browser) by Minh Ton: the Gecko-on-iOS engine work, GeckoView Swift layer, build system and JIT support FireGecko is built on.
- [Firefox for iOS](https://github.com/mozilla-mobile/firefox-ios) by Mozilla: the browser interface (MPL 2.0). Firefox and the Firefox logo are trademarks of the Mozilla Foundation; FireGecko does not use them.

Credits from Reynard:
- [LiveContainer](https://github.com/LiveContainer/LiveContainer): app extension handling and NSExtension usage.
- [StikDebug](https://github.com/StephenDev0/StikDebug) and [idevice](https://github.com/jkcoxson/idevice): pairing-based JIT enablement support.
- [TrollStore](https://github.com/opa334/TrollStore): spawning a binary as root and JIT enablement.
- [Amethyst-iOS](https://github.com/AngelAuraMC/Amethyst-iOS), [dolphin-ios](https://github.com/OatmealDome/dolphin-ios), [DukeX](https://github.com/MaftyManicEMU/DukeX), and [MeloNX](https://git.ryujinx.app/projects/MeloNX): Various utility functions, numerous private API usage, and JIT memory handling.
- [WebKit](https://github.com/webkit/webkit): Private API references for deeper iOS integration, such as sandboxing, hardware keyboard support, and lifecycle events.
- [Pre-existing work](https://bugzilla.mozilla.org/show_bug.cgi?id=1882872) on bringing Gecko to iOS using BrowserEngineKit: most of the difficult engine integration. 

## License

This project is licensed under the [GNU General Public License v3.0](LICENSE), except for the `patches` directory containing the modifications to the Firefox Gecko engine and therefore is licensed under the [Mozilla Public License 2.0](LICENSE.firefox).
