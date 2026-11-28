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
- Live fixture validation: regenerated with two-second keyframes, looped in real time into a rolling HLS manifest without `EXT-X-ENDLIST`, and read over the restricted HTTP fixture server with `ffprobe`. Six seconds yielded 180 H.264 video packets and 283 AAC audio packets; the manifest advanced during reading. This validates the source, separately from the pending native HLS platform checks.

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

[Run 46130279280](https://github.com/totte94l/CJNIPTV/actions/runs/46130279280) captured the macOS failure precisely: `media_kit_video/OpenGLHelpers.swift:25: Fatal error: Unexpectedly found nil while unwrapping an Optional value`. The required OpenGL pixel format is absent on that hosted Mac. A native capability probe now selects the real software renderer when those requirements are unavailable; that fix is awaiting its target rerun. Windows continues to require an actual sound endpoint.

## Unverified gates

- Native video/audio observation on all targets, physical TV input and desktop scaling/accessibility; no interactive target hardware is available locally.
- Windows native audio requires a host with a working sound endpoint; the hosted runner has none. macOS native initialization remains under investigation with scoped native renderer diagnostics.
- Live/HLS reconnect and native redirect/TLS behavior, real authorized provider compatibility, final release component notice/source/relinking review, secure storage across process restart and native process log redaction.
- Persistent macOS file grants (security-scoped bookmarks are not implemented), large-provider performance budgets, memory behavior under adversarial guides, hardware remote accessibility and window/input scaling.

The source is statically checked, all debug builds and mock platform flows have passed, and Android's separate native preflight passes. This does not certify audible continuity, desktop native support, live/HLS recovery or release readiness. Use `NATIVE_VERIFICATION.md` for the remaining evidence required by AGENTS.md.
