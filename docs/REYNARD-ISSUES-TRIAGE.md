# Reynard issues: what FireGecko can pick up

A pass over the [Reynard issue tracker](https://github.com/minh-ton/reynard-browser/issues)
(560 issues on 2026-12-15: 5 open, 111 closed as "not planned"), looking for
fixes and features that were declined upstream but make sense for FireGecko.
Most "not planned" issues were declined because they would add maintenance to a
hobby project, need the Firefox-style UI that FireGecko now has, or are out of
scope (web apps). Issues closed as "can't reproduce" or caused by jailbreak
tweaks are left out.

## Already covered by FireGecko's design

| Issue | Request | In FireGecko |
|---|---|---|
| #594, #491, #490 | Add to Home Screen, standalone web app windows, web clips | Core feature: one mini-app per web app, isolated Gecko context, standalone display mode |
| #223 | Private tabs with isolated web data | Possible with `sessionContextId` (one context per tab) |
| #552 | Tabs lost when the app is closed | Firefox's tab store restores tabs and sign-ins (confirmed on device) |
| #510, #511 | Bookmark button, better bookmark editing | Firefox's bookmarks UI |
| #244, #414 | Password manager | Firefox's logins UI; needs wiring to Gecko's login delegates |
| #483 | Search tabs in the tab overview | Firefox's tab tray |
| #70 | Pull to refresh | Firefox has it; needs checking with Gecko's scroll proxy |

## Worth doing

### Small, mostly prefs or glue

- **#54 Content blocking on by default.** Ads cost memory and cause content
  process OOMs. Firefox iOS already has the Enhanced Tracking Protection
  settings; map them to Gecko's `privacy.trackingprotection.*` prefs (and
  `privacy.trackingprotection.content.protection`) and turn standard protection
  on by default.
- **#559 View PDFs.** Gecko ships pdf.js; open PDFs in it instead of only
  offering a download.
- **#99 Open apps from links (Telegram, Discord invites).** Because we present
  an Android user agent, some sites send `intent://` links. Translate them:
  open the app's scheme or universal link if installed, else the
  `browser_fallback_url`.
- **#327 Let the screen lock after a video ends.** The developer found the media
  event for this but the issue stayed closed; check whether upstream did it.
- **#557 Option to stop video when the app goes to the background.**
- **#269 Twitch / heavy JIT pages crash with OOM.** A reporter found that
  raising `javascript.options.ion.frequent_bailout_threshold` stopped the
  crashes. Worth measuring.
- **#534 "WebGL 2 unable to start" on older GPUs.** Since Firefox 154, Gecko
  reports WebGL 2 as unsupported if the GPU lacks the full feature set. Check
  whether a pref can relax it on Apple GPUs.

### Engine or UI work

- **#374 Grey bar left at the bottom after the keyboard closes.** Declined
  because the private API to hide the keyboard accessory bar needs iOS 15.
  FireGecko requires iOS 15, so it can use it.
