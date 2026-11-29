# Implementation decisions

## Paint before awaiting native initialization

The first packaged desktop build exposed a cold-start deadlock missed by component tests: media_kit_video 2.0.1 marks the player as video-attached, then waits for a post-frame callback; media_kit 1.2.6 `setVolume` waits for that attached controller. Awaiting initial volume before `runApp` prevented either future from completing. ApplicationStartup now paints loading immediately, mounts the actual application/video, and only then awaits native commands. Startup has a deadline, redacted Retry state and ownership/disposal for failed or late sessions. Regression tests exercise the first-frame dependency and retry races.

CI additionally launches the exact packaged desktop binary directly, without Flutter test/driver or warm test frames. An opt-in debug-only probe captures the rendered demo UI and validates populated channels, initialized volume and non-black pixels. It refuses capture with account/source/favorite/mapping data and is inactive for ordinary launches and all release builds. Product desktop artifacts require this check to pass. Component-native playback tests remain separate and cannot establish standalone startup.

## One owner, one surface

The application lifetime owns PlaybackCoordinator → NativePlayer → media_kit Player/VideoController. Linked guide strip controllers share horizontal time position while rows remain virtualized. The shell keeps the video subtree as the first Stack child and changes its positioned rectangle. No route/card/guide widget allocates or disposes a decoder. Presentation state has no player commands. Generation counters guard stream lookups and serialized native commands ensure the latest requested tune/Stop ultimately wins. Player signals are accepted only for the active generation; native event provenance still depends on backend ordering. Unit tests exercise resolver races; device checks must establish native continuity.

media_kit was selected after reviewing its primary README and versioned package sources: Android/macOS/Windows video/audio and persistent texture rendering are documented, the Dart wrapper is MIT, native libmpv/FFmpeg binaries are provided by platform packages. Rendering behavior and exact native licenses remain release gates. This selection is provisional until target validation; it is not evidence of platform support. No alternate backend is added prematurely.

macOS hosted-runner logs established a fatal nil OpenGL pixel format in media_kit_video. The runner now probes the same pixel-format/context requirements before player construction; unavailable hardware chooses that library's actual software texture renderer. Hardware-capable Macs retain the hardware path. The capability is based on the real host, independent of widget tests' platform overrides. No second player, null audio sink or mock decoder is introduced. See [native dependency evidence](NATIVE_DEPENDENCIES.md) for resolved LGPL builds, source links and notices.

## Explicit ChangeNotifier state

AppState owns catalog/guide/preferences/navigation, and PlaybackCoordinator owns playback independently. Provider, player, clock, transport, vault and persistent store are injected. Flutter's built-in listeners keep dependency count small. Widgets receive domain objects and invoke explicit operations. Presentation is a layout choice, not a navigation side effect. Channel-row activation is explicitly documented as Watch; guide cards open details.

## Recoverable structured storage

Versioned JSON in application support storage is appropriate for the initial slice, avoids a database/native migration dependency, and supports atomic snapshots with a previous copy. Writes are serialized. Schemas 0/1 migrate to 2 without renaming their existing keys (v2 adds account-scoped curated lists); future unknown schemas fail without being overwritten. Credentials and complete private source locations are exclusively in platform-backed secure storage. JSON snapshot size, indexing and migration to a database should be driven by measured provider-scale performance, not claimed adequate without evidence.

## Bounded guide ingestion

Common UTC Program models unify provider and external data. XML/gzip imports run in an isolate that can be killed on deadline. Input/expansion/row/horizon bounds control resource usage; a bounded DOM is chosen for simplicity. DTD/entity declarations are rejected before parsing. New data is persisted before replacing the active external guide. Explicit mapping wins even if invalid (surfaced for repair); fallback never overrides a user's choice. Name normalization produces suggestions, never hidden assignments. Timestamp offsets are mandatory rather than guessed. Missing ends, collisions, overlaps and gaps have deterministic rules documented in README and fixtures.

## Native runners

The initial repository contains no runner projects. A pinned Flutter generator plus an idempotent Python configuration step establishes Android TV manifest and macOS network/file/keychain permissions. Existing native directories are never replaced. Generation succeeded using a pinned Cirrus Labs Flutter container from the permitted registry; generated runners and the actual pub lockfile must be reviewed alongside native build results. CI repeats this setup to expose configuration failures rather than skipping platform jobs. Debug artifacts are not distribution packages; signing/notarization is separate.

## Indexed guide and worker search

GuideData builds an immutable channel index during import/restoration, so a row resolves one channel's programs rather than filtering every program in a source. Cached guide restoration and JSON encoding/decoding run off the UI isolate. Search creates a cached text index in a worker, debounces input for 180 ms, matches all terms across channel/category/resolved titles, and rejects results if query/data generation changed. Source/mapping/catalog refresh invalidates the index. The synthetic benchmark records development timings and memory; it is not proof of frame/audio continuity or a target hardware budget.

## Single-app macOS Keychain

