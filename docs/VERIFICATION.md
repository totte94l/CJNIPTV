# Verification record — 2026-11-29

## 0.1.6 Windows distribution and Android TV focus

The user reported `MSVCP140D.dll` missing on Windows 11 and remote focus getting stuck on a Xiaomi TV. The Windows package was a Debug build; its developer-host launch was insufficient portability evidence. Previous Debug download links are withdrawn. The corrected bundle builds in Release configuration and installs the compiler's redistributable runtime beside the executable. Every native binary is audited (normal/delay imports, x64, complete app-local dependencies, no Debug CRT); actual loaded runtime paths are checked during launch. The exact Release diagnostic build retains environment-token and demo-only screenshot guards, and ordinary Release builds disable the probe by default.

TV fixes remove closed content-scope boundaries and disabled-player focus targets, add bounded virtual-row focus/scrolling with a visible outline, restore useful content focus after navigation/full-screen, support D-pad escape from editable fields, replace TV sliders with explicit value actions and retain form controllers until dialog widgets unmount. Three pointer-free cases exercise 1000 channels/60 row moves with metadata refresh, navigation/selection/full-screen return, Search/credential fields/Back, and volume controls. CI additionally runs those cases inside the Android TV engine. Physical Xiaomi hardware remains unavailable; this is not a claim of physical-device verification.

