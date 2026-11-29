CJN Live - Windows x64 portable build

Extract the entire ZIP into one folder, then run cjn_iptv.exe.
Keep every DLL and the data folder beside the executable. Visual Studio,
Flutter and a separate C++ runtime installation are not required for this build.

This package uses the Release build configuration. It includes Microsoft
Visual C++ redistributable runtime DLLs from the build compiler's Redist folder.
It must never include or depend on the non-redistributable Debug runtime
(MSVCP140D.dll, VCRUNTIME140D.dll or ucrtbased.dll).

WINDOWS-PACKAGE.json records the native files, SHA-256 hashes and dependencies
verified during packaging. Windows 10/11 supply OS DLLs and the Universal CRT.
The package is unsigned; distribution signing and an installer are separate.

Microsoft runtime components are copyright Microsoft Corporation and remain
subject to Microsoft's license terms. Application-local deployment guidance:
https://docs.flutter.dev/platform-integration/windows/building
https://learn.microsoft.com/en-us/cpp/windows/redistributing-visual-cpp-files

Other third-party notices are available in Settings > Open-source licenses.
