# Native playback release gate

**Automated native checks pass on Android TV and macOS; Windows native audio is blocked by its runner's missing audio device.** Windows package startup is a separate gate: previous Debug-host startup results did not prove portability and their downloads are withdrawn. Use the Release bundle/runtime checks in [WINDOWS_PACKAGING.md](WINDOWS_PACKAGING.md). A fake player and an advancing timestamp do not prove rendered video or uninterrupted audible output. Complete this checklist before stating the entire playback contract is satisfied.

[Version 0.1.6 build-9 run 46280256151](https://github.com/totte94l/CJNIPTV/actions/runs/46280256151), source `015c6888e639923678e4a56938dc819da9551a3e`, passed the three pointer-free focus regressions inside the API 36 TV engine, all platform mock/credential restart checks, and separate Android TV/macOS MP4/live-HLS continuity checks. Windows' corrected Release package passed audits of all 20 native files, eight bundled retail runtimes and real loaded runtime paths, then directly launched a populated non-black first screen. Both final desktop screenshots were inspected. Windows native audio still fails on its zero-sound-device host. Full evidence/downloads are in [VERIFICATION.md](VERIFICATION.md); the focus tests still use a fake player, and the native scenarios independently use the real decoder.

[Version 0.1.5 build-8 run 46250669324](https://github.com/totte94l/CJNIPTV/actions/runs/46250669324), application source `a1870e2da44ddc11eef7a336b3cbd23bba24df34`, passed Android TV and Mac native MP4/live-HLS checks, all builds/mock flows/credential restarts and both desktop packaged cold launches. Native tests now wait for controls and the top-left channel label to hide after three seconds, then reveal them with Enter while retaining one open/session and decoded audio/video. Desktop mouse/keyboard/consumed-slider-key/gesture timing and silent search refresh are checked by the 63-case mock-backed suite. Both final startup screenshots were inspected. Windows native audio remains blocked by zero sound devices. Exact artifacts and results are in [VERIFICATION.md](VERIFICATION.md).

[Version 0.1.4 build-7 run 46248007383](https://github.com/totte94l/CJNIPTV/actions/runs/46248007383), application source `fb0c010066107120781c7ecfa7aedefaacaa90f1`, passed Android TV and macOS native MP4/live-HLS checks, all three builds, all mock flows and credential restarts, and both exact-package desktop cold launches. Native cases include adding the playing channel to a new list and desktop wide/stacked resizing, retaining one open/session/volume through all 21 theme/presentation combinations. The removed mini-player is no longer exercised; compact desktop windows stack video above browsing. Windows native cases remain failing with zero sound devices. The final Mac/Windows startup screenshots were inspected; this is separate from visual/acoustic media continuity. See the current [verification record](VERIFICATION.md) for downloads and measured startup results.

[Version 0.1.3 run 46193102981](https://github.com/totte94l/CJNIPTV/actions/runs/46193102981), source `93d802bd5df3c59de9be30a8ad81daa84d6066e3`, passed the Android/macOS native theme cases and both desktop standalone startup checks. Windows native media remains blocked by zero sound devices. This version expands the native MP4/live-HLS checks to cycle all six supplied themes and a custom theme in each presentation, retaining one stream/session/volume and decoded audio/video parameters. Current results and artifact links are recorded in [VERIFICATION.md](VERIFICATION.md). Theme palette/format validation and TV focus with delayed disk saves are checked separately by the mock-backed suite. Desktop file export uses the native save picker; macOS grants writes only to user-selected files. Android's pinned picker cannot choose a save location, so it offers JSON copy/paste instead.

[Version 0.1.2 run 46181426460](https://github.com/totte94l/CJNIPTV/actions/runs/46181426460), application source `f4d1d513aafb828d446e621f3b3f037a8d7338ac`, passed the Android TV and macOS native MP4/live-HLS checks, including real resolution/H.264/AAC/frame-rate/audio metadata and opening Player info. macOS additionally passed desktop double-click return-to-layout and actual scrollbar-thumb dragging through 10,000 synthetic channels while native media retained one open/session/volume. Mac/Windows extracted-packaged-app startup checks also passed. Windows' two native media checks failed with zero sound devices, audio-output errors and missing decoded audio parameters; those failures remain visible. See [VERIFICATION.md](VERIFICATION.md) for fixture/runner details and download evidence.

Version 0.1.1 additionally verifies the actual production desktop entrypoint on a cold launch. The previous 0.1.0 component tests missed an initial-volume/first-frame deadlock. [Run 46167735950](https://github.com/totte94l/CJNIPTV/actions/runs/46167735950) launches the final extracted Mac package and copied Windows runner directly, verifies initialized volume and populated demo channels, and captures a non-black rendered first screen. Both passed. This is separate from decoded media and acoustic/surface continuity checks below.

On a disposable demo profile, reproduce with:

```sh
python3 tool/smoke_desktop_app.py macos cjn-macos-debug.tar.gz --output /tmp/cjn-startup-proof
python tool/smoke_desktop_app.py windows C:/path/to/Release/cjn_iptv.exe --output C:/Temp/cjn-startup-proof
```

Only run the matching host command. The explicitly enabled opt-in probe captures the app's own canvas, not the desktop; normal launches capture nothing. Ordinary Release builds disable the probe unless compiled with `--dart-define=CJN_PACKAGE_PROBE=true`; CI enables that flag for the exact Windows Release package, while still requiring the per-launch token and demo-only data guard. Account/source/favorite/mapping/channel-list/custom-theme/remembered-channel data cause the capture to be refused. The helper terminates only its launched test process and preserves saved settings.

Use a **disposable test installation/device/profile**, without real provider data. Flutter 3.38.5's `flutter test` uninstalls Android integration apps and clears their data on teardown. The dedicated restart helper preserves its Android installation using `--keep-app-running` plus `adb shell am force-stop`; it never uses uninstall/clear-data between its phases.

## Prepare a permitted deterministic source

Run `bash tool/generate_test_media.sh /tmp/cjn-test.mp4` on a host with FFmpeg. The output is 120 seconds of synthetic moving test patterns and a 440 Hz AAC tone, H.264 1280×720 at 30 fps. It contains no provider media. `ffprobe` should show video H.264 and audio AAC/48 kHz.

Use a local file on desktop (`file:///C:/Temp/cjn-test.mp4`, `file:///tmp/cjn-test.mp4`). Android can use a device-readable file or an HTTP server on a permitted LAN; emulator host alias is `10.0.2.2`. For macOS sandboxed local-file access, select a permitted path or use a local HTTP test server; OS sandbox permissions must not be disabled to hide a failure.

The generator uses two-second keyframes. `run_native_check.py --live-hls` loops this fixture in real time with FFmpeg into a rolling six-segment/two-second HLS window without an end marker, serves only its manifest/segments, runs the same native continuity test, then tears down the server/encoder. It does not use subscription media. Repeat both finite-file and live-source checks; neither establishes live reconnect behavior without the interruption checklist below.

## Automated native preflight

CI runs this preflight separately from mock integration on each matching runner. [Run 46133514264](https://github.com/totte94l/CJNIPTV/actions/runs/46133514264), application source `c7b85d73923b5024b7ce36d94f1f720586128f7b`, passed Android TV API 36 x86-64 and macOS software-renderer MP4/live-HLS cases. They retain one open/session and unchanged native volume through browsing, all presentations and full-screen Hide/Show. Credential write → process restart → read/delete passed on all three targets. Windows media cases fail with audio-output errors and zero sound devices; no assertion was disabled. After normal setup, reproduce on an actual target:

```sh
python3 tool/run_native_check.py macos /tmp/cjn-test.mp4
python tool/run_native_check.py windows C:/Temp/cjn-test.mp4
flutter test integration_test/native_continuity_test.dart -d YOUR_ANDROID_TV_DEVICE --dart-define=TEST_MEDIA=http://10.0.2.2:8765/cjn-test.mp4
python3 tool/run_secure_storage_check.py macos
python tool/run_secure_storage_check.py windows
python3 tool/run_secure_storage_check.py YOUR_ANDROID_TV_DEVICE
python3 tool/run_native_check.py macos /tmp/cjn-test.mp4 --live-hls
python tool/run_native_check.py windows C:/Temp/cjn-test.mp4 --live-hls
python3 tool/run_native_check.py emulator-5554 /tmp/cjn-test.mp4 --live-hls
```

Only run the matching host/device command. The macOS helper serves only the generated fixture over an ephemeral loopback HTTP port with byte-range support so sandbox file grants are not required. Windows reads the local generated file. Missing media is a failure, not a silent skip. The file also tests real platform secure storage with a unique synthetic key, verifies read-back, deletes only that test key, and verifies removal. It does not prove cross-process persistence. The decoder test uses real media_kit, checks advancing position, nonzero decoded video dimensions/audio channels, one open, unchanged coordinator identity and no stop/dispose/volume calls through all presentations and sections. It does **not** measure acoustic output, black frames or GPU surface loss; use the next section too.

`run_secure_storage_check.py` additionally runs a write phase and a verify/delete phase in separate application processes with a fresh random synthetic key and a non-secret PID marker. It builds once and uses Flutter 3.38.5's prebuilt-app driver for both launches, verifies each reported phase and checks that the binary (plus macOS signature resources) stayed unchanged. This is essential: normal Flutter test/driver cleanup uninstalls Android apps, and rebuilding between phases changes a macOS ad-hoc app's code requirement. Neither models an ordinary restart. Android uses the keep-running flag and an explicit force-stop to retain its data; desktop uses the existing prebuilt app. Tests use only synthetic keys. If interrupted between phases, the synthetic key and marker may remain in that test app's data. Do not clear a user's entire vault to clean them up.

For a physical Android TV, use its Flutter device ID plus `--media-host=YOUR_PERMITTED_LAN_IP` with the HLS helper. Android serving binds the host interfaces to make the synthetic fixture reachable; desktop serving binds loopback. The server exposes only the generated fixture/segment names.

## Physical TV remote regression

The automated `integration_test/tv_remote_test.dart` uses only arrows, Select/OK and Back for app navigation (text simulates the system keyboard). It keeps the player mocked to isolate focus behavior; run the native media checks separately. Use a disposable TV installation for Flutter integration commands because test teardown removes its data. Installing the product APK for manual testing does not require clearing existing settings.

On the reported Xiaomi TV, record the model, Android/Google TV version, app build and remote type, then repeat with its actual remote:

1. Open Channels and move down at least 60 rows, including held/repeated Down. Move up again, then Left to navigation. Focus must remain visibly outlined and the stream must stay unchanged until OK selects a row.
2. Open an empty Favorites view and return to Channels. Open a curated list and return to navigation after scrolling. Background guide updates must not pull focus away from navigation or the current row.
3. Open Search, type with the TV keyboard, dismiss the keyboard and press Down to reach results; Left must return to navigation. Up/Down must also leave account fields without needing Tab.
4. Select a channel, open/close browsing with Back, wait for full-screen controls to hide, press OK to reveal them and activate Browse. The prior channel row must be reachable again. Dismiss account/source dialogs with Back and continue navigating.
5. Enter volume controls, change the value with OK on minus/plus, then move Right to the next action. Repeat at minimum/maximum volume. Try the theme editor's roundness actions too.

Repeat while live media and EPG updates are active. Record the last reachable item and exact key sequence if focus sticks. Emulator focus tests cannot establish Xiaomi firmware/remote behavior, and decoded media assertions cannot establish audible output.

## Human-observed continuity

Launch the same source in the app. Record OS/device/GPU, SDK/resolved package lock, release/debug mode, fixture checksum, stream format and hardware decoding status if available. Capture screen and system audio with platform tools, keeping credentials absent. Verify:

- Video moves and the tone is audible before, during and after browsing Channels, Favorites, Search and Guide.
- Arrow/Tab focus, hover, scroll, category changes, search input and future/current guide details do not tune or interrupt audio/video. Explicit channel-row Select tunes exactly once.
- Double-click into/out of full-screen, open/close Player info, create/reorder/select curated lists, drag the channel scrollbar from top to bottom with a large catalogue, then test full-screen → overlay → split → compact stacked → full-screen and window resizing preserve the same session and do not black out the surface. Repeat mute/volume settings through each transition.
- Switch all themes, create/edit a custom theme, import/paste a theme, export a theme on desktop (copy JSON on Android), and restart to verify selection persistence while checking visible/audible continuity. Confirm native file dialogs and user-selected write access on real desktop hardware.
- TV remote-only navigation reaches all controls, Back dismisses dialogs/overlays predictably, and focus/scroll restore to the prior browsing position. On desktop test mouse, keyboard, narrow/maximized windows and scaled text.
- For a LAN stream, remove connectivity, observe bounded recovery of the same channel, restore connectivity, then test explicit Retry and Stop during reconnect. No different channel may appear.
- Keychain/Keystore/Windows secure storage writes, reloads and deletes an obviously synthetic account/source across a process restart. Inspect ordinary cache files and application/native logs for secret leakage. Re-test with redirects and failed native opens using synthetic credentials only.
- File picker works on TV; local XMLTV import and restart preserve cached entries. macOS sandbox file refresh may require re-selection; document that result instead of claiming persistent grants.

For each case record expected/observed behavior, timestamps, source open count, visible defects/audio gaps and reproduction steps. Fail the gate on any application-induced decoder reset, hidden tune, media-surface loss or audible gap.

## Performance evidence

Use a representative synthetic catalog/guide fixture and report its channel/program counts and byte sizes. Record device, build mode, load/parse/refresh/search durations, memory and frame timings while media plays. Establish budgets on representative target hardware before acceptance. This task has not established such budgets or run these measurements.

| Target | Startup/input | Native preflight | Visible video + audible continuity | Secure storage | Packaging |
| --- | --- | --- | --- | --- | --- |
| Android TV | Three pointer-free focus regressions and mock flow passed inside TV engine; physical Xiaomi remote unverified | MP4 + rolling live HLS passed, API 36 x86-64 | Unverified; CI emulator uses `-noaudio` | API and unchanged-installation cross-process read/delete passed | Product debug APK and TV manifest passed; stable signing/release unverified |
| Windows | Mock flow passed | MP4/HLS failed: hosted runner has 0 sound devices and audio-output errors | Unverified | API and cross-process read/delete passed | Release x64, all 20 native dependencies, eight app-local runtimes, actual loader origins and populated cold launch passed; physical Windows 11/installer/signing unverified |
| macOS | Mock flow passed | MP4 + rolling live HLS passed with software renderer | Unverified; physical GPU path unverified | API and unchanged-binary cross-process read/delete passed | Product debug app/archive passed; strict codesign validation passed during diagnosis; distribution unverified |

An Android emulator's decoded audio parameters do not establish host acoustic output. Windows requires a host with a working audio endpoint to complete the unchanged native test. macOS's missing OpenGL pixel format is handled by a native capability probe before constructing the player; it selects real software rendering when needed. No target is labeled fully verified from decoded metadata alone.
