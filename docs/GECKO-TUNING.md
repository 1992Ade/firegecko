# Gecko tuning: Reynard's iOS build compared with GeckoView for Android

Reynard brought Gecko to iOS by hand, platform by platform. Android is the
closest platform Mozilla maintains (a phone, touch, little memory, GeckoView),
so where Android has a tuned setting and iOS does not, the iOS build usually
runs with desktop defaults. This page records the comparison, made against
Firefox 162.0.1 (`FIREFOX_162_0_1_RELEASE`), and what FireGecko does about it.

## Runtime prefs (applied by FireGecko, no engine rebuild)

GeckoView for Android sets about 140 prefs in
`mobile/android/app/geckoview-prefs.js`; Reynard's `mobile/ios/app/mobile.js`
sets 44. Of the ~100 Android-only prefs, most concern Android itself (crash
reporter, Android intents, DRM, accessibility services). The ones that matter
on a phone are set at startup by `GeckoRuntimePreferences.mobileTuning`
(`app/GeckoEngine/GeckoRuntimePreferences.swift`):

| Area | Prefs | Why |
|---|---|---|
| Processes | `dom.ipc.keepProcessesAlive.web` = 1, `dom.ipc.processPrelaunch.fission.number` = 1 | Keeps a content process ready. On iOS each new process also needs the JIT attached, so a cold process is a visible lag when opening a page. |
| Touch | `ui.touch.radius.*` (2–3 mm), `widget.double-click.*` | Tap fuzzing: a tap slightly beside a small link still hits it, as on Android. |
| Scrolling | `apz.y_skate_size_multiplier`, `apz.y_stationary_size_multiplier` = 1.5, `layout.framevisibility.numscrollportwidths` = 1 | Renders more of the page above and below the screen, so fast flings show less blank area. |
| Zoom | `apz.zoom_animation_duration_ms` = 250, `gfx.webrender.low-quality-pinch-zoom`, `zoom.maxPercent` = 400 | Smoother pinch-zoom, phone zoom range. |
| Selection | `layout.accessiblecaret.hapticfeedback`, `always_tilt`, `extend_selection_for_phone_number`, `caret_shown_when_long_tapping_on_empty_content` | Text selection handles behave like on a phone. |
| Memory | `browser.sessionhistory.max_entries` = 50, `browser.sessionhistory.contentViewerTimeout` = 360 | Fewer cached pages per tab. |
| Network / startup | `network.buffer.cache.size`, `network.http.largeKeepaliveFactor`, `network.http.keep-alive.timeout`, `urlclassifier.delay_prefixes_crc32_check`, `dom.max_script_run_time` = 20 | Android's mobile network values; the URL classifier check is moved off the startup path. |

Not copied on purpose: Android's fling physics (`apz.fling_*`,
`apz.android.chrome_fling_physics.*`), which imitate Android scrolling, not
iOS scrolling; anything about Android media decoders, SurfaceControl or
Widevine.

## Static prefs already handled by Reynard

Reynard's `StaticPrefList.yaml.patch` already extends many Android or macOS
blocks to iOS: process priority grace periods, `dom.suspend_inactive.enabled`,
legacy touch event APIs, GPU process, WebGPU, accelerated canvas, Metal ANGLE,
low-power threads, write-protected JIT code in content processes.

## To look at next (engine side)

- **Startup.** Several users report ~5 s of unresponsive UI after launch
  (Reynard #335, and on FireGecko). Measure where the time goes: Gecko
  initialisation, JIT attach per process, profile and database setup. Reynard
  just reduced database stalls at startup (`d56ec6bd`) and replaced its jetsam
  control with RunningBoard assertions (`b411cff4`).
- **Text input.** Reynard now caches the text input state sent by the content
  process (`d7786e93`), which removes main-thread stalls while a field has focus.
- **reCAPTCHA and bot checks.** Gecko on iOS announces itself as Firefox for
  Android; other signals (fonts, screen, touch, platform APIs) say iPhone.
  Check which ones disagree and align them.
- **WebGL 2 on older GPUs** (Reynard #534).

These come with the next Gecko rebuild, together with Reynard's latest engine
commits and the "clear data without touching web apps" change.
