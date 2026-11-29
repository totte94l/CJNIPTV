"""SDK-independent tests of manifest/entitlement generation. Not platform builds."""
import pathlib
import plistlib
import tempfile
import unittest
import xml.etree.ElementTree as ET
from bootstrap import configure, parse_flutter_version, A


class BootstrapTests(unittest.TestCase):
    def test_version_metadata_survives_first_run_windows_bootstrap_output(self):
        output = 'Resolving dependencies...\r\nDownloading packages...\r\n{not-json}\r\n{"frameworkVersion":"3.38.5","engineRevision":"1527ae0ec5"}\r\n'
        self.assertEqual(parse_flutter_version(output)['frameworkVersion'], '3.38.5')
        with self.assertRaises(SystemExit):
            parse_flutter_version('No SDK metadata. {"unrelated": "3.38.5"}')

    def test_configuration_is_idempotent_and_preserves_native_entries(self):
        with tempfile.TemporaryDirectory() as temp:
            root = pathlib.Path(temp)
            manifest = root / 'android/app/src/main/AndroidManifest.xml'
            manifest.parent.mkdir(parents=True)
            manifest.write_text('''<manifest xmlns:android="http://schemas.android.com/apk/res/android">
<application android:name="${applicationName}"><activity android:name=".MainActivity">
<intent-filter><action android:name="android.intent.action.MAIN"/><category android:name="android.intent.category.LAUNCHER"/></intent-filter>
</activity></application></manifest>''')
            for mode in ['DebugProfile', 'Release']:
                path = root / f'macos/Runner/{mode}.entitlements'
                path.parent.mkdir(parents=True, exist_ok=True)
                path.write_bytes(plistlib.dumps({'com.apple.security.app-sandbox': True,
                    'com.apple.security.files.user-selected.read-only': True,
                    'keychain-access-groups': ['$(AppIdentifierPrefix)$(PRODUCT_BUNDLE_IDENTIFIER)']}))
            cmake = root / 'windows/CMakeLists.txt'
            cmake.parent.mkdir(parents=True)
            cmake.write_text('# Native entries must survive bootstrap.\ninclude(flutter/generated_plugins.cmake)\n')
            configure(root)
            configure(root)
            self.assertTrue(cmake.read_text().startswith('# Native entries must survive bootstrap.'))
            self.assertEqual(cmake.read_text().count('include("${CMAKE_CURRENT_SOURCE_DIR}/../tool/windows_runtime.cmake")'), 1)
            self.assertEqual(cmake.read_text().count('set(CMAKE_DISABLE_FIND_PACKAGE_JNI TRUE)'), 1)
            self.assertLess(cmake.read_text().index('CMAKE_DISABLE_FIND_PACKAGE_JNI'), cmake.read_text().index('include(flutter/generated_plugins.cmake)'))
            self.assertEqual(cmake.read_text().count('list(REMOVE_ITEM PLUGIN_BUNDLED_LIBRARIES "${CMAKE_BINARY_DIR}/ANGLE/zlib.dll")'), 1)
            self.assertGreater(cmake.read_text().index('list(REMOVE_ITEM PLUGIN_BUNDLED_LIBRARIES'), cmake.read_text().index('include(flutter/generated_plugins.cmake)'))
            doc = ET.parse(manifest).getroot()
            self.assertEqual(len(doc.findall('uses-permission')), 1)
            self.assertEqual(len(doc.findall('uses-feature')), 2)
            categories = doc.findall('application/activity/intent-filter/category')
            self.assertEqual(len(categories), 2)
            self.assertIn('android.intent.category.LEANBACK_LAUNCHER', [c.get(A + 'name') for c in categories])
            self.assertEqual(doc.find('application').get(A + 'name'), '${applicationName}')
            for mode in ['DebugProfile', 'Release']:
                data = plistlib.loads((root / f'macos/Runner/{mode}.entitlements').read_bytes())
                self.assertTrue(data['com.apple.security.app-sandbox'])
                self.assertTrue(data['com.apple.security.network.client'])
                self.assertTrue(data['com.apple.security.files.user-selected.read-write'])
                self.assertNotIn('com.apple.security.files.user-selected.read-only', data)
                self.assertNotIn('keychain-access-groups', data)


if __name__ == '__main__':
    unittest.main()
