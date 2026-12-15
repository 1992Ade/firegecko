<p align="center"><img src="docs/firegecko-icon.png" width="160" alt="FireGecko icon"></p>

# FireGecko

FireGecko is a **Gecko-based** web browser for iOS: the interface of [Firefox for iOS](https://github.com/mozilla-mobile/firefox-ios) running on the Gecko engine, with standalone web apps (PWAs) on the Home Screen. It is distributed for TrollStore.

## A huge thanks to Reynard

FireGecko would not exist without [**Reynard Browser**](https://github.com/minh-ton/reynard-browser) by **Minh Ton**. Reynard's work is the foundation of this browser: running Gecko on iOS without BrowserEngineKit (the engine patches, content and GPU processes as app extensions, Metal rendering, memory handling), the GeckoView Swift layer, the build system and the TrollStore JIT support all come from Reynard. FireGecko builds the Firefox interface and web apps on top of it. Huge thanks, Minh, for making this possible. ❤️

What we changed in the engine side along the way is listed in [docs/NOTES-FOR-REYNARD.md](docs/NOTES-FOR-REYNARD.md), in case it is useful upstream.

FireGecko is an independent project. It is not affiliated with or endorsed by Mozilla or by Reynard; please report FireGecko issues here, not to them.

## Installation

Builds are produced by GitHub Actions and published on the [Releases](https://github.com/1992Ade/firegecko/releases) page as `FireGecko-TrollStore.tipa`.

| Method | Jailbreak | iOS version |
|---|---|---|
| [TrollStore](https://github.com/opa334/TrollStore) (native) | No | iOS 15.0 – 16.6.1, 16.7 RC, 17.0 |
| [TrollStore Lite](https://havoc.app/package/trollstorelite) | Yes (e.g. [Dopamine](https://ellekit.space/dopamine/), palera1n) | Jailbroken iOS 16.7 – 16.7.x, 17.0.1+ |

On iOS 15.0 – 17.0, install TrollStore natively (for example with [TrollInstallerX](https://github.com/alfiecg24/TrollInstallerX)); no jailbreak is needed.

> [!NOTE]
> On a jailbroken device, disable tweak injection for the browser and its extensions using tools such as [Choicy](https://github.com/opa334/Choicy).

## Web apps

In a page, open **Share → Add to Home Screen**. FireGecko takes the name and
icon the way Safari does (the site's web app manifest, then its
`apple-touch-icon`, then its favicon, then a letter), and TrollStore installs a
small launcher app with that icon on the Home Screen. No respring is needed.

A web app opens full screen, in the `standalone` display mode, and comes back
to the page you left. It runs in its own Gecko session context: its cookies,
storage, sign-ins and history are separate from the browser's and from other
web apps'.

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

To run Reynard, open `Reynard.xcodeproj` in Xcode and build/run it from there.

## Acknowledgements
- [Reynard Browser](https://github.com/minh-ton/reynard-browser) by Minh Ton: the Gecko-on-iOS engine work, GeckoView Swift layer, build system and JIT support FireGecko is built on.
- [Firefox for iOS](https://github.com/mozilla-mobile/firefox-ios) by Mozilla: the browser interface (MPL 2.0).

Credits from Reynard:
- [LiveContainer](https://github.com/LiveContainer/LiveContainer): app extension handling and NSExtension usage.
- [StikDebug](https://github.com/StephenDev0/StikDebug) and [idevice](https://github.com/jkcoxson/idevice): pairing-based JIT enablement support.
- [TrollStore](https://github.com/opa334/TrollStore): spawning a binary as root and JIT enablement.
- [Amethyst-iOS](https://github.com/AngelAuraMC/Amethyst-iOS), [dolphin-ios](https://github.com/OatmealDome/dolphin-ios), [DukeX](https://github.com/MaftyManicEMU/DukeX), and [MeloNX](https://git.ryujinx.app/projects/MeloNX): Various utility functions, numerous private API usage, and JIT memory handling.
- [WebKit](https://github.com/webkit/webkit): Private API references for deeper iOS integration, such as sandboxing, hardware keyboard support, and lifecycle events.
- [Pre-existing work](https://bugzilla.mozilla.org/show_bug.cgi?id=1882872) on bringing Gecko to iOS using BrowserEngineKit: most of the difficult engine integration. 

## License

This project is licensed under the [GNU General Public License v3.0](LICENSE), except for the `patches` directory containing the modifications to the Firefox Gecko engine and therefore is licensed under the [Mozilla Public License 2.0](LICENSE.firefox).