[Run 46280256151](https://github.com/totte94l/CJNIPTV/actions/runs/46280256151) tests application source **`015c6888e639923678e4a56938dc819da9551a3e`**, version **0.1.6+9**. Pinned Flutter 3.38.5 / Dart 3.10.4 CI formatting/analyzer, **66 Dart unit/widget cases** and **19 Python checks** passed. The final focused three-case TV suite and all 19 Python checks also passed locally. New packaging checks cover normal/delay/transitive Debug CRT imports, malformed/wrong-architecture PE files, missing app-local dependencies, actual loader origins, unused JNI/JVM dependency rejection and idempotent bootstrap. Boot checks cover unready input, offline/timeouts, dead emulator processes and refusal to target physical devices.

| Target | Actual 0.1.6+9 result |
| --- | --- |
| Android TV | **Passed** debug APK/compiled TV manifest; all three pointer-free focus cases inside the API 36 TV x86-64 engine (1000 channels/60 moves, guide refresh, navigation restoration, Search/account/Back and volume); mock flow; unchanged-installation credential process restart; separate native MP4/live-HLS checks (two cases/source), all 21 theme/presentation combinations and controls idle/reveal while retaining one open/session/volume. |
| Windows | **Passed** debug build/mock flow/credential restart, final **Release x64** build, every normal/delay import across **20 native files**, **eight app-local retail runtime DLLs**, AOT/data checks and no Debug CRT. The copied final Release package launched directly with 48 channels, volume 80, 1028×681 pixels, 64 sampled colors and non-black ratio **0.6853460096900996**. Actual `msvcp140.dll`, `vcruntime140.dll` and `vcruntime140_1.dll` loaded from the copied app directory; screenshot and dependency manifest inspected. Native MP4/live-HLS **failed** with zero sound devices, audio-output errors, video width 1280, audio channels null and three bounded same-channel open attempts. |
| macOS | **Passed** debug build/mock flow, unchanged-binary credential restart, native MP4/live HLS (two cases/source), all 21 theme/presentation combinations, list edits/resizing, double-click, diagnostics and 10,000-row scrollbar stress. The final archive passed extracted direct cold launch: 48 channels, volume 80, 800×600 pixels, 64 sampled colors and non-black ratio **0.7024**. Actual screenshot inspected. |

Downloads from that exact source: [Windows Release x64](https://github.com/totte94l/CJNIPTV/actions/runs/46280256151/artifacts/15318111825), [Android TV APK](https://github.com/totte94l/CJNIPTV/actions/runs/46280256151/artifacts/15317952366), [Mac app](https://github.com/totte94l/CJNIPTV/actions/runs/46280256151/artifacts/15317878060), [coverage](https://github.com/totte94l/CJNIPTV/actions/runs/46280256151/artifacts/15318011008), [Windows startup/loader/dependency proof](https://github.com/totte94l/CJNIPTV/actions/runs/46280256151/artifacts/15317947208), [Mac startup capture](https://github.com/totte94l/CJNIPTV/actions/runs/46280256151/artifacts/15317619050). Documentation-only commits after the tested source do not change these binaries.

Earlier audits correctly blocked publishing an unused Android-only JNI bridge requiring a JVM and an unused ANGLE `zlib.dll` importing Debug CRTs. Windows now disables optional JNI discovery and excludes only that inspected, unreferenced ANGLE Debug DLL; required renderers remain. OS classifications for `UIAutomationCore.dll`/`Avicap32.dll` were corrected against Microsoft documentation. See [WINDOWS_PACKAGING.md](WINDOWS_PACKAGING.md) and [NATIVE_DEPENDENCIES.md](NATIVE_DEPENDENCIES.md) for source/hash evidence. Missing real dependencies and all Debug imports still fail verification.

Earlier Android attempts failed before app tests: the third-party boot action's immediate unlock returned 255; replacing its setup initially omitted the ADB path and relied on the default AVD location. CI now sets SDK tools and a dedicated AVD home explicitly, waits for boot/input/settings readiness, detects early emulator exit and emits boot diagnostics. The final emulator became ready at 15:53:10 UTC; remote cases passed at 15:54:32, mock flow at 15:55:05, native MP4 at 15:56:05, live HLS at 15:57:07 and credential phases at 15:57:47/15:57:59. App tests receive no automatic retries.

Only Windows' two native media failures keep this run red; no audio assertion was disabled or replaced with a null sink. Physical Xiaomi remote behavior, clean physical Windows 11 playback, actual rendered/acoustic continuity, authorized-provider compatibility and production signing remain unverified. Android debug signing can vary between CI runners and prevent an in-place upgrade. The physical remote checklist and unchanged native checks are in [NATIVE_VERIFICATION.md](NATIVE_VERIFICATION.md).

## 0.1.5 player activity and search refresh

[Run 46250669324](https://github.com/totte94l/CJNIPTV/actions/runs/46250669324) tests application source **`a1870e2da44ddc11eef7a336b3cbd23bba24df34`**, version **0.1.5+8**. Local and CI formatting/analyzer, **63 Dart unit/widget cases** and **7 Python checks** passed. New regressions exercise hover across video/toolbar boundaries, channel-label visibility, three-second idle/reset behavior on desktop and remote layouts, consumed slider keys, held/cancelled gestures, focus preservation outside the player and one video lifetime. Search cases block workers during provider guide batches and mapping invalidations to prove retained matches/no spinner, bounded/coalesced concurrency, query-race rejection, failure retention and newly arriving programme matches. Native tests additionally wait through the real idle timeout and restore controls with a key while checking stream/session/decoded audio/video continuity. Final results for this source:

| Target | Actual 0.1.5+8 result |
| --- | --- |
| macOS | **Passed** debug build, mock flow, credential process restart, native MP4 and rolling live HLS (two tests/source), all 21 theme/presentation combinations, list edits/resizing, double-click, diagnostics and 10,000-row thumb dragging. Native playback advances with decoded audio/video parameters while controls/label hide after three seconds and return on Enter, retaining one open/session. The exact packaged app passed direct cold launch (800×600, 48 channels, volume 80, 64 colors, non-black ratio 0.7024); actual screenshot inspected with idle toolbar/header absent. |
| Android TV | **Passed** debug APK/compiled launcher manifest, API 36 TV x86-64 emulator mock flow, credential process restart and native MP4/live HLS, including all themes/presentations and idle hide/key reveal without changing session. |
| Windows | Build, mock flow, credential restart and packaged-app cold launch **passed** (1028×681, 48 channels, volume 80, 64 colors, non-black ratio 0.6853460096900996); actual screenshot inspected. Both native playback checks **failed**: zero sound devices, audio-output errors, video width 1280, audio channels null and three bounded same-channel open attempts. No audio assertion was disabled or replaced by a null sink. |

Downloads: [Mac app](https://github.com/totte94l/CJNIPTV/actions/runs/46250669324/artifacts/15306560720), [Android TV APK](https://github.com/totte94l/CJNIPTV/actions/runs/46250669324/artifacts/15306296775), [Windows folder](https://github.com/totte94l/CJNIPTV/actions/runs/46250669324/artifacts/15306550320), [coverage](https://github.com/totte94l/CJNIPTV/actions/runs/46250669324/artifacts/15306106074), [Mac startup capture](https://github.com/totte94l/CJNIPTV/actions/runs/46250669324/artifacts/15306570804), [Windows startup capture](https://github.com/totte94l/CJNIPTV/actions/runs/46250669324/artifacts/15305529457). Documentation-only commits after the tested source do not change these binaries. Native decoder/clock checks and demo startup captures do not establish physical acoustic output, uninterrupted rendered media or hardware remote/scaling behavior. Those gates and real authorized-provider compatibility remain unverified.

## 0.1.4 personalized browsing and typography

[Run 46248007383](https://github.com/totte94l/CJNIPTV/actions/runs/46248007383) tests application source **`fb0c010066107120781c7ecfa7aedefaacaa90f1`**, version **0.1.4+7**. Documentation-only commits after this source do not change its binaries.

Both local Flutter 3.38.5 / Dart 3.10.4 Linux container checks and CI passed: formatting, analyzer, **57 Dart unit/widget tests**, and **7 Python tests**. The seven new cases cover real disk restart of the last list/selected channel, default manual resume versus explicit startup autoplay/missing IDs, provider cache freshness across real disk reloads, manual/forced/scheduled refresh and failed-request backoff, four-worker curated priority ahead of ordinary visible channels, transactional membership persistence, actual wide/portrait image decoding without distortion, real partial-progress disk checkpoints while other guide requests remain blocked, and player-side list creation/editing through compact/wide resizing with one video mount/open. Existing 10,000-row scrollbar, theme, keyboard/focus and provider/mapping/recovery tests still pass.

The native MP4/live-HLS scenario now includes creating a custom list from the playing channel and desktop wide/stacked resizing, alongside diagnostics, double-click, scrollbar stress and all 21 combinations of seven themes with the remaining three presentation modes. Final results for this application source:

| Target | Actual 0.1.4+7 result |
| --- | --- |
| macOS | **Passed** debug build, mock flow, unchanged-binary OS credential restart/read/delete, native MP4 and live HLS (two cases/source), 21 theme/presentation combinations, list creation during playback, wide/stacked resizing, double-click, Player info and 10,000-channel thumb dragging. One open/session and unchanged native volume are retained, with decoded audio/video parameters present. The exact packaged archive passed direct cold launch: 800×600, 48 channels, volume 80, 64 sampled colors, non-black ratio 0.77. Actual screenshot inspected. |
| Android TV | **Passed** debug APK/compiled TV launcher manifest, API 36 TV x86-64 emulator mock flow, native MP4/live HLS (two cases/source), 21 theme/presentation combinations and list creation during playback, plus unchanged-installation credential process restart/read/delete. |
| Windows | Build, mock flow, credential restart and packaged-app startup **passed**: 1028×681, 48 channels, volume 80, 64 colors, non-black ratio 0.7477831611664686. Actual screenshot inspected. Both native playback checks **failed** with zero sound devices, audio-output errors, video width 1280, decoded audio channels null and three bounded same-channel open attempts. No audio assertion was bypassed. |

Earlier 0.1.4 build-6 source `d2ec46bc9d42ccf15fbd326e65ff0445d826a6ba` in run 46246855631 initially hit an Android emulator/ADB unlock failure before any application test ran. Retrying that Android job passed all checks. The final build-7 run above passed Android on its first attempt and adds the partial guide checkpoint regression. This is distinct from Windows' persistent missing-audio-device failure, which remains visible and keeps the overall workflow red.

Downloads from the final source: [Mac app](https://github.com/totte94l/CJNIPTV/actions/runs/46248007383/artifacts/15305295330), [Android TV APK](https://github.com/totte94l/CJNIPTV/actions/runs/46248007383/artifacts/15304493566), [Windows folder](https://github.com/totte94l/CJNIPTV/actions/runs/46248007383/artifacts/15304414660), [coverage](https://github.com/totte94l/CJNIPTV/actions/runs/46248007383/artifacts/15304508615), [Mac startup proof](https://github.com/totte94l/CJNIPTV/actions/runs/46248007383/artifacts/15304019608), [Windows startup proof](https://github.com/totte94l/CJNIPTV/actions/runs/46248007383/artifacts/15305146964). Root README includes extraction and exact reproduction commands. Physical visual/acoustic continuity, physical TV input/scaling, real authorized provider compatibility, native file dialogs, Windows audio-device verification and release signing remain separate gates.

## 0.1.3 themes

[Run 46193102981](https://github.com/totte94l/CJNIPTV/actions/runs/46193102981) validates application source **`93d802bd5df3c59de9be30a8ad81daa84d6066e3`**. Documentation-only commits after that source do not change the referenced artifacts.

Flutter 3.38.5 / Dart 3.10.4 CI formatting/analyzer and all **50 Dart unit/widget tests plus 7 Python tests passed**. Local analyzer, the final focused 9-case theme suite (about 5 seconds) and all 7 Python tests also passed; the preceding full local suite passed 49 cases before the platform-sharing regression was added. New cases cover preset/example-theme JSON round trips, strict format/size/contrast validation, persistent selection/custom themes, failed-save rollback and corrupt saved settings, mouse/remote selection, delayed-I/O focus retention, supported-platform file-sharing actions, compact editor/import preview and invalid color edits. Video surface/session/commands and scroll/focus stay intact across theme and presentation changes with a mocked player.

| Target | Actual 0.1.3 result |
| --- | --- |
| macOS | **Passed** debug build, mock flow, OS credential write → unchanged-process restart → read/delete, native finite MP4 and rolling live HLS (2 cases/source), real diagnostics and all 28 theme/presentation combinations while preserving stream/session/volume. Extracted final build-5 package launched directly and produced a populated 800×600 screen, 48 channels, volume 80, 64 sampled colors and non-black ratio 0.9075; screenshot visually inspected. macOS 26 ARM64 runner, Flutter 3.38.5 debug, software rendering. |
| Android TV | **Passed** debug build/compiled TV launcher manifest, emulator mock flow, native MP4/live HLS (2 cases/source) including all 28 theme/presentation combinations and real diagnostics, and unchanged-installation credential process restart/read/delete on API 36 TV x86-64. |
| Windows | Debug build, mock flow, credential restart and standalone package startup **passed** (1028×681, 48 channels, volume 80, 64 colors, non-black ratio 0.9027). Both native media cases **failed**: zero sound devices, audio-output errors, decoded video width 1280, audio channels null and three bounded same-channel open attempts. No null sink or disabled audio assertion substitutes for verification. |

Native cases cycle all six built-in palettes and a custom theme in each of full-screen, overlay, split and mini-player, verifying advancing native playback, unchanged session/open/volume and decoded audio/video parameters. These are independent from the fake-player tests. An earlier Android run failed in emulator startup before launching the app; a fresh run on the previous application revision passed. The final result above is the source used for downloads. A Windows startup harness race deleted the JSON probe while its writer still held it; the helper now closes its own process before bounded cleanup. Three Python regressions verify readiness, process/cleanup ordering and transient file locks. macOS exports use a user-selected read/write grant, verified in bootstrap tests; Android hides unsupported Save As and keeps JSON copy/paste.

Theme colors/corners are verified by software tests; physical accessibility/input scaling, actual visible/audible continuity, authorized-provider compatibility, production signing and target-device performance budgets remain open. See [THEMES.md](THEMES.md) for the format, resource limits, extension points and exact reproduction commands.

## 0.1.2 channel browsing and player refinements

Local verification on the Linux `cjn-verify` container (Flutter 3.38.5 / Dart 3.10.4, debug widget tests): analyzer clean, the 40-case full Dart suite passed in approximately 22 seconds, then all 8 focused channel/player cases passed (including an additional narrow-TV Info-button regression), and 4 Python checks passed. The new tests exercise actual mouse scrollbar-thumb dragging through 10,000 synthetic channels with macOS widget behavior, both Channels and Guide, long names, mid-drag guide arrival and continued mocked playback. Rows remain virtualized (fewer than 30 ListTiles mounted); the same video subtree mounts once and receives exactly one explicit open. This is a regression scenario, not a universal hardware performance budget or proof of the user's original native crash cause.

Other new checks cover progressive guide publication before the catalogue finishes, visible-channel priority, empty versus failed responses, account-scoped ordered list persistence with unavailable IDs, list creation/bulk selection without tuning, safe bounded artwork fetches, provider logo parsing without URL persistence, double-click return to split/mini, and the player information panel retaining session/surface identity. Schemas 0/1 migrate to 2.

[Final 0.1.2 run 46181426460](https://github.com/totte94l/CJNIPTV/actions/runs/46181426460) tests application source **`f4d1d513aafb828d446e621f3b3f037a8d7338ac`**. Subsequent documentation-only commits do not change these binaries. CI formatting/analyzer, **41 Dart tests and 4 Python tests passed**. The initially clipped Android TV Info button was moved beside the primary controls; the narrow-TV hit-test regression passes.

| Target | Actual result |
| --- | --- |
| macOS | **Passed** debug build, mock flow, credential write → restart → read/delete, native MP4 and live HLS (2 cases each), real 1280×720/H.264/AAC/fps/audio diagnostics and Info dialog, double-click full-screen return, and actual thumb dragging through 10,000 synthetic channels while native media keeps one open/session/volume. Runner `macos-26-arm64`, Flutter 3.38.5 debug, software renderer. Extracted final package launched directly and captured a populated 800×600 screen (48 channels, volume 80, 64 sampled colors, non-black ratio 0.9075). Capture visually inspected. |
| Windows | Debug build/mock flow, real credential restart and packaged-app cold launch passed (1028×681, 48 channels, volume 80, non-black ratio 0.9027). Both independent native media cases **failed**: sound-device count 0, audio-output errors, decoded width 1280, audio channels null and three bounded opens. No audio assertion is disabled or replaced with a null sink. |
| Android TV | **Passed** debug build and TV manifest, emulator mock flow, native MP4/live HLS (2 cases each) with real decoder metadata and Info dialog, all presentation/route continuity checks, and unchanged-installation credential write → process restart → read/delete on API 36 TV x86-64. |

Native checks are independent from the mock-backed suite. The user-specific provider crash was not reproduced from a stack trace; the changed scrollbar/controller/focus/row-geometry handling passes the documented large-list cases. Physical visible/audible continuity, representative device performance budgets, private-provider compatibility and production release gates remain unverified. Builds are development artifacts, without production signing/notarization.

## 0.1.1 cold-start correction and packaged-app proof

The user reported an entirely black Mac window from the 0.1.0 artifact. The earlier component/integration evidence below did **not** exercise production `main()` on a cold launch and must not be read as proof that the packaged application started correctly.

Root cause was verified against the pinned package source: `VideoController` marks the player video-attached and initializes after a Flutter frame; native `setVolume` waits for the attached controller. Production `main()` awaited initial volume before calling `runApp`, preventing the required frame. Version 0.1.1 paints loading first, mounts the real app/video, then initializes volume. Startup now has a redacted, bounded Retry state and closes failed/late sessions. Three new regression cases cover frame ordering, retry/disposal, and stale initialization after a timeout.

[Run 46167735950](https://github.com/totte94l/CJNIPTV/actions/runs/46167735950), source **`b1be721f96ad31a176a3b711a96432f80e33cee6`**:

- Formatting, analysis, **32 Dart tests** and **4 Python tests** passed. All platform builds and existing mock/native checks ran again; Android/macOS jobs passed. Windows remains failing only its two native playback cases on a host with zero sound devices.
- The final Mac tar archive was extracted to a fresh temporary location and its executable launched directly, without Flutter test/driver or warm frames. It reached an actual rendered **800×600** demo UI, **48 channels**, native volume **80**, 64 sampled colors and **90.75% non-black samples**. The app wrote its own rendered frame, which was downloaded and visually inspected: channel rows, navigation and player controls are visible.
- The final Windows runner folder was copied and its executable launched the same way. It reached a **1028×681** UI with 48 channels, volume 80, 64 sampled colors and **90.27% non-black samples**. This confirms UI startup, not playback with a working audio endpoint.
- The packaged-app checks are required before desktop artifact upload. The local debug probe is explicitly opted in by a random environment token, refuses private account/source/favorite/mapping data, captures only the application canvas and emits whitelisted metadata. Ordinary launches capture nothing; release builds disable it.

Replacement [Mac app](https://github.com/totte94l/CJNIPTV/actions/runs/46167735950/artifacts/15272701050), [Windows runner](https://github.com/totte94l/CJNIPTV/actions/runs/46167735950/artifacts/15272349035), and [Android APK](https://github.com/totte94l/CJNIPTV/actions/runs/46167735950/artifacts/15272612141). Evidence: [Mac startup image/JSON](https://github.com/totte94l/CJNIPTV/actions/runs/46167735950/artifacts/15272895684), [Windows startup image/JSON](https://github.com/totte94l/CJNIPTV/actions/runs/46167735950/artifacts/15272443323). Earlier 0.1.0 download links below are historical diagnostics, not recommended app builds.

## Repository and toolchain

`/workspace/CJNIPTV` initially had an unborn `work` branch and a fetched `origin/main` containing only `AGENTS.md`. The contract was restored from that ref; no existing app source was replaced.

The direct official SDK host (`storage.googleapis.com`) is denied by this Cloud environment's proxy (HTTP CONNECT 403), not by Google. The environment-change tool rejected adding that host because the published configuration does not allow it. This was initially reported as an SDK blocker. A later check found a permitted alternative: the GitHub Container Registry's existing Cirrus Labs Flutter image.

Downloaded and executed:

```
ghcr.io/cirruslabs/flutter@sha256:5d943d2f328d8e6624d56eefd1f9a71897b96e79b766dfb0f2e42c6b6498cf8d
```

It reports Flutter 3.38.5, framework f6ff1529fd, Dart 3.10.4, engine revision 1527ae0ec5 matching primary release metadata. Cirrus Labs' image repository is no longer maintained; this pinned historical image is a development verification source, not a maintained release base. No proxy bypass or disabled TLS validation was used. The managed Docker endpoint is `/var/run/docker.sock`, with the host CA bundle mounted read-only and its configured session proxy retained.

## Checks actually completed

- `python3 tool/bootstrap.py` using Flutter 3.38.5: generated Android/Windows/macOS runners and applied TV manifest + macOS entitlements.
- `flutter pub get`: succeeded; actual `pubspec.lock` generated (100 dependencies resolved).
- `dart format --output=none --set-exit-if-changed lib test integration_test tool`: passed after formatting.
- `flutter analyze`: **No issues found** after fixing the media_kit NativePlayer import collision and subsequent edits.
- `flutter test --coverage --reporter expanded` passed during implementation; the final `flutter test --reporter expanded` run passed **29 tests** in approximately 11 seconds in the Linux container. Includes desktop/TV widgets, Back handling, single surface lifetime through presentation/resize, intentional tuning, resolver races, queued native command ordering/Stop, command failure recovery, provider parsing/credentials encoding, XML/gzip safety/DST/mapping, source refresh retention, schema migration, persistence recovery and macOS renderer capability fallback. These use fake player/secure storage where appropriate; they do not prove native playback.
- Test-driven repairs: TV text-theme scaling assertion fixed; command serialization changed to an explicit queue with per-command completion/error handling; widget teardown runs its asynchronous disposal outside the fake test clock. Tests now cover both a native-open failure followed by success and Stop during an in-flight open.
- `python3 -m unittest discover -s tool -p 'test_*.py' -v`: **4 tests passed**, checking idempotent native configuration/preservation, Windows bootstrap JSON preambles, bounded range serving, and HLS manifest/segment-only serving without unrelated file access.
- Python bytecode compilation of setup scripts; shell syntax check of media generator; XML fixture syntax; CI YAML structure; `git diff --check`: passed during implementation.
- Synthetic fixture generation: 120-second H.264 1280×720/30fps + AAC 48 kHz file; `ffprobe` confirmed codecs and duration. This establishes fixture validity, not rendering or audible continuity.
- Live fixture validation: regenerated with two-second keyframes, looped in real time into a rolling HLS manifest without `EXT-X-ENDLIST`, and read over the restricted HTTP fixture server with `ffprobe`. Six seconds yielded 180 H.264 video packets and 283 AAC audio packets; the manifest advanced during reading. This validates the source, separately from the native HLS platform checks recorded below.

## Android build attempt

`flutter build apk --debug --dart-define=TV=true` was attempted in the container. The first attempt failed before compilation because Java did not automatically use the session proxy (`UnknownHostException: services.gradle.org`). Configuring Java HTTP/HTTPS proxy properties and a temporary truststore containing the session CA allowed Gradle dependency resolution to proceed. The final attempt failed at `:app:checkDebugAarMetadata`: requests for `io.flutter` engine Maven POMs at `https://storage.googleapis.com/download.flutter.io/` returned HTTP 403. No APK was produced. This is a concrete network-policy dependency; no TLS bypass or fabricated Maven artifact was used.

## Additional completed checks

- Account-flow test executes account setup with synthetic credentials, URL XMLTV import, persisted mapping/favorites, debounced guide search, offline refresh, restart and account/source deletion. Secret values are absent from ordinary state files.
- Loading/failure widget tests reject false LIVE status and raw backend traces. Missing secure credentials remain actionable; removing an unavailable account does not stop an unrelated demo session.
- Mapping widget test searches/assigns/clears mappings without player commands. TV Back closes browsing first, then confirms root exit; cancellation preserves playback.
- Tests cover source removal during download, parsing worker cancellation and failed persistence of a valid refreshed guide without erasing the previous guide.
- Search input is debounced (180 ms), work runs in isolates and stale results cannot replace a newer query. Guide per-channel indexes avoid per-row scans of all programs; JSON persistence and external cache restoration run off the UI isolate.
- `dart run tool/benchmark.dart docs/benchmark-linux.json` ran on a synthetic 10,000-channel / 100,000-program / 12,416,689-byte XML fixture. Raw observed timings and RSS are retained in that JSON; hardware target budgets are not established.
- Google's current primary Android TV system-image catalog lists API 36 x86-64; CI was corrected from the unavailable API 35 TV x86-64 image. CI includes compiled APK TV manifest inspection and separate native decoder + real secure-storage API checks, as well as mock integration, for all three targets.

## Platform CI evidence

[Draft PR #1](https://github.com/totte94l/CJNIPTV/pull/1) runs the required jobs on suitable GitHub hosts. [Run 46129665513](https://github.com/totte94l/CJNIPTV/actions/runs/46129665513), source `b0215d8d56cb4ef20a77713737b64bb9159611f5`, established:

| Check | Observed result |
| --- | --- |
| Dart | Formatting, analysis, 28 unit/widget tests passed |
| Android | Debug APK build and compiled TV manifest passed; API 36 TV x86-64 emulator booted using KVM; mock integration passed; native credential round trip and decoder/presentation continuity tests both passed (2 tests) |
| Windows | Debug build, mock integration and real credential round trip passed; decoder check failed with audio-output errors; `Win32_SoundDevice` count was **0** despite running audio services |
| macOS | Debug build, mock integration and real credential round trip passed; native test process exited after player allocation; only 1 of 2 native tests completed, exit code 1. Strict deep codesign validation passed; no CJN .ips report was available |

Earlier test-driven fixes addressed Windows Flutter bootstrap progress preceding JSON, macOS unused provisioning-dependent Keychain Sharing, and Android emulator KVM permissions. The Android action uses `-noaudio`: decoded audio metadata is tested, acoustic output is not. Desktop native failures stay visible in CI. No null audio sink, disabled assertion or fake native decoder makes those checks pass.

The native dependency review inspected exact Android/macOS build tags and the actual Windows DLL; see [NATIVE_DEPENDENCIES.md](NATIVE_DEPENDENCIES.md). Native notices and licenses are bundled and accessible from Settings. A temporary Flutter mock capture harness rendered TV at 1920×1080 and desktop at 1440×900 with SDK Roboto/Material fonts; channels and guide views were visually inspected. Those images explicitly label the fake video surface and establish layout only.

[Run 46130279280](https://github.com/totte94l/CJNIPTV/actions/runs/46130279280) captured the macOS failure precisely: `media_kit_video/OpenGLHelpers.swift:25: Fatal error: Unexpectedly found nil while unwrapping an Optional value`. The required OpenGL pixel format is absent on that hosted Mac. A native capability probe now selects the real software renderer when those requirements are unavailable. [Run 46131027067](https://github.com/totte94l/CJNIPTV/actions/runs/46131027067), source `27bbf63`, then passed macOS native decoding across all presentations.

Further actual evidence:

- [Run 46132030586](https://github.com/totte94l/CJNIPTV/actions/runs/46132030586), source `aaf268f`: macOS passed finite MP4 and rolling live HLS native continuity (2 tests per source), plus two separate prebuilt-app credential launches validating write → restart → read/delete. Windows also passed credential persistence; its MP4/HLS cases fail with the observed missing sound device.
- [Run 46132371061](https://github.com/totte94l/CJNIPTV/actions/runs/46132371061), source `2a812bf`: Android passed both native MP4/HLS cases (2 tests each), with one open and retained player/session/volume through routes and presentations. Credential restart exposed Flutter driver cleanup uninstalling the app: the host assertion rejected executing the write phase twice. The helper now keeps the installation and force-stops only its process.
- Flutter 3.38.5 source confirms both integration-test and normal driver teardown uninstall Android packages. Restart verification uses prebuilt binaries, host-checked phase reports, a non-secret PID marker and unchanged executable/signature hashes. An ad-hoc macOS rebuild is tested separately from restarting the same signed artifact.
- `dart compile kernel integration_test/secure_restart_driver.dart` succeeded for the host-side native test driver. Formatter/analyzer and all 29 unit/widget cases passed after adding focused full-screen Hide/Show; the 5 affected shell tests also passed after correcting the playing-channel favorite indicator.
- CI rebuilds `lib/main.dart` after integration before artifact upload. macOS uses a tar archive to retain executable modes/framework symlinks; a synthetic archive/extract check preserved both. Early artifacts from before the restoration step contain test entrypoints and are not product packages.

## Historical 0.1.0 component verification (not standalone startup)

[Run 46133514264](https://github.com/totte94l/CJNIPTV/actions/runs/46133514264) tested application source **`c7b85d73923b5024b7ce36d94f1f720586128f7b`**. Final documentation updates do not change that application source.

| Target/check | Actual final result |
| --- | --- |
| Dart/Python | Formatting and analysis passed; **29 Dart unit/widget tests and 4 Python tests passed** |
| Android TV | Debug build and TV manifest passed; mock flow passed; real native MP4 and rolling live HLS both passed (2 tests/source), including full-screen toolbar Hide/Show; unchanged-installation credential write → force-stop → restart → read/delete passed; product entrypoint rebuilt and APK uploaded |
| macOS | Debug build/mock flow passed; unchanged-binary credential restart passed; native MP4/live HLS both passed (2 tests/source) with software rendering, including toolbar Hide/Show; product entrypoint rebuilt; app tar archive uploaded |
| Windows | Debug build/mock flow and unchanged-binary credential restart passed; **both native media cases failed**: video dimensions 1280×720, audio channels null, audio-output errors, three bounded open attempts. Sound-device count **0**. Product entrypoint rebuild and runner-folder upload passed |

The Android native checks finished at 10:15 UTC and its separate credential verification at 10:16 UTC on 2026-11-28. Windows failure remains visible in CI and is a concrete requirement for an audio-enabled host, not a passed playback gate.

Product artifacts from that run:

- [Android debug APK](https://github.com/totte94l/CJNIPTV/actions/runs/46133514264/artifacts/15258728933)
- [Windows debug runner folder](https://github.com/totte94l/CJNIPTV/actions/runs/46133514264/artifacts/15258649166)
- [macOS debug app tar archive](https://github.com/totte94l/CJNIPTV/actions/runs/46133514264/artifacts/15259036578)

These are development builds under Actions retention, with no production credentials/media, release installer, production signing or notarization. Android uses its debug key, Windows is unsigned and macOS ad-hoc signed. The macOS tar preserves executable modes and framework symlinks. Use the exact rebuild commands in README after artifacts expire.

## Unverified gates

- Native video/audio observation on all targets, physical TV input and desktop scaling/accessibility; no interactive target hardware is available locally.
- Windows native audio requires a host with a working sound endpoint; the hosted runner has none. Android/macOS surface and audio observation still require a real visible/audible target; decoded parameters and an advancing clock do not establish acoustic continuity.
- Live/HLS reconnect and native redirect/TLS behavior, real authorized provider compatibility, final release component notice/source/relinking review, secure storage across process restart and native process log redaction.
- Persistent macOS file grants (security-scoped bookmarks are not implemented), large-provider performance budgets, memory behavior under adversarial guides, hardware remote accessibility and window/input scaling.

The source is statically checked; all debug builds, mock platform flows and real secure-storage restart checks have passed. Android and macOS pass separate finite/live native decoder checks. This does not certify audible/surface continuity, Windows native playback, live network-loss recovery or release readiness. No physical target or authorized provider account was supplied. Use `NATIVE_VERIFICATION.md` for the remaining evidence required by AGENTS.md.
