# CJN Live

Flutter/Dart IPTV client targeting **Android TV, Windows, and macOS**. Android TV uses a dark, spacious remote interface; desktop uses compact channel rows, split browsing and a larger player above browsing in compact windows. Apple TV is a visual reference, not a deployment target. There is no bundled subscription, channel content, VOD, recording, or telemetry.

**Version 0.1.6 fixes Windows packaging and TV remote focus:** Windows downloads use a portable x64 Release bundle with app-local Microsoft runtime DLLs; developer-only debug DLL dependencies are rejected. TV navigation escapes content scopes, scrolls/focuses virtual rows, restores browsing after full-screen and uses remote-friendly value buttons. Form fields can be left with Up/Down, and controllers remain valid through dialog dismissal. Physical Xiaomi TV retesting is still required.

**Player controls and search:** player controls and the top-left channel label follow mouse/keyboard/remote activity. Desktop controls hide when the pointer leaves the player; full-screen hides both after three idle seconds. Search keeps its current results visible while guide data refreshes, with one background worker and no repeating loading flash.

**Collections and appearance:** logos keep their original proportions; add the playing channel to existing/new lists directly from the player; your last list, browsing section and selected channel survive restart. Provider EPG reuses its saved cache, checks curated channels first and has a configurable refresh schedule. A bundled Lato font supplies consistent titles, content and metadata. The mini-player has been removed.

