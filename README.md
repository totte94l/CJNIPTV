# CJN Live

Flutter/Dart IPTV client targeting **Android TV, Windows, and macOS**. Android TV uses a dark, spacious remote interface; desktop uses compact channel rows, split browsing and a mini-player. Apple TV is a visual reference, not a deployment target. There is no bundled subscription, channel content, VOD, recording, or telemetry.

**Status: static checks and 28 unit/widget tests pass; native verification pending.** The direct Flutter SDK host is blocked by this Cloud environment, but the permitted GitHub Container Registry provides a working pinned Flutter 3.38.5 / Dart 3.10.4 container. Native runners and the actual dependency lockfile have now been generated; static analysis passes after fixing an import collision. Platform verification is tracked on [draft PR #1](https://github.com/totte94l/CJNIPTV/pull/1/checks); rendered/audible continuity and hardware checks remain separate gates. See [verification record](docs/VERIFICATION.md) and [native checklist](docs/NATIVE_VERIFICATION.md).

## Toolchain and setup

Use **Flutter 3.38.5 stable** (Dart 3.10.x), pinned in `.fvmrc` and CI; install from the [official SDK archive](https://docs.flutter.dev/install/archive). Direct dependencies are pinned in `pubspec.yaml`. The resolved dependency graph is recorded in `pubspec.lock`.

Requirements:

- Python 3.10+ for native runner configuration; Git and Flutter on PATH.
- Android: Android Studio/SDK, SDK platform 36+, JDK 17, an Android TV emulator or device. Run `flutter doctor -v` and `flutter doctor --android-licenses`.
- Windows: Windows 10/11, Visual Studio 2022 with **Desktop development with C++**, Windows SDK, and Developer Mode for plugin symlinks.
- macOS: Xcode and command-line tools, CocoaPods, macOS 11+. Single-app secrets use the OS login Keychain with a dedicated service namespace; Keychain Sharing/provisioning is not required for this mode. Distribution signing/notarization is separate. Confirm native plugin deployment targets when resolving Pods.
- FFmpeg only for generating synthetic native test media; no FFmpeg executable is used by the app.

From the repository root, on macOS/Linux:

```sh
flutter --version
flutter doctor -v
python3 tool/bootstrap.py
flutter pub get
dart format lib test integration_test tool
flutter analyze
flutter test --coverage
```

On Windows, use `python tool/bootstrap.py` and the same Flutter/Dart commands in PowerShell. The bootstrap script refuses a different SDK, generates standard Flutter runners in a temporary directory, copies only missing `android/`, `windows/`, `macos/` directories, and applies the manifest/entitlements. It preserves existing native code. Native runners and the resolved lockfile are included in the working tree. CI runs bootstrap to verify native configuration idempotently.

Launch without an account (mock catalog and guide):

```sh
flutter run -d windows
flutter run -d macos
flutter devices
flutter run -d YOUR_ANDROID_TV_DEVICE --dart-define=TV=true
```

Run only the command for your host/target. The Android composition is TV by default; `TV=true` also allows checking that composition on desktop. Demo mode does not pretend to play a channel without media. To exercise real decoding, supply permitted test media:

```sh
bash tool/generate_test_media.sh /tmp/cjn-test.mp4
flutter run -d macos --dart-define=TEST_MEDIA=file:///tmp/cjn-test.mp4
```

For Windows, use `--dart-define=TEST_MEDIA=file:///C:/Temp/cjn-test.mp4`. For Android, use a device-readable file or serve the generated file on your local network:

```sh
python3 -m http.server 8765 --bind 0.0.0.0 --directory /tmp
flutter run -d YOUR_ANDROID_TV_DEVICE --dart-define=TV=true --dart-define=TEST_MEDIA=http://10.0.2.2:8765/cjn-test.mp4
```

`10.0.2.2` is the Android emulator's host alias, not a physical TV address. Use your permitted LAN host for physical hardware. Do not expose private media or credentials. `TEST_MEDIA` is a developer-only media override, never a place for subscription credentials.

## Container SDK alternative

When the direct Google SDK download host is unavailable, this task verified a working third-party CI image from the permitted GitHub Container Registry:

```sh
docker run --rm -v "$PWD:/app" -w /app \
  ghcr.io/cirruslabs/flutter@sha256:5d943d2f328d8e6624d56eefd1f9a71897b96e79b766dfb0f2e42c6b6498cf8d \
  sh -c 'flutter pub get && flutter analyze && flutter test --coverage'
```

The image reports Flutter 3.38.5, Dart 3.10.4 and engine revision 1527ae0ec5, matching the pinned release metadata. Cirrus Labs has stopped updating this image repository; this exact historical image is used for verification, not as a maintained deployment base. On this managed Cloud computer, Docker uses `--host=unix:///var/run/docker.sock`; its configured proxy is preserved and the host CA bundle is mounted read-only at `/etc/ssl/certs/ca-certificates.crt`. Do not disable TLS verification. A Linux container does not supply macOS/Windows native build or hardware playback evidence.

## Provider connection

Settings → **Connect account**: enter server URL, username, password, and MPEG-TS (`.ts`) or HLS (`.m3u8`). Only synthetic example: `https://tv.example.invalid/prefix`, username `demo-user`, password `not-a-real-password`. Path prefixes and ports are retained. Account authentication precedes loading live categories/channels. Missing category endpoints fall back to `Other`; malformed lists fail safely. EPG uses `get_short_epg` with bounded four-worker concurrency. Provider timestamps must be epoch seconds; unspecified wall-clock time zones are not guessed.

HTTPS and normal certificate checks are the default. HTTP requires the explicit exposure checkbox. API/import redirects are refused; give the final source URL. Android's manifest permits cleartext transport so a deliberately approved HTTP provider can function. **Native player redirect/downgrade behavior still needs verification.** No global TLS bypass is installed.

Credentials are stored with `flutter_secure_storage` (Android Keystore-backed encrypted storage, macOS single-app login Keychain, Windows platform-backed plugin storage). Source URLs and file paths are also kept in this vault because they may contain secrets. Favorites, mappings, settings and cached guide/catalog metadata live in the application's support directory as schema-versioned JSON with serialized writes, atomic replacement and a previous-state backup. App diagnostics discard third-party Dart print output and expose deliberate sanitized messages; native process logging still needs inspection on every target.

Favorites/mappings are namespaced by account/channel. Missing channels retain their favorite IDs and reappear as favorites if the same provider ID returns; unavailable IDs are not displayed as playable rows. Account replacement preserves old non-secret snapshots/favorites for that identity; account removal clears the selected account's secrets, favorites, mappings and catalog/EPG cache, then stops playback and returns to demo. External source definitions are independent and are removed separately.

## Guide sources and channel mapping

Settings → **Import file** or **Add URL** accepts XMLTV XML/gzip. Source cards offer rename, enable/disable, refresh, removal and a 1–168 hour cadence. Refresh is checked each minute **while the app is running**, not by a background OS job. Failure retains the last successful guide, including when the refreshed snapshot cannot be persisted; source cards show status and last success. Local file refresh requires continued platform permission to its original path; re-import after a sandbox grant expires or the file moves. Persistent security-scoped bookmarks are not implemented.

Imports run in a separate, killable isolate. Limits: 16 MiB input/download, 32 MiB decompressed XML, 10 seconds parsing, 100,000 program rows, retention from 24 hours ago to 14 days ahead. DTD/entity declarations are rejected before XML parsing, and the parser has no external fetch hook. Imported data is plain text, never active markup. Guides are bounded DOM imports rather than streaming XML. Per-channel indexes avoid scanning an entire guide for every row. Cache JSON encoding/decoding, cached external-guide restoration, search indexing and search matching run in workers. Removing a source cancels its HTTP/import work, and failed writes retain the prior guide. Development-runner measurements are recorded below; target-device budgets remain unverified.

Settings → **Channel mapping** lets you choose an IPTV channel, inspect automatic/explicit status, search external identifiers/names, preview an upcoming title, assign a mapping or clear it. Name equality is a suggestion only; ambiguous names never auto-map. Precedence:

1. Explicit enabled source + channel mapping. Invalid mappings show an explanation and require reassignment/clearing.
2. Provider entries with an end time after now.
3. An exact nonempty provider EPG identifier present in exactly one enabled external source.

Guides are selected as a source, rather than concatenated, avoiding cross-source duplicates. Disabled sources suppress their mappings without erasing them; removing a source clears its mappings. Mappings persist across refresh/restart.

XMLTV requires a full timestamp and numeric offset (`20261025023000 +0200`); internal times are UTC and display uses the OS local timezone. Missing/invalid offsets or impossible dates are skipped. Offset-aware DST transitions are tested in the fixture. Same-channel/start collisions choose the lexically first title; duplicates collapse. Missing stops use the next start within four hours, otherwise 30 minutes. Overlaps clip at the next start; gaps remain empty. The guide shows six channel-aligned hours with synchronized horizontal scrolling, a current-time marker, current progress/details, and explicit Watch only for current entries. Future entries only open details.

## Playback and input

One application-owned `PlaybackCoordinator` owns one native `Player` and one `VideoController`. A single video widget stays at the same tree position, with geometry changes for full-screen, TV overlay, split and mini layouts. Browsing state, guide highlights and focused channels never invoke tuning. Native commands are serialized; stale channel URL resolutions are rejected. Stream interruptions retry only the same channel twice (1 and 2 seconds), then show Retry/Browse. Stop, account changes and shutdown cancel recovery. Audio mute/volume are independent of presentation. Background/OS picture-in-picture behavior is not promised.

- **Select/OK or Enter on a channel row explicitly tunes that channel.** Star buttons only change favorites. Channel/program search debounces input for 180 ms and matches all entered terms across channel name, category and resolved guide titles; stale worker results are rejected. Programs open details.
- TV: directional navigation, visible focus, channel focus nodes retained per section, scroll positions via page storage; Back closes browsing to full-screen first. From full-screen, Back returns to browsing until browsing has been dismissed to the root player; another Back at that root asks before stopping playback and exiting. Hardware focus restoration and root Back behavior remain unverified.
- Desktop: mouse hover/scroll and keyboard navigation; Escape closes the current presentation. Narrow desktop windows use a mini-player. Playback controls expose Browse, Full screen, Mini player, Mute/volume, Favorite and Stop with accessible names.
- No hover previews/autotune, hidden scheduled recording, mandatory account for demos, or credentials in normal UI.

## Tests and CI

```sh
dart format --output=none --set-exit-if-changed lib test integration_test tool
flutter analyze
flutter test --coverage
flutter test integration_test/mock_flow_test.dart -d windows
flutter test integration_test/mock_flow_test.dart -d macos
flutter test integration_test/mock_flow_test.dart -d YOUR_ANDROID_TV_DEVICE --dart-define=TV=true
python3 -m unittest discover -s tool -p 'test_*.py' -v
```

Run host-specific commands on the corresponding OS. Unit/widget fixtures are offline and synthetic. Tests cover resolver races, Stop cancellation, presentation side effects, bounded same-channel recovery, source precedence, gzip/size/entity rejection, DST, missing stops, overlaps, store recovery/migration, provider parsing/authentication/encoding, browsing input, video-widget lifetime and resizing. The passing headless account-flow test covers secure-store abstraction, URL import, guide search, offline cache, restart and deletion. The platform mock integration flow additionally exercises the UI and is written to cover setup → play → favorite/search/guide → file import/map → offline refresh → restart → account deletion. Fake-player tests prove application intent, **not** audio/video continuity.

CI defines analysis/format/unit checks, Android debug APK + compiled TV manifest inspection + API 36 Android TV x86-64 emulator integration, and Windows/macOS debug builds + mock integration. Each platform job also attempts the separate native decoder preflight using generated synthetic video/audio; human-observed surface and acoustic continuity remain a separate release gate. Platform CI is running on the draft PR. The initial Android APK and macOS app builds completed; startup/integration/native results are being assessed. Local formatting, analysis and all 28 unit/widget tests pass. Artifacts are development builds, not signed/notarized releases. Platform builds and plugin compatibility must pass before claiming a build works. Native rendering/audio checks are deliberately separate: follow [NATIVE_VERIFICATION.md](docs/NATIVE_VERIFICATION.md).

## Architecture, dependencies and remaining gates

`lib/app` composes state/theme/layout; `core` provides domain models, bounded transport and storage; `features/accounts` adapts Xtream, `features/epg` parses/resolves guide sources, and `features/playback` isolates the native backend. Explicit `ChangeNotifier` state and injected provider/player/clock/vault/HTTP/store keep tests independent. See [architecture decisions](docs/DECISIONS.md).

`media_kit` / `media_kit_video` are MIT and document Android/macOS/Windows video+audio support. Their native libraries are libmpv/FFmpeg builds distributed through `media_kit_libs_video`; native dependency licensing varies by binary/build and can include GPL obligations. Do not distribute before reviewing resolved binary licenses/provenance and codec/patent obligations. Intended media is non-DRM MPEG-TS/HLS with commonly available H.264/AAC decoding; no codec, DRM, hardware acceleration or provider-specific variant is guaranteed until tested. Secure storage, file selector, XML and other package versions were checked against their published manifests, and resolve together under the pinned lockfile; native packaging remains subject to target builds.

Remaining gates: platform integration tests and native verification; review generated platform runners and lockfile; actual platform builds/startup/input; native surface and audible continuity; secure-store restart/deletion checks; real authorized provider compatibility; macOS file permission persistence; adaptive layout/accessibility checks; representative large-catalog/search/guide timing and memory budgets. No universal performance claim is made. Search scans a cached text index in a worker; channel guide lookup uses a per-channel index. Further streaming/index/storage work should follow target-device measurements. See the verification record for exact evidence and blockers.

## Synthetic performance check

```sh
dart run tool/benchmark.dart docs/benchmark-linux.json
```

This generates a redistributable XMLTV fixture in memory: 10,000 channels, 100,000 programs, 12,416,689 XML bytes. On the recorded Linux x86-64 development container (3 logical CPUs, Dart 3.10.4 JIT, no player), worker parsing took about 1.16 s, all-channel indexed lookup 21.6 ms, worker search-index creation 233 ms, and 20 search samples had a 4.4 ms median / 18.6 ms maximum. Peak process RSS was about 460 MiB. See [raw measurements](docs/benchmark-linux.json). These are observations, not target-device acceptance budgets; the benchmark does not measure native frame timing, audio gaps or TV memory pressure.
