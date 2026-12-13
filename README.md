# FireGecko

FireGecko is a fork of [Reynard Browser](https://github.com/minh-ton/reynard-browser) by Minh Ton, a **Gecko-based** web browser for iOS. All the engine work comes from Reynard; see the original project for details.

## Installation

Builds are produced by GitHub Actions and published on the [Releases](https://github.com/1992Ade/firegecko/releases) page.

| Method | Jailbreak | iOS version | Build |
|---|---|---|---|
| [TrollStore](https://github.com/opa334/TrollStore) (native) | No | iOS 14.0 – 16.6.1, 16.7 RC, 17.0 | `Reynard-TrollStore.tipa` |
| [TrollStore Lite](https://havoc.app/package/trollstorelite) | Yes (e.g. [Dopamine](https://ellekit.space/dopamine/), palera1n) | Jailbroken iOS 16.7 – 16.7.x, 17.0.1+ | `Reynard-TrollStore.tipa` |
| [AltStore](https://altstore.io/) / [SideStore](https://sidestore.io/) | No | iOS 17.4+ | `Reynard.ipa` |

For devices on iOS 14.0 – 17.0, install TrollStore natively (for example with [TrollInstallerX](https://github.com/alfiecg24/TrollInstallerX)); no jailbreak is needed.

> [!NOTE]
> On a jailbroken device, disable tweak injection for the browser and its extensions using tools such as [Choicy](https://github.com/opa334/Choicy).

**For AltStore or SideStore installations:** select **Keep App Extensions** during installation; the browser does not work without them. LiveContainer and distribution-certificate signing are not supported.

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
- [Reynard Browser](https://github.com/minh-ton/reynard-browser) by Minh Ton: the browser and Gecko-on-iOS work this fork is based on.
- [LiveContainer](https://github.com/LiveContainer/LiveContainer): app extension handling and NSExtension usage.
- [StikDebug](https://github.com/StephenDev0/StikDebug) and [idevice](https://github.com/jkcoxson/idevice): pairing-based JIT enablement support.
- [TrollStore](https://github.com/opa334/TrollStore): spawning a binary as root and JIT enablement.
- [Amethyst-iOS](https://github.com/AngelAuraMC/Amethyst-iOS), [dolphin-ios](https://github.com/OatmealDome/dolphin-ios), [DukeX](https://github.com/MaftyManicEMU/DukeX), and [MeloNX](https://git.ryujinx.app/projects/MeloNX): Various utility functions, numerous private API usage, and JIT memory handling.
- [WebKit](https://github.com/webkit/webkit): Private API references for deeper iOS integration, such as sandboxing, hardware keyboard support, and lifecycle events.
- [Pre-existing work](https://bugzilla.mozilla.org/show_bug.cgi?id=1882872) on bringing Gecko to iOS using BrowserEngineKit: most of the difficult engine integration. 

## License

This project is licensed under the [GNU General Public License v3.0](LICENSE), except for the `patches` directory containing the modifications to the Firefox Gecko engine and therefore is licensed under the [Mozilla Public License 2.0](LICENSE.firefox).
