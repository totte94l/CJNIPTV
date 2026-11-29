# Native dependency review — 2026-11-28

The lockfile resolves `media_kit` 1.2.6 and `media_kit_video` 2.0.1 (MIT). `media_kit_libs_video` 1.0.7 selects the following actual native packages. Review these independently of the Dart wrapper license.

| Target | Resolved package | Downloaded upstream build | Integrity checked by package |
| --- | --- | --- | --- |
| Android | media_kit_libs_android_video 1.3.8 | [v1.1.7](https://github.com/media-kit/libmpv-android-video-build/tree/v1.1.7), `default-{ABI}.jar` | Per-ABI MD5 |
| Windows | media_kit_libs_windows_video 1.0.11 | [2023-09-24](https://github.com/media-kit/libmpv-win32-video-build/releases/tag/2023-09-24), `mpv-dev-x86_64-20230924-git-652a1dd.7z` | MD5 `a832ef24b3a6ff97cd2560b5b9d04cd8` |
| macOS | media_kit_libs_macos_video 1.1.4 | [v0.6.0](https://github.com/media-kit/libmpv-darwin-build/tree/v0.6.0), `libmpv-xcframeworks_v0.6.0_macos-universal-video-default.tar.gz` | SHA-256 `84d2ad98e046e82c6dc34d8547d76c2afeaee89c0f53032773be8985c95536d6` |

Android's pinned package checks these MD5 values: arm64-v8a `83df25b61193af8fa815e373143ac9af`, armeabi-v7a `22e21526fefc0a2b8f17adbec9f57590`, x86_64 `6fa26bf0459b11f1c0b0dbc29e5b940d`, x86 `0d742b756dc9d1fcd84ea271d8b68f32`. MD5 is an upstream download consistency check, not a modern authenticity guarantee. HTTPS remains enabled; no local binary substitution or verification bypass was used.

## Evidence inspected

- Android tag v1.1.7 resolves to `fe8c3ac1a91c09aa6fb1deccbc833f1bafa54768`. Its default FFmpeg configuration disables GPL/nonfree and enables version3; mpv uses `-Dgpl=false`. Dependency definitions select FFmpeg 6.0 and mpv commit `78d43740f52db817d98bcf24fb30a76ab6fa13ff`.
- macOS tag v0.6.0 resolves to `4286f5557bdccc0747030e3c376ce5cd160a96a0`. `downloads.lock` specifies FFmpeg 6.0 and mpv 0.36.0; mpv disables GPL. The selected `video-default` FFmpeg flavor enables version3, with GPL/nonfree options commented out. The GPL encoder flavor is not selected.
- The actual Windows archive was downloaded, extracted and inspected without executing the DLL. MD5 matched the package. Its independently recorded SHA-256 is `dce982222d7a23e4a1c6f0fb6cc39f6e899a6714624b95ea49cff6558ee97572`. Embedded version is `mpv v0.36.0-403-g652a1dd907`, FFmpeg `n6.0`; its configuration includes `-Dgpl=false`, `--disable-gpl --disable-nonfree --enable-version3`. Embedded FFmpeg library license strings explicitly say **LGPL version 3 or later**. The build repository master inspected at `35a3be3cd7b8039ad1a75dd8bf7df08f80532418` also disables GPL; that later source tree alone would not establish the older archive's configuration.
- Windows also uses the package's pinned [ANGLE v1.0.1 archive](https://github.com/alexmercerind/flutter-windows-ANGLE-OpenGL-ES/releases/tag/v1.0.1). Its actual MD5 matched `e866f13e8d552348058afaafe869b1ed`; SHA-256 is `cc5911bb15d596fd5a2b362613ad35b7093b427117269a7359054a65746a5f9a`. Every extracted DLL's normal/delay imports was inspected. Its extra `zlib.dll` imports `ucrtbased.dll` and `vcruntime140d.dll`; it is unused by the five required ANGLE renderer/compiler/Vulkan DLLs. None of those five has zlib imports or ASCII/UTF-16 zlib DLL load names; the media-kit Windows adapter has no zlib loader. Windows packaging removes only that unused Debug DLL from the plugin's bundle list, retaining the required ANGLE components and full dependency audit. The archive's other unused Debug `libc++.dll` is already excluded by the upstream package. Rebuilding an older local Release directory requires `flutter clean` to remove stale bundled files before verification.

These are LGPL playback configurations, not evidence that all native components are MIT. Settings → Open-source licenses includes bundled mpv copyright, LGPL 2.1/3 and incorporated GPL 3 texts; Flutter supplies Dart package notices. Source/build locations accompany the native notices. The notices do not assign a license to the application's own code. Before distributing a release, complete a component-by-component notice/source/relinking review of the exact packaged artifacts and retain their build sources and patches. No release, store submission, signing or notarization was performed.

## Formats and rendering

The selected default build configurations explicitly include H.264/AAC decoding and MPEG-TS/HLS demuxing. This identifies compiled capabilities, not guaranteed support for every provider variant, DRM or hardware decoder. Final Android TV and macOS native CI checks decode generated H.264/AAC MP4 and rolling live HLS across all presentations, including toolbar Hide/Show. Live network-loss recovery and device audio/surface continuity remain separate checks. Windows native checks are blocked by its runner's missing sound device.

`media_kit_video` uses Flutter textures. Its macOS hardware path creates an OpenGL context and may terminate the process on a native context/render failure; it also exposes a software renderer. Windows uses native texture output, and Android a native surface. Moving the app's single texture subtree avoids deliberate decoder re-creation, but actual GPU/surface behavior must pass [native verification](NATIVE_VERIFICATION.md). No null audio sink or fake decoder is substituted in those tests.

## Permissions and credentials

Android declares Internet, Leanback launcher/banner and optional touchscreen. macOS keeps sandboxing, outbound network and user-selected read/write file access for imports and theme exports; debug additionally needs JIT/VM-service networking. Single-app login Keychain avoids unused provisioning-dependent sharing. Windows uses the secure-storage plugin's platform protection. Final CI tests a unique synthetic credential's write, process restart, read and delete on every target; all passed. Native log redaction, native redirect/TLS behavior, production-signed packaging and macOS security-scoped file bookmarks remain explicitly unverified.