- **#335 Slow, unresponsive first seconds after launch.** Several users report
  ~5 s of unresponsive UI. Declined upstream for lack of jailbroken test
  devices. Same symptom reported on FireGecko; measure where launch time goes
  (Gecko init, JIT attach per process, Firefox's own startup) and defer what can
  wait.
- **#164 Retry JIT without restarting.** Restarting content processes with JIT
  attached. Less relevant for TrollStore (JIT comes from ptrace, not a VPN).
- **#320 Full-page screenshot.** Firefox iOS has screenshots; Gecko can render a
  whole page with `drawSnapshot`.
- **#565 Home page in back/forward history.** Same limitation in Firefox's UI on
  Gecko (the home page is an overlay above `about:blank`).
- **#104 Consistent site identity, not just the user agent.** We already
  override platform, appVersion and oscpu with the user agent; other signals
  (`maxTouchPoints`, screen size in desktop mode) could follow.
- **#566 Client certificates (.p12 / .pfx).** Open upstream, no answer. Gecko
  has the certificate database; needs an import UI.
- **#580, #548** Address bar requests: handled by Firefox's address bar instead.

### iPad and accessories (low priority, test devices are iPhones)

#148, #210 trackpad and mouse scrolling; #209, #256 physical keyboard; #100
Apple Pencil.

## Not for FireGecko

- #521 AirPlay video: needs HLS from the site; Screen Mirroring works.
- #301 Native iOS video player: declined upstream for complexity, still true.
- #145 reCAPTCHA: long-standing Gecko-wide problem.
- #231 Cookie Clicker crash: Gecko bug.
- Text input issues (#425, #361, #333, #296, #249, #439, #524): Reynard rewrote
  its text input (#309, fixed); FireGecko gets it by staying in sync with
  Reynard's engine patches.

## Keep in sync with Reynard

FireGecko's engine is Reynard's patches plus a few of our own. Upstream keeps
fixing engine bugs (for example blank emoji with Gecko 162, #600; backing scale
on screen changes, #599; Firefox 162.0.1). Merge `upstream/main` regularly. Each
merge that touches `patches/` or `engine/release.txt` rebuilds Gecko (about four
hours in CI).

### Where we are (2026-12-20)

Merged: Reynard up to `65791136` (2026-12-20). Before that merge, the last one
was `568eb961` (2026-12-16); the 19 commits in between: Most are Reynard's own interface (home page, tab overview, tab bar,
toolbar animations), which FireGecko doesn't use. The ones that matter here:

| Commit | What | For FireGecko |
|---|---|---|
| `3ace0359` | Dynamic toolbar driven from APZ (engine + `GeckoSession`) | Engine patches merge as is; Firefox's toolbar would need wiring to use it |
| `2f178d28` | Fixed elements resized once the toolbar settles | Engine, merge |
| `5b503703` | Scroll hitch on finger lift | Engine (APZ), merge |
| `c8631a28` | Email field in login forms offered as a contact field (#604) | Engine (text input), merge |
| `d5aca4e0` | Faster JIT on TXM devices, attach in parallel (#611) | Engine patch merges; the JIT attach part must be ported by hand to `app/GeckoEngine/GeckoJIT.swift` |
| `41cb3742` | Poison decommitted JIT memory on iOS 26+ | Engine, merge (no effect on iOS 15) |
| `1fd3e76c` | Swift warnings in GeckoView | Merge |
| `46edf943` | Gecko CI saves its checkpoint at the time limit | CI, merge |

`GeckoSession.swift` merged cleanly. `GeckoViewInteractionDelegate` gained
parameters (`isDefaultPrevented`, `hitsVerticallyScrollableSubframe`, the
compositor scroll details, `compositorScrollDidEnd`): FireGecko's pull to
refresh conforms to the new signatures. The parallel JIT attach is ported to
`GeckoJIT.swift` (TrollStore path only).

### Taken since (2026-12-30)

Not a merge: only what matters here was taken from the commits after
`65791136`, up to `5c10e707` (2026-12-24).

| Commit | What | For FireGecko |
|---|---|---|
| `798dc4cd` | Enter and Backspace counted twice with a hardware keyboard (#622) | Taken |
| `a4f81a36` | Firefox 162.0.2 | Taken |
| `46e9f6e6` | Gecko CI frees disk space so checkpoints save | Taken |
| `22b16a52` | Toolbar stuck on pages too short to scroll | Left: only for Gecko's dynamic toolbar, which FireGecko doesn't use |
| `742d8ed4` | Fixed elements lagging behind the toolbar animation | Left, same reason |

The rest is Reynard's own interface and its JIT for devices without
TrollStore. `app/GeckoEngine/GeckoKeyboardAvoidance.swift` does what Reynard's
`ContentView.updateFocusedInputRelocation` does: the engine only reports where
the focused field is, the app moves the page above the keyboard.
