# Verification record — 2026-11-28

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

## Final application-source verification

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