The app does not share secrets with other applications. The pinned flutter_secure_storage 11.2.0 [primary documentation](https://pub.dev/packages/flutter_secure_storage/versions/11.2.0) explains that Keychain Sharing requires provisioning and documents `MacOsOptions(usesDataProtectionKeychain: false)` for apps without sharing. Vault uses that OS login Keychain mode with the service `dev.cjn.live.credentials`, and removes only the default unused sharing entitlement. The app sandbox and network/file restrictions remain enabled; no plaintext fallback is introduced. Real native API round-trip/deletion is tested separately from MemoryVault; signed distribution and cross-process persistence remain hardware/signing verification gates.

## Large catalogues and optional metadata (0.1.2)

Channel/guide rows use one explicitly owned scroll controller and fixed extents, including an equal-height empty guide area. Guide arrival and long names cannot change row geometry during thumb dragging. Flutter owns each virtual row's focus node; only the last focused identifier is retained. Category names are cached per catalogue snapshot, and favorites are materialized once per filter pass.

Provider guide workers publish partial metadata on a throttled UI update, prioritize visible/current channels and expose per-channel state. Guide failures retain prior data; search indexing is refreshed in batches. Artwork URLs remain transient because provider URL paths/queries may be credentials. Artwork requests, sizes and memory are bounded. Native diagnostics read a whitelist of decoder properties through an optional port, separate from playback commands; missing metrics remain explicitly unknown.

## Semantic, data-only themes (0.1.3)

`ThemeDefinition` owns validated immutable colors, brightness and corner radius. A shared Material ThemeData adapter and ThemeTokens extension cover standard/custom UI; widget-local app colors are replaced by semantic roles. Six contrast-checked presets ship, including light and high-contrast palettes. Portable version-1 JSON is limited to 64 KiB with strict fields, opaque colors, bounded names/radius and no executable/network content. Appearance preferences carry their own version inside the additive schema-2 settings field. Custom themes have local generated IDs; imports preview before applying and cannot overwrite presets. Up to 32 custom themes can be saved.

A separate ThemeController handles persistence with rollback and a save guard, without provider/playback dependencies. MaterialApp rebuilds at the same identity with zero-duration theme changes; LiveShell, focus, scroll and the permanent video subtree remain mounted. Media chrome retains a readable dark/white palette over arbitrary video. Editor previews are scoped Theme widgets without a player, and invalid drafts cannot replace the active theme. Mock and native tests verify ownership separately.


## Remembered browsing and guide freshness (0.1.4)

A per-account `view:<account>` record stores browsing section, category, list and the explicitly selected channel ID. It never contains stream URLs or search text. Saved selection is separate from active playback. A visible Resume action is the default; optional persistent autoplay is an explicit setting, suppressed by the diagnostic startup probe. Missing IDs never select another channel. Short batched writes avoid serializing a large guide on every keypress; graceful shutdown flushes the latest snapshot.

Successful provider requests store per-channel success/attempt timestamps beside existing cached programmes. Empty results are cacheable. A 15-second batched checkpoint persists partial progress without waiting for a large catalogue to finish; shutdown cancels metadata work before flushing the final snapshot. Global provider cadence defaults to six hours, with manual mode and forced/per-channel actions; external XMLTV keeps its independent per-source cadence. Failures preserve programmes and back off for 15 minutes. A separate curated queue prevents ordinary visible-row promotion from overtaking pending custom-list/current/favorite requests. Epoch guards reject completions from removed accounts. These are metadata operations with no player dependency beyond reading the playing ID.

The mini-player was explicitly removed by the user on 2026-11-29, overriding its original contract requirement. Compact desktop windows stack a larger video above browsing, while the same permanent video subtree/coordinator remains mounted. List membership is editable from the player and each row through a transactional save. Artwork uses ResizeImagePolicy.fit because exact width+height decoding distorted source proportions before BoxFit.contain could act. Bundled OFL Lato weights give all targets the same typography without runtime font requests.


## Activity-driven player chrome and stable search (0.1.5)

PlayerChrome owns visibility, a three-second idle timer and input/focus tracking separately from the player. The video remains its permanent first child; only the toolbar/header appear and disappear. Non-fullscreen desktop mouse hover includes the toolbar area, and keyboard focus provides an alternative. Fullscreen activity resets the timer, including keys consumed by descendant controls; pointer holds pin visibility until release/cancel. Hiding transfers focus only from removed controls back to their player surface, and a semantic reveal action remains available.

Search separates user-query generations from metadata revisions. A new query debounces and rejects prior-query completions; metadata updates keep published matches and the mounted list while rebuilding in one worker. Changes arriving during work coalesce into one follow-up, and a stale index cannot overwrite the current revision. Failures retain existing results. This removes the two-second empty-list/spinner loop previously triggered by guide batches without stopping programme-title matches from updating.


## Portable Windows runtime and TV input boundaries (0.1.6)

A user machine exposed the invalid portability assumption in publishing a Debug runner: MSVCP140D.dll was supplied by Visual Studio on CI, but is not redistributable. Windows product packaging now uses Release, with compiler Redist DLLs copied app-locally through InstallRequiredSystemLibraries (never Debug_NonRedist/System32). A standard-library PE audit scans all shipped EXE/DLL normal/delay imports, rejects Debug CRTs/wrong architecture/missing dependencies and records hashes. Cold launch additionally inspects the actual loader paths, so installed developer runtimes cannot supply missing C++ libraries silently. The release package's explicitly compiled probe needs the same nonce and demo-only guard as the debug probe; ordinary release builds keep it disabled.

Android TV focus scopes delegate edges to their parent, and an overlay-disabled video surface cannot receive focus. Mounted TV rows own bounded focus nodes; explicit Up/Down first scrolls then focuses the target, Left escapes to navigation, and only OK activates. A foreground outline distinguishes focus from playback. TV Up/Down overrides editable-text cursor handling to allow leaving forms; explicit value buttons avoid sliders consuming every D-pad direction. Dialog text controllers are disposed by their widget owner after the reverse transition, preventing input crashes after Back.
