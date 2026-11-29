#!/usr/bin/env python3
"""Generate standard runners with the pinned SDK, then apply reviewed TV/security setup.

Only absent platform directories are copied. Existing native work is preserved.
"""
import pathlib
import plistlib
import json
import re
import shutil
import subprocess
import tempfile
import xml.etree.ElementTree as ET

ROOT = pathlib.Path(__file__).resolve().parents[1]
SDK = '3.38.5'
ANDROID = 'http://schemas.android.com/apk/res/android'
ET.register_namespace('android', ANDROID)
A = '{' + ANDROID + '}'


def parse_flutter_version(output):
    # A fresh SDK can print pub/tool bootstrap progress before --machine JSON,
    # particularly when flutter.bat first builds the tool on Windows.
    decoder = json.JSONDecoder()
    for match in re.finditer(r'\{', output):
        try:
            value, _ = decoder.raw_decode(output, match.start())
        except json.JSONDecodeError:
            continue
        if isinstance(value, dict) and isinstance(value.get('frameworkVersion'), str):
            return value
    raise SystemExit('Flutter did not return version metadata. Run flutter --version and retry.')


def configure(root):
    manifest = root / 'android/app/src/main/AndroidManifest.xml'
    tree = ET.parse(manifest)
    document = tree.getroot()
    for name, required in [('android.software.leanback', 'true'), ('android.hardware.touchscreen', 'false')]:
        if not any(e.get(A + 'name') == name for e in document.findall('uses-feature')):
            ET.SubElement(document, 'uses-feature', {A + 'name': name, A + 'required': required})
    if not any(e.get(A + 'name') == 'android.permission.INTERNET' for e in document.findall('uses-permission')):
        ET.SubElement(document, 'uses-permission', {A + 'name': 'android.permission.INTERNET'})
    app = document.find('application')
    app.set(A + 'label', 'CJN Live')
    app.set(A + 'allowBackup', 'false')
    app.set(A + 'banner', '@drawable/tv_banner')
    # Android must permit HTTP at OS level; Dart requires explicit account/source consent.
    app.set(A + 'usesCleartextTraffic', 'true')
    activity = app.find('activity')
    activity.set(A + 'screenOrientation', 'landscape')
    intent = activity.find('intent-filter')
    if not any(e.get(A + 'name') == 'android.intent.category.LEANBACK_LAUNCHER' for e in intent.findall('category')):
        ET.SubElement(intent, 'category', {A + 'name': 'android.intent.category.LEANBACK_LAUNCHER'})
    ET.indent(tree, space='    ')
    tree.write(manifest, encoding='utf-8', xml_declaration=True)
    drawable = manifest.parent / 'res/drawable'
    drawable.mkdir(parents=True, exist_ok=True)
    (drawable / 'tv_banner.xml').write_text('''<vector xmlns:android="http://schemas.android.com/apk/res/android" android:width="320dp" android:height="180dp" android:viewportWidth="320" android:viewportHeight="180">
<path android:fillColor="#101824" android:pathData="M0,0h320v180h-320z"/>
<path android:fillColor="#b6f2d6" android:pathData="M132,52L198,90L132,128z"/>
</vector>''')
    for name in ['DebugProfile', 'Release']:
        path = root / f'macos/Runner/{name}.entitlements'
        data = plistlib.loads(path.read_bytes())
        data['com.apple.security.network.client'] = True
        # Theme export writes only to the file selected in the native save dialog.
        data.pop('com.apple.security.files.user-selected.read-only', None)
        data['com.apple.security.files.user-selected.read-write'] = True
        # Vault uses the documented single-app macOS Keychain mode. Sharing
        # groups require provisioning and are unnecessary for this application.
        if data.get('keychain-access-groups') in ([], ['$(AppIdentifierPrefix)$(PRODUCT_BUNDLE_IDENTIFIER)']):
            data.pop('keychain-access-groups', None)
        path.write_bytes(plistlib.dumps(data))
    replacements = {
        'windows/runner/main.cpp': [('window.Create(L"cjn_iptv",', 'window.Create(L"CJN Live",')],
        'windows/runner/Runner.rc': [('"FileDescription", "cjn_iptv"', '"FileDescription", "CJN Live"'),
                                     ('"ProductName", "cjn_iptv"', '"ProductName", "CJN Live"')],
        'macos/Runner/Configs/AppInfo.xcconfig': [('PRODUCT_NAME = CJN Live', 'PRODUCT_NAME = cjn_iptv')],
    }
    for relative, changes in replacements.items():
        path = root / relative
        if path.exists():
            text = path.read_text(encoding='utf-8')
            for before, after in changes:
                text = text.replace(before, after)
            path.write_text(text, encoding='utf-8')
    # Bootstrap must retain portable Windows runtime packaging even when the
    # standard runner is regenerated. The template is owned outside windows/.
    windows_cmake = root / 'windows/CMakeLists.txt'
    if windows_cmake.exists():
        text = windows_cmake.read_text(encoding='utf-8')
        plugin_include = 'include(flutter/generated_plugins.cmake)'
        jni_disabled = 'set(CMAKE_DISABLE_FIND_PACKAGE_JNI TRUE)'
        if jni_disabled not in text and plugin_include in text:
            text = text.replace(plugin_include, jni_disabled + '\nset(JNI_FOUND FALSE)\n' + plugin_include)
        angle_cleanup = 'list(REMOVE_ITEM PLUGIN_BUNDLED_LIBRARIES "${CMAKE_BINARY_DIR}/ANGLE/zlib.dll")'
        if angle_cleanup not in text and plugin_include in text:
            text = text.replace(plugin_include, plugin_include + '\n' + angle_cleanup)
        runtime_include = 'include("${CMAKE_CURRENT_SOURCE_DIR}/../tool/windows_runtime.cmake")'
        if runtime_include not in text:
            text = text.rstrip() + '\n\n' + runtime_include + '\n'
        windows_cmake.write_text(text, encoding='utf-8')
    # Keep the generated bundle/executable names consistent with Xcode's scheme
    # and test host, while giving the application a friendly display name.
    info = root / 'macos/Runner/Info.plist'
    if info.exists():
        data = plistlib.loads(info.read_bytes())
        data['CFBundleName'] = 'CJN Live'
        data['CFBundleDisplayName'] = 'CJN Live'
        info.write_bytes(plistlib.dumps(data))


def main():
    flutter = shutil.which('flutter')
    if flutter is None:
        raise SystemExit(f'Flutter {SDK} is required on PATH; native generation is blocked.')
    version = parse_flutter_version(subprocess.check_output(
        [flutter, '--version', '--machine'], text=True, encoding='utf-8', errors='replace'))
    if version['frameworkVersion'] != SDK:
        raise SystemExit(f'Use Flutter {SDK}; found {version["frameworkVersion"]}')
    if any(not (ROOT / platform).exists() for platform in ['android', 'windows', 'macos']):
        with tempfile.TemporaryDirectory(prefix='cjn-runners-') as temp:
            generated = pathlib.Path(temp) / 'app'
            subprocess.run([flutter, 'create', '--no-pub', '--platforms=android,windows,macos',
                '--org', 'dev.cjn', '--project-name', 'cjn_iptv', str(generated)], check=True)
            for platform in ['android', 'windows', 'macos']:
                if not (ROOT / platform).exists():
                    shutil.copytree(generated / platform, ROOT / platform)
    configure(ROOT)
    print('Native runners configured. Run flutter pub get next.')


if __name__ == '__main__':
    main()
