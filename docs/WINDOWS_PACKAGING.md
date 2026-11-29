# Portable Windows package

The Windows 11 report showed `MSVCP140D.dll` missing. The `D` suffix identifies the developer runtime: publishing a Debug runner was a packaging error. A successful launch on a Visual Studio-equipped CI host did not establish portability. Installing the ordinary Visual C++ Redistributable does not supply that Debug DLL. Use the replacement **windows-release-x64** package; previous Windows Debug links are withdrawn.

The portable bundle includes the executable, Flutter/plugins/media DLLs, the complete `data` directory and app-local **Release** Microsoft C++ redistributables. `tool/windows_runtime.cmake` uses CMake's compiler-aware `InstallRequiredSystemLibraries`, explicitly excluding Debug and OS Universal CRT copies. The Android path-provider dependency also brings an optional JNI bridge. Windows explicitly disables finding JNI/JVM, so a JDK installed on the build host cannot add an unused `dartjni.dll`/`jvm.dll` dependency to this app. Java is not required. Windows 10/11 provide OS components; x64 binaries require x64 Windows or supported OS emulation. The package is unsigned, with no installer/store publication.

Build on Windows with the pinned Flutter SDK, Visual Studio C++ workload and the root README prerequisites:

```powershell
python tool/bootstrap.py
flutter clean
flutter pub get
flutter build windows --release
python tool/verify_windows_bundle.py build/windows/x64/runner/Release --output build/windows/x64/runner/Release/WINDOWS-PACKAGE.json
```

Distribute the entire `Release` directory. Users extract the whole ZIP and start `cjn_iptv.exe`; Visual Studio and a separate C++ runtime install are unnecessary for this app-local package. `WINDOWS-README.txt` accompanies it. The dependency manifest records each native file's SHA-256 and imports. C++ redistributables retain Microsoft's license terms; their permitted deployment source is the compiler's Redist folder.

The pinned ANGLE package includes an unused Debug `zlib.dll`. Its imports were inspected alongside every renderer DLL; none of the shipped renderer DLLs depends on it. Windows removes that exact unused file from the upstream bundle list, retaining EGL/GLES/Vulkan/compiler components. See [the native dependency review](NATIVE_DEPENDENCIES.md) for archive hashes and evidence. The verifier still rejects Debug CRTs in any shipped file, and fails if a required dependency is removed. Extract downloads into a new folder; do not merge an old Debug runner into the Release package.

For exact-package CI launch evidence, build the explicit diagnostic variant and run it on a disposable demo profile:

```powershell
flutter build windows --release --dart-define=CJN_PACKAGE_PROBE=true --target=lib/main.dart
python tool/verify_windows_bundle.py build/windows/x64/runner/Release --output build/windows/x64/runner/Release/WINDOWS-PACKAGE.json
python tool/smoke_desktop_app.py windows build/windows/x64/runner/Release/cjn_iptv.exe --output C:/Temp/cjn-release-proof
```

The verifier uses no Visual Studio executables and parses every shipped EXE/DLL's ordinary and delay-load import tables. It rejects wrong architecture, Debug CRTs, missing app-local dependencies/runtime files, missing AOT/data assets and ambiguous DLLs. OS DLL/API-set contracts are handled separately from redistributables. The launch check copies the exact bundle to a fresh directory and checks real process-module paths: C++ runtime DLLs must load from that directory, not System32/Visual Studio. Reports contain only safe basenames/hashes. `windows-package.json` and the startup image/metadata are uploaded as proof. This does not substitute for testing the complete app on a clean physical Windows 11 computer.

`UIAutomationCore.dll`, imported by Flutter's accessibility implementation, is a Windows OS component, documented in [Microsoft's UI Automation overview](https://learn.microsoft.com/en-us/windows/win32/winauto/uiauto-uiautomationoverview). Libmpv also imports the OS's `Avicap32.dll`, documented in [Microsoft's Video for Windows API requirements](https://learn.microsoft.com/en-us/windows/win32/api/vfw/nf-vfw-capcreatecapturewindowa). Both are classified explicitly as OS dependencies; they must not be copied from the build host. Unknown third-party DLLs still fail the audit. The actual pinned libmpv DLL's complete imports were also parsed locally to check this distinction.

The diagnostic build captures only with a valid per-launch environment token and the unchanged demo-only data guard. Account/source/favorite/list/mapping/custom-theme/remembered-channel data refuse screenshots. Ordinary release builds without the compile flag and all normal launches capture nothing. The test process is closed before temporary capture cleanup.

Native playback remains independently checked with the synthetic MP4/live-HLS scenarios in [NATIVE_VERIFICATION.md](NATIVE_VERIFICATION.md). A host with zero audio endpoints cannot complete audible/native audio verification; that does not excuse a missing-DLL launch failure, and its native failures remain visible.

Primary guidance consulted:

- [Flutter: building/distributing Windows apps](https://docs.flutter.dev/platform-integration/windows/building) — app-local Release DLL/data packaging.
- [Microsoft: debug executable deployment](https://learn.microsoft.com/en-us/cpp/windows/preparing-a-test-machine-to-run-a-debug-executable?view=msvc-170) — Debug runtimes are not redistributable.
- [CMake: InstallRequiredSystemLibraries](https://cmake.org/cmake/help/latest/module/InstallRequiredSystemLibraries.html) — compiler runtime discovery and explicit Debug exclusions.