The code lives on [`codex/iptv-live-slice`](https://github.com/totte94l/CJNIPTV/tree/codex/iptv-live-slice), with changes in [draft PR #1](https://github.com/totte94l/CJNIPTV/pull/1). The default `main` branch remains the original contract until that PR is merged.

**Themes:** Midnight Mint, Ocean, Ember, Amethyst, Paper and High Contrast, plus a custom editor with isolated preview, persistent selection and portable import/export. Open **Settings → Appearance**. The validated theme framework and example JSON are documented in [THEMES.md](docs/THEMES.md).

**Verification:** Version 0.1.6 passed all 66 Dart tests and 19 tool tests, Android TV emulator remote/native checks, and Windows Release dependency/loader/startup checks. See [VERIFICATION.md](docs/VERIFICATION.md) for exact evidence and downloads below. Previous Windows Debug downloads are withdrawn: developer-host startup masked the reported `MSVCP140D.dll` failure. Native Windows audio testing remains separately blocked by the hosted runner's missing sound device. Physical Xiaomi input still needs retesting.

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
flutter build windows --release
flutter build macos --debug
```

Android output is `build/app/outputs/flutter-apk/app-debug.apk`; Windows output is `build/windows/x64/runner/Release/` (keep the whole directory); macOS output is `build/macos/Build/Products/Debug/cjn_iptv.app`. Release signing/notarization and installers are separate work. Android CI needs `/dev/kvm` access for the API 36 TV emulator; the workflow checks this explicitly.

CI restores `lib/main.dart` after integration tests, builds Windows downloads in Release configuration, and keeps Android/macOS development builds. Desktop downloads additionally require the packaged-app launch/pixel check to pass; Windows also requires its dependency audit. Use the versioned links below: some early runs uploaded test entrypoints, and the initial restored main entrypoint had a cold-start deadlock. A package can be available while an independent native playback check is failing; inspect the checks before treating a target as fully verified.

The macOS artifact contains `cjn-macos-debug.tar.gz`; extract with `tar -xzf cjn-macos-debug.tar.gz` to preserve executable modes and framework symlinks. Windows artifacts contain the entire portable Release runner directory, including the compiler-provided Microsoft C++ runtime DLLs, `data`, `WINDOWS-README.txt` and `WINDOWS-PACKAGE.json`. Extract everything together and run `cjn_iptv.exe`; no Flutter/Visual Studio installation is required. Never distribute the Windows Debug directory. See [WINDOWS_PACKAGING.md](docs/WINDOWS_PACKAGING.md). Android uses debug-key signing, Windows is unsigned, and macOS is ad-hoc signed; these are development outputs. Rebuilding an ad-hoc macOS app can trigger OS Keychain authorization; the restart check intentionally relaunches an unchanged binary.

Android CI has no persistent signing secret; debug certificates can differ between runners. Android may therefore reject an in-place update from another CI build. A stable signing key is required for reliable updates preserving the existing installation. Keep the installed app/data if an update is rejected; uninstalling would remove its saved data. No production signing key has been supplied.

Verified **0.1.6+9** application source `015c6888e639923678e4a56938dc819da9551a3e` produced these packages in [run 46280256151](https://github.com/totte94l/CJNIPTV/actions/runs/46280256151). Quit the old desktop application completely before replacing it; extract Windows into a new folder and keep every DLL and `data` together. Desktop replacement needs no settings reset or credential deletion. Android update signing is described above. GitHub Actions retention applies.

| Target | Download | Observed verification |
| --- | --- | --- |
| Android TV | [0.1.6 build-9 debug APK](https://github.com/totte94l/CJNIPTV/actions/runs/46280256151/artifacts/15317952366) | TV manifest, three pointer-free remote cases in API 36 TV engine, mock flow, credential restart and separate native MP4/live-HLS across all 21 theme/presentation combinations passed; physical Xiaomi unverified |
| Windows | [0.1.6 build-9 Release x64 folder](https://github.com/totte94l/CJNIPTV/actions/runs/46280256151/artifacts/15318111825) | Release build, all 20 native-file dependency audits, eight bundled retail runtimes, actual app-local runtime loading and direct cold launch passed; native audio tests still fail on the soundless CI host |
| macOS | [0.1.6 build-9 debug app archive](https://github.com/totte94l/CJNIPTV/actions/runs/46280256151/artifacts/15317878060) | Debug build/mock flow, credential restart, native MP4/live-HLS, all themes/presentations, list edits/resizing and extracted-package cold launch passed |

[Mac startup capture](https://github.com/totte94l/CJNIPTV/actions/runs/46280256151/artifacts/15317619050) and [Windows startup capture/dependency manifest](https://github.com/totte94l/CJNIPTV/actions/runs/46280256151/artifacts/15317947208) contain the actual rendered demo screen and safe readiness metadata; both were visually inspected. Windows additionally records the audited native dependency graph/hashes and confirmed app-local runtime basenames. These captures verify application startup, independently of native media decoding.

## Container SDK alternative

When the direct Google SDK download host is unavailable, this task verified a working third-party CI image from the permitted GitHub Container Registry:

```sh
docker run --rm -v "$PWD:/app" -w /app \
  ghcr.io/cirruslabs/flutter@sha256:5d943d2f328d8e6624d56eefd1f9a71897b96e79b766dfb0f2e42c6b6498cf8d \
  sh -c 'flutter pub get && flutter analyze && flutter test --coverage'
```

The image reports Flutter 3.38.5, Dart 3.10.4 and engine revision 1527ae0ec5, matching the pinned release metadata. Cirrus Labs has stopped updating this image repository; this exact historical image is used for verification, not as a maintained deployment base. On this managed Cloud computer, Docker uses `--host=unix:///var/run/docker.sock`; its configured proxy is preserved and the host CA bundle is mounted read-only at `/etc/ssl/certs/ca-certificates.crt`. Do not disable TLS verification. A Linux container does not supply macOS/Windows native build or hardware playback evidence.

## Provider connection

Settings → **Connect account**: enter server URL, username, password, and MPEG-TS (`.ts`) or HLS (`.m3u8`). Only synthetic example: `https://tv.example.invalid/prefix`, username `demo-user`, password `not-a-real-password`. Path prefixes and ports are retained. Account authentication precedes loading live categories/channels. Missing category endpoints fall back to `Other`; malformed lists fail safely. EPG uses `get_short_epg` with bounded four-worker concurrency. Listings appear progressively. Playing/remembered channels, custom-list members and favorites have a separate priority queue ahead of ordinary visible channels; four requests may already be in flight when a list changes. The Guide heading shows progress and the refresh schedule. Successful results (including empty responses) persist across launches. Partial progress is checkpointed every 15 seconds while the queue runs, so closing before a large catalogue finishes does not discard the entire batch. Settings → **Playback & guide → Provider EPG refresh** offers manual-only or 1/3/6/12/24/48 hours (default 6). Only missing or due channels are fetched automatically; old caches without a timestamp refresh once. Checks run on launch and each minute while the app runs, with no background OS job. Failed channels retain cached data and wait at least 15 minutes before another automatic attempt. **Refresh provider guide now** and per-channel Retry bypass freshness/backoff. Providers offering only short-range listings may require a shorter interval or an XMLTV source. Rows distinguish queued, loading, available, empty and failed requests. Missing guide rows offer Retry and Map guide. Failed updates preserve saved listings. Guide requests are separate from the media stream; a working video does not imply that a provider supplies programme data. If the provider returns no usable guide, import its XMLTV URL/file in Settings. Provider timestamps must be epoch seconds; unspecified wall-clock time zones are not guessed.

HTTPS and normal certificate checks are the default. HTTP requires the explicit exposure checkbox. API/import redirects are refused; give the final source URL. Android's manifest permits cleartext transport so a deliberately approved HTTP provider can function. **Native player redirect/downgrade behavior still needs verification.** No global TLS bypass is installed.

Credentials are stored with `flutter_secure_storage` (Android Keystore-backed encrypted storage, macOS single-app login Keychain, Windows platform-backed plugin storage). Source URLs and file paths are also kept in this vault because they may contain secrets. Favorites, mappings, settings and cached guide/catalog metadata live in the application's support directory as schema-versioned JSON with serialized writes, atomic replacement and a previous-state backup. App diagnostics discard third-party Dart print output and expose deliberate sanitized messages; native process logging still needs inspection on every target.

Favorites, curated lists and mappings are namespaced by account/channel. Missing channels retain their favorite IDs and reappear as favorites if the same provider ID returns; unavailable IDs are not displayed as playable rows. Account replacement preserves old non-secret snapshots/favorites for that identity; account removal clears the selected account's secrets, favorites, curated lists, mappings and catalog/EPG cache, then stops playback and returns to demo. External source definitions are independent and are removed separately.

## Themes

Settings → **Appearance** offers Midnight Mint, Ocean, Ember, Amethyst, Paper (light) and High Contrast. Use **Create theme** or a preset's **Customize a copy**, adjust named colors and corner roundness, then **Save and use**. Custom themes can be edited, duplicated, deleted, exported and imported. Changes persist across restart and keep playback running. Remote-friendly color swatches complement hex input. Import/paste opens a preview; Cancel changes nothing. Contrast validation prevents unreadable saved combinations.

See [the custom theme framework](docs/THEMES.md) and [example theme](themes/cinema.json) for the versioned JSON format, semantic tokens, limits and Dart extension points. Themes change colors and rounded corners; navigation, input, TV/desktop sizing and video behavior remain application-owned.

## Channel lists and logos

Open **Lists → Create channel list**, name it (for example **Svenska kanaler**), and search/filter channels. Select individual channels or use **Add matching** / **Remove matching**. **Show selected only** exposes Up/Down controls for your preferred order. Save once; selecting the list opens its channels. A selector above Channels/Favorites/Guide/Search offers quick access; **All channels** restores the catalogue. Edit, rename or delete from Lists. Use **Add playing channel to lists** in the player toolbar, or the playlist-plus button beside any channel, to check existing collections and optionally enter a **New list name**, then **Save lists**. Unchecking a list removes only that channel from it. Membership changes, list selection and reordering never tune a channel.

Lists survive restart and refresh. Missing channel IDs remain saved and reappear if restored by the provider; only available channels are playable. Schemas 0/1 migrate to schema 2 preserving favorites/mappings. Account removal also deletes its lists and remembered view.

Xtream's `stream_icon` supplies logos automatically. Missing, unsupported or failed artwork uses initials. Artwork loads only for visible rows, with four concurrent requests, a 512 KiB compressed-image limit, aspect-preserving decode bounds of 96×96 pixels and a 128-image memory cache. HTTP requires the account's explicit consent; redirects are refused. Token-bearing artwork URLs are never saved in ordinary channel caches, so offline startup may show initials until the catalogue refreshes. Wide and portrait images fit inside a padded 56×40 frame without stretching or cropping. A provider image with distortion or whitespace baked into its pixels can still look uneven; manual logo overrides and SVG rendering are not implemented.

Typography uses bundled Lato Regular/Medium/Semibold/Bold (400/500/600/700), with separate title, body and metadata sizes, restrained tracking and tabular programme-time digits. TV keeps larger text. No font download occurs at runtime; licensing and pinned source hashes are in [FONT_ASSETS.md](docs/FONT_ASSETS.md).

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

One application-owned `PlaybackCoordinator` owns one native `Player` and one `VideoController`. A single video widget stays at the same tree position, with geometry changes for full-screen, TV overlay, wide split and compact stacked layouts. Browsing state, guide highlights and focused channels never invoke tuning. Native commands are serialized; stale channel URL resolutions are rejected. Stream interruptions retry only the same channel twice (1 and 2 seconds), then show Retry/Browse. Stop, account changes and shutdown cancel recovery. Audio mute/volume are independent of presentation. Background/OS picture-in-picture behavior is not promised.

- **Select/OK or Enter on a channel row explicitly tunes that channel.** Star buttons only change favorites. Channel/program search debounces input for 180 ms and matches all entered terms across channel name, category and resolved guide titles; stale query results are rejected. Guide/mapping refreshes retain the last results without a spinner or empty-list flash, then publish updated matches atomically. Only one worker runs at once, coalescing metadata changes; a failed background update keeps the last results. Changing the query clears the previous query's matches. Programs open details.
- TV: directional navigation, visible focus, last focused channel remembered per section, row focus nodes disposed with virtualized rows, scroll positions via page storage; Back closes browsing to full-screen first. D-pad focus has a distinct channel outline; Up/Down traverses virtual rows, Left returns to navigation, and selecting a navigation item enters its content. Empty sections keep navigation reachable. Search/account fields release focus with Up/Down; TV sliders use explicit minus/plus actions. Full-screen controls and the top-left channel label hide together after three seconds without activity. Select/Enter, another remote key or mouse movement reveals them; **Hide controls** also hides them immediately. A screen-reader action named **Show player controls** remains available. Holding a pointer/slider gesture keeps the controls visible, and button/slider keyboard activity resets the timer. Hidden controls return focus only to their player surface, preserving navigation/search/dialog focus elsewhere. From full-screen, Back returns to browsing until browsing has been dismissed to the root player; another Back at that root asks before stopping playback and exiting. Hardware focus restoration and root Back behavior remain unverified.
- Desktop: mouse hover/scroll and keyboard navigation; Escape closes the current presentation. Below 1100 logical pixels, the desktop player spans the browsing area above the channel list; it never floats over content. Double-click the video to enter full-screen and double-click again to return to the previous layout; the Full screen button also toggles. Outside full-screen, controls and the top-left channel label appear on player hover and hide when the pointer leaves; keyboard focus can also reveal controls. Playback controls expose Browse, Full screen, Add playing channel to lists, Mute/volume, Favorite, Player info and Stop with accessible names. **Player info** updates resolution, frame rate, codecs, reported video/audio bitrates, audio format, buffer and hardware-decoder information every two seconds. Unsupported values say **Not reported**; bitrates are reported estimates or stream metadata, not measured network throughput. Opening information never changes playback, and no stream URL or credentials are displayed.
- Restart restores the last Channels/Favorites/Guide section, account-scoped custom list, category and explicitly selected channel, with the selected row brought into view. Playback starts with **Resume channel**; optionally enable **Settings → Play last channel on launch**. This opt-in is off by default. A missing channel never falls back to tuning another one. Search text, dialogs and full-screen mode are transient. View changes are coalesced for 125 ms and flushed during graceful shutdown; a forced process kill in that short window can lose the last update.
- No hover previews/autotune, hidden scheduled recording, mandatory account for demos, or credentials in normal UI.

## Tests and CI

```sh
dart format --output=none --set-exit-if-changed lib test integration_test tool
flutter analyze
flutter test --coverage
flutter test integration_test/mock_flow_test.dart -d windows
flutter test integration_test/mock_flow_test.dart -d macos
flutter test integration_test/mock_flow_test.dart -d YOUR_ANDROID_TV_DEVICE --dart-define=TV=true
flutter test integration_test/tv_remote_test.dart -d YOUR_ANDROID_TV_DEVICE --dart-define=TV=true
python3 -m unittest discover -s tool -p 'test_*.py' -v
```

Run host-specific commands on the corresponding OS. Unit/widget fixtures are offline and synthetic. Tests cover resolver races, Stop cancellation, presentation side effects, bounded same-channel recovery, source precedence, gzip/size/entity rejection, DST, missing stops, overlaps, store recovery/migration, provider parsing/authentication/encoding, browsing input, video-widget lifetime and resizing. The passing headless account-flow test covers secure-store abstraction, URL import, guide search, offline cache, restart and deletion. The platform mock integration flow additionally exercises the UI and is written to cover setup → play → favorite/search/guide → file import/map → offline refresh → restart → account deletion. Fake-player tests prove application intent, **not** audio/video continuity.

Use a disposable installation/device/profile for platform integration tests. Flutter's Android test teardown uninstalls the app and clears its data; do not run those commands over an installation containing real account data. The dedicated credential-restart helper preserves the installation between its two phases.

CI defines formatting/analysis/unit checks, Android debug APK + compiled TV manifest inspection + API 36 Android TV x86-64 emulator integration, and Windows/macOS debug builds + mock integration. Each target runs separate native decoder checks using synthetic MP4 and rolling live HLS, plus credential persistence across two real processes. The current results are recorded in [VERIFICATION.md](docs/VERIFICATION.md). Both desktop packages also passed direct standalone launches and actual rendered UI captures. Windows failed its independent MP4/HLS native checks with audio-output errors and zero sound devices. These remain failing checks; no null audio sink substitutes for verification. See [NATIVE_VERIFICATION.md](docs/NATIVE_VERIFICATION.md).

## Architecture, dependencies and remaining gates

`lib/app` composes state/theme/layout; `core` provides domain models, bounded transport and storage; `features/accounts` adapts Xtream, `features/epg` parses/resolves guide sources, and `features/playback` isolates the native backend. Explicit `ChangeNotifier` state and injected provider/player/clock/vault/HTTP/store keep tests independent. See [architecture decisions](docs/DECISIONS.md).

`media_kit` / `media_kit_video` are MIT; their selected native libmpv/FFmpeg default builds use LGPL playback configurations. Settings → Open-source licenses contains the bundled SIL OFL 1.1 Lato notice, native notices and Flutter's package notices. The [native dependency review](docs/NATIVE_DEPENDENCIES.md) records resolved versions, upstream sources, build flags and inspected Windows binary hashes/license strings. Final release notice/source/relinking and codec review remains open. Intended media is non-DRM MPEG-TS/HLS with H.264/AAC; compiled decoder support does not guarantee DRM, hardware acceleration or every provider variant.

Remaining gates: Windows native playback on an audio-enabled host; visible video and audible continuity on every target; physical remote/input/accessibility/scaling; native log redaction and redirect/TLS behavior; real authorized provider and network-loss recovery; macOS persistent file grants and physical GPU rendering; representative device performance budgets and release packaging/signing. No physical target or authorized provider account was supplied. Provider artwork is loaded when available, with initials as fallback. Search scans a cached index in a worker; guide lookup uses a per-channel index. See the verification record for exact evidence and blockers.

## Synthetic performance check

```sh
dart run tool/benchmark.dart docs/benchmark-linux.json
```

This generates a redistributable XMLTV fixture in memory: 10,000 channels, 100,000 programs, 12,416,689 XML bytes. On the recorded Linux x86-64 development container (3 logical CPUs, Dart 3.10.4 JIT, no player), worker parsing took about 1.16 s, all-channel indexed lookup 21.6 ms, worker search-index creation 233 ms, and 20 search samples had a 4.4 ms median / 18.6 ms maximum. Peak process RSS was about 460 MiB. See [raw measurements](docs/benchmark-linux.json). These are observations, not target-device acceptance budgets; the benchmark does not measure native frame timing, audio gaps or TV memory pressure.
