# CJN Live

**Version 0.1.3 adds themes:** six built-in looks, a custom color/roundness editor with live preview, persistent selection, and portable theme import/export. Open **Settings → Appearance**. The validated theme framework and example JSON are documented in [THEMES.md](docs/THEMES.md). Current native checks are being rerun for theme changes; the 0.1.2 platform evidence below remains historical until that completes.

**Version 0.1.2 adds desktop player double-click, live stream information, curated channel lists, provider logos and visible guide progress.** Channel/guide scrolling now uses a dedicated scrollbar with stable, virtualized row sizes. The 10,000-channel mouse-drag regression passes with mocked playback; new native checks are configured separately. Current platform results are recorded in [VERIFICATION.md](docs/VERIFICATION.md).

**Version 0.1.1 fixed the black-window startup failure.** The packaged Mac and Windows apps now pass direct launch checks that capture their actual populated first screen. Startup paints before native setup, mounts the video before player commands, and provides a bounded Retry state. Earlier component tests missed the production entrypoint's initial volume call; those results were not proof of standalone startup.

Flutter/Dart IPTV client targeting **Android TV, Windows, and macOS**. Android TV uses a dark, spacious remote interface; desktop uses compact channel rows, split browsing and a mini-player. Apple TV is a visual reference, not a deployment target. There is no bundled subscription, channel content, VOD, recording, or telemetry.

