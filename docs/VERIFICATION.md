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
- `dart format --output=none --set-exit-if-changed lib test integration_test`: 24 files, no changes after formatting.
- `flutter analyze`: **No issues found** after fixing the media_kit NativePlayer import collision and subsequent edits.
- `flutter test --coverage --reporter expanded`: **28 tests passed**, final run approximately 14 seconds in the Linux container. Includes desktop/TV widgets, Back handling, single surface lifetime through presentation/resize, intentional tuning, resolver races, queued native command ordering/Stop, command failure recovery, provider parsing/credentials encoding, XML/gzip safety/DST/mapping, source refresh retention, schema migration and persistence recovery. These use fake player/secure storage where appropriate; they do not prove native playback.
- Test-driven repairs: TV text-theme scaling assertion fixed; command serialization changed to an explicit queue with per-command completion/error handling; widget teardown runs its asynchronous disposal outside the fake test clock. Tests now cover both a native-open failure followed by success and Stop during an in-flight open.
- `python3 -m unittest discover -s tool -p 'test_*.py' -v`: **3 tests passed**, checking idempotent native configuration and preservation of existing entries in temporary fixtures.
- Python bytecode compilation of setup scripts; shell syntax check of media generator; XML fixture syntax; CI YAML structure; `git diff --check`: passed during implementation.
- Synthetic fixture generation: 120-second H.264 1280×720/30fps + AAC 48 kHz file; `ffprobe` confirmed codecs and duration. This establishes fixture validity, not rendering or audible continuity.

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

## Platform CI assessment in progress

[Draft PR #1](https://github.com/totte94l/CJNIPTV/pull/1) runs the required jobs on suitable GitHub hosts. In [the initial run](https://github.com/totte94l/CJNIPTV/actions/runs/46127449602), Dart formatting/analysis/unit checks passed, the Android debug APK built and passed compiled TV-manifest inspection, and the macOS debug app built. Windows exposed first-invocation Flutter stdout containing bootstrap progress before JSON; the parser was repaired with a regression test. macOS then failed to launch its integration app; unused Keychain Sharing was removed in favor of the storage vendor's documented single-app Keychain configuration, retaining sandboxing. Startup diagnostics and native credential API checks were added to subsequent runs. Windows then built and passed its mock integration flow; after the Keychain configuration change, macOS passed mock integration and the real secure-storage credential round trip. Windows also passed that credential API check. Native decoder checks are still being assessed; no acoustic continuity claim is made. Final platform/runtime results are not certified by this intermediate record.

## Unverified gates

- Android build/startup and TV device/emulator integration; the local build is blocked by the Flutter engine Maven HTTP 403.
- Windows/macOS startup and native verification beyond the CI evidence above; no interactive target host is available locally.
- `integration_test/mock_flow_test.dart` on a platform runner; native continuity preflight and screen/audio observation on every target.
- Real authorized provider compatibility, codec/native binary license audit, secure storage restart/deletion and native process log redaction.
- Persistent macOS file grants (security-scoped bookmarks are not implemented), large-provider performance budgets, memory behavior under adversarial guides, hardware remote accessibility and window/input scaling.

The source is statically checked and its unit/widget suite passes, including synchronized guide scrolling. This does not certify native platform support, audible continuity, live/HLS recovery or release readiness. Use `NATIVE_VERIFICATION.md` for the remaining evidence required by AGENTS.md.