**Verification: 41 unit/widget tests, 4 Python checks and static analysis pass.** Version 0.1.2 builds on all three targets. The final macOS build passes mock flows, credential restart, native MP4/live-HLS continuity, real decoder diagnostics, desktop double-click and 10,000-channel scrollbar dragging while playing. Packaged Mac/Windows apps pass cold-launch UI captures. Android TV passes its mock flow, native MP4/live-HLS and credential-restart checks. Windows native audio remains blocked by its hosted runner having zero sound devices; its native checks remain failing. Physical audible/surface continuity and input checks remain open. See [0.1.2 CI evidence](https://github.com/totte94l/CJNIPTV/actions/runs/46181426460), [draft PR #1](https://github.com/totte94l/CJNIPTV/pull/1), the [verification record](docs/VERIFICATION.md) and [native checklist](docs/NATIVE_VERIFICATION.md).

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
mkdir -p /tmp/cjn-fixture
bash tool/generate_test_media.sh /tmp/cjn-fixture/cjn-test.mp4
python3 -m http.server 8765 --bind 127.0.0.1 --directory /tmp/cjn-fixture
```

In a second terminal, run `flutter run -d macos --dart-define=TEST_MEDIA=http://127.0.0.1:8765/cjn-test.mp4`. Loopback HTTP avoids relying on a macOS sandbox grant for an arbitrary local file. On Windows, place the generated fixture at `C:/Temp/cjn-test.mp4` and use `--dart-define=TEST_MEDIA=file:///C:/Temp/cjn-test.mp4`.

For Android, use a device-readable file or serve **only the dedicated synthetic fixture directory** on your permitted local network (stop the loopback server first if reusing its port):

```sh
python3 -m http.server 8765 --bind 0.0.0.0 --directory /tmp/cjn-fixture
flutter run -d YOUR_ANDROID_TV_DEVICE --dart-define=TV=true --dart-define=TEST_MEDIA=http://10.0.2.2:8765/cjn-test.mp4
```

`10.0.2.2` is the Android emulator's host alias, not a physical TV address. Use your permitted LAN host for physical hardware. Do not expose private media or credentials. `TEST_MEDIA` is a developer-only media override, never a place for subscription credentials.

Build unsigned/development packages on their matching hosts:

```sh
flutter build apk --debug --dart-define=TV=true
python3 tool/verify_tv_apk.py build/app/outputs/flutter-apk/app-debug.apk
flutter build windows --debug
flutter build macos --debug
```

Android output is `build/app/outputs/flutter-apk/app-debug.apk`; Windows output is `build/windows/x64/runner/Debug/` (keep the whole directory); macOS output is `build/macos/Build/Products/Debug/cjn_iptv.app`. Release signing/notarization and installers are separate work. Android CI needs `/dev/kvm` access for the API 36 TV emulator; the workflow checks this explicitly.

CI restores `lib/main.dart` after integration tests before uploading debug artifacts. Desktop downloads additionally require the packaged-app launch/pixel check to pass. Use the 0.1.2 artifacts below: some earlier runs uploaded test entrypoints, and the initial restored main entrypoint had a cold-start deadlock. A debug artifact can be available while an independent native playback check is failing; inspect the checks before treating a target as fully verified.

The macOS artifact contains `cjn-macos-debug.tar.gz`; extract with `tar -xzf cjn-macos-debug.tar.gz` to preserve executable modes and framework symlinks. Windows artifacts contain only the final runner directory. Android uses debug-key signing, Windows is unsigned, and macOS is ad-hoc signed; these are development outputs. Rebuilding an ad-hoc macOS app can trigger OS Keychain authorization; the restart check intentionally relaunches an unchanged binary.

Verified 0.1.2 application source `f4d1d513aafb828d446e621f3b3f037a8d7338ac` produced these replacements. Quit the old application completely before replacing its `.app`/runner folder. No settings reset or credential deletion is needed. GitHub Actions retention applies.

| Target | Download | Observed verification |
| --- | --- | --- |
| Android TV | [0.1.2 debug APK](https://github.com/totte94l/CJNIPTV/actions/runs/46181426460/artifacts/15278152981) | Debug build/TV manifest, emulator mock flow, native MP4/live HLS with real diagnostics/Info, and credential restart passed |
| Windows | [0.1.2 debug runner folder](https://github.com/totte94l/CJNIPTV/actions/runs/46181426460/artifacts/15278167012) | Debug build, mock flow, credential restart and packaged-app UI launch passed; native audio still needs an audio-enabled host |
| macOS | [0.1.2 debug app archive](https://github.com/totte94l/CJNIPTV/actions/runs/46181426460/artifacts/15277183826) | Debug build, mock/credential restart, native MP4/live HLS with diagnostics/double-click/10k dragging, and extracted-package cold launch all passed |

[Mac startup capture](https://github.com/totte94l/CJNIPTV/actions/runs/46181426460/artifacts/15277378341) and [Windows startup capture](https://github.com/totte94l/CJNIPTV/actions/runs/46181426460/artifacts/15277649518) contain the actual rendered demo screen and safe readiness metadata.

## Container SDK alternative

When the direct Google SDK download host is unavailable, this task verified a working third-party CI image from the permitted GitHub Container Registry:

```sh
docker run --rm -v "$PWD:/app" -w /app \
  ghcr.io/cirruslabs/flutter@sha256:5d943d2f328d8e6624d56eefd1f9a71897b96e79b766dfb0f2e42c6b6498cf8d \
  sh -c 'flutter pub get && flutter analyze && flutter test --coverage'
```

The image reports Flutter 3.38.5, Dart 3.10.4 and engine revision 1527ae0ec5, matching the pinned release metadata. Cirrus Labs has stopped updating this image repository; this exact historical image is used for verification, not as a maintained deployment base. On this managed Cloud computer, Docker uses `--host=unix:///var/run/docker.sock`; its configured proxy is preserved and the host CA bundle is mounted read-only at `/etc/ssl/certs/ca-certificates.crt`. Do not disable TLS verification. A Linux container does not supply macOS/Windows native build or hardware playback evidence.

## Provider connection

Settings → **Connect account**: enter server URL, username, password, and MPEG-TS (`.ts`) or HLS (`.m3u8`). Only synthetic example: `https://tv.example.invalid/prefix`, username `demo-user`, password `not-a-real-password`. Path prefixes and ports are retained. Account authentication precedes loading live categories/channels. Missing category endpoints fall back to `Other`; malformed lists fail safely. EPG uses `get_short_epg` with bounded four-worker concurrency. Listings appear progressively; visible/playing channels are prioritized. The Guide heading shows how many channels have been checked. Rows distinguish queued, loading, available, empty and failed requests. Missing guide rows offer Retry and Map guide. Failed updates preserve saved listings. Guide requests are separate from the media stream; a working video does not imply that a provider supplies programme data. If the provider returns no usable guide, import its XMLTV URL/file in Settings. Provider timestamps must be epoch seconds; unspecified wall-clock time zones are not guessed.

HTTPS and normal certificate checks are the default. HTTP requires the explicit exposure checkbox. API/import redirects are refused; give the final source URL. Android's manifest permits cleartext transport so a deliberately approved HTTP provider can function. **Native player redirect/downgrade behavior still needs verification.** No global TLS bypass is installed.

Credentials are stored with `flutter_secure_storage` (Android Keystore-backed encrypted storage, macOS single-app login Keychain, Windows platform-backed plugin storage). Source URLs and file paths are also kept in this vault because they may contain secrets. Favorites, mappings, settings and cached guide/catalog metadata live in the application's support directory as schema-versioned JSON with serialized writes, atomic replacement and a previous-state backup. App diagnostics discard third-party Dart print output and expose deliberate sanitized messages; native process logging still needs inspection on every target.

Favorites, curated lists and mappings are namespaced by account/channel. Missing channels retain their favorite IDs and reappear as favorites if the same provider ID returns; unavailable IDs are not displayed as playable rows. Account replacement preserves old non-secret snapshots/favorites for that identity; account removal clears the selected account's secrets, favorites, curated lists, mappings and catalog/EPG cache, then stops playback and returns to demo. External source definitions are independent and are removed separately.

## Themes

Settings → **Appearance** offers Midnight Mint, Ocean, Ember, Amethyst, Paper (light) and High Contrast. Use **Create theme** or a preset's **Customize a copy**, adjust named colors and corner roundness, then **Save and use**. Custom themes can be edited, duplicated, deleted, exported and imported. Changes persist across restart and keep playback running. Remote-friendly color swatches complement hex input. Import/paste opens a preview; Cancel changes nothing. Contrast validation prevents unreadable saved combinations.

See [the custom theme framework](docs/THEMES.md) and [example theme](themes/cinema.json) for the versioned JSON format, semantic tokens, limits and Dart extension points. Themes change colors and rounded corners; navigation, input, TV/desktop sizing and video behavior remain application-owned.

## Channel lists and logos

Open **Lists → Create channel list**, name it (for example **Svenska kanaler**), and search/filter channels. Select individual channels or use **Add matching** / **Remove matching**. **Show selected only** exposes Up/Down controls for your preferred order. Save once; selecting the list opens its channels. A selector above Channels/Favorites/Guide/Search offers quick access; **All channels** restores the catalogue. Edit, rename or delete from Lists. Membership changes, list selection and reordering never tune a channel.

Lists survive restart and refresh. Missing channel IDs remain saved and reappear if restored by the provider; only available channels are playable. Schemas 0/1 migrate to schema 2 preserving favorites/mappings. Account removal also deletes its lists.

Xtream's `stream_icon` supplies logos automatically. Missing, unsupported or failed artwork uses initials. Artwork loads only for visible rows, with four concurrent requests, a 512 KiB compressed-image limit, 96-pixel decode targets and a 128-image memory cache. HTTP requires the account's explicit consent; redirects are refused. Token-bearing artwork URLs are never saved in ordinary channel caches, so offline startup may show initials until the catalogue refreshes. Manual logo overrides and SVG rendering are not implemented.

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
- TV: directional navigation, visible focus, last focused channel remembered per section, row focus nodes disposed with virtualized rows, scroll positions via page storage; Back closes browsing to full-screen first. Full-screen **Hide controls** leaves a focused **Show controls** action; Select/Enter reveals the toolbar without changing playback. From full-screen, Back returns to browsing until browsing has been dismissed to the root player; another Back at that root asks before stopping playback and exiting. Hardware focus restoration and root Back behavior remain unverified.
- Desktop: mouse hover/scroll and keyboard navigation; Escape closes the current presentation. Narrow desktop windows use a mini-player. Double-click the video to enter full-screen and double-click again to return to the previous layout; the Full screen button also toggles. Playback controls expose Browse, Full screen, Mini player, Mute/volume, Favorite, Player info and Stop with accessible names. **Player info** updates resolution, frame rate, codecs, reported video/audio bitrates, audio format, buffer and hardware-decoder information every two seconds. Unsupported values say **Not reported**; bitrates are reported estimates or stream metadata, not measured network throughput. Opening information never changes playback, and no stream URL or credentials are displayed.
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

Use a disposable installation/device/profile for platform integration tests. Flutter's Android test teardown uninstalls the app and clears its data; do not run those commands over an installation containing real account data. The dedicated credential-restart helper preserves the installation between its two phases.

CI defines formatting/analysis/unit checks, Android debug APK + compiled TV manifest inspection + API 36 Android TV x86-64 emulator integration, and Windows/macOS debug builds + mock integration. Each target runs separate native decoder checks using synthetic MP4 and rolling live HLS, plus credential persistence across two real processes. The 0.1.2 results are recorded in [VERIFICATION.md](docs/VERIFICATION.md). Both desktop packages also passed direct standalone launches and actual rendered UI captures. Windows failed its independent MP4/HLS native checks with audio-output errors and zero sound devices. These remain failing checks; no null audio sink substitutes for verification. See [NATIVE_VERIFICATION.md](docs/NATIVE_VERIFICATION.md).

## Architecture, dependencies and remaining gates

`lib/app` composes state/theme/layout; `core` provides domain models, bounded transport and storage; `features/accounts` adapts Xtream, `features/epg` parses/resolves guide sources, and `features/playback` isolates the native backend. Explicit `ChangeNotifier` state and injected provider/player/clock/vault/HTTP/store keep tests independent. See [architecture decisions](docs/DECISIONS.md).

`media_kit` / `media_kit_video` are MIT; their selected native libmpv/FFmpeg default builds use LGPL playback configurations. Settings → Open-source licenses contains native notices and Flutter's package notices. The [native dependency review](docs/NATIVE_DEPENDENCIES.md) records resolved versions, upstream sources, build flags and inspected Windows binary hashes/license strings. Final release notice/source/relinking and codec review remains open. Intended media is non-DRM MPEG-TS/HLS with H.264/AAC; compiled decoder support does not guarantee DRM, hardware acceleration or every provider variant.

Remaining gates: Windows native playback on an audio-enabled host; visible video and audible continuity on every target; physical remote/input/accessibility/scaling; native log redaction and redirect/TLS behavior; real authorized provider and network-loss recovery; macOS persistent file grants and physical GPU rendering; representative device performance budgets and release packaging/signing. No physical target or authorized provider account was supplied. Provider artwork is loaded when available, with initials as fallback. Search scans a cached index in a worker; guide lookup uses a per-channel index. See the verification record for exact evidence and blockers.

## Synthetic performance check

```sh
dart run tool/benchmark.dart docs/benchmark-linux.json
```

This generates a redistributable XMLTV fixture in memory: 10,000 channels, 100,000 programs, 12,416,689 XML bytes. On the recorded Linux x86-64 development container (3 logical CPUs, Dart 3.10.4 JIT, no player), worker parsing took about 1.16 s, all-channel indexed lookup 21.6 ms, worker search-index creation 233 ms, and 20 search samples had a 4.4 ms median / 18.6 ms maximum. Peak process RSS was about 460 MiB. See [raw measurements](docs/benchmark-linux.json). These are observations, not target-device acceptance budgets; the benchmark does not measure native frame timing, audio gaps or TV memory pressure.
