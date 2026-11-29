"""Synthetic PE fixtures test packaging regressions; real launch runs on Windows."""
import pathlib
import struct
import tempfile
import unittest
from verify_windows_bundle import (
    BundleError, REQUIRED_CRT, pe_imports, verify_bundle, verify_runtime_locations,
)


def pe(imports=(), delay=(), machine=0x8664):
    # A real PE32+ header, one file-backed .rdata section and import descriptors.
    data = bytearray(0x2000)
    data[:2] = b'MZ'
    struct.pack_into('<I', data, 0x3c, 0x80)
    data[0x80:0x84] = b'PE\0\0'
    struct.pack_into('<HHIIIHH', data, 0x84, machine, 1, 0, 0, 0, 240, 0x2022)
    optional = 0x98
    struct.pack_into('<H', data, optional, 0x20b)
    struct.pack_into('<Q', data, optional + 24, 0x180000000)
    struct.pack_into('<I', data, optional + 60, 0x200)
    struct.pack_into('<I', data, optional + 108, 16)
    section = optional + 240
    data[section:section + 8] = b'.rdata\0\0'
    struct.pack_into('<IIII', data, section + 8, 0x1e00, 0x1000, 0x1e00, 0x200)
    name_offset = 0x1000
    for index, names, location, stride in [(1, imports, 0x200, 20), (13, delay, 0x600, 32)]:
        if not names:
            continue
        struct.pack_into('<II', data, optional + 112 + index * 8,
                         location - 0x200 + 0x1000, (len(names) + 1) * stride)
        for n, name in enumerate(names):
            encoded = name.encode('ascii') + b'\0'
            rva = name_offset - 0x200 + 0x1000
            if index == 1:
                struct.pack_into('<IIIII', data, location + n * stride, 0, 0, 0, rva, 0)
            else:
                struct.pack_into('<IIIIIIII', data, location + n * stride, 1, rva, 0, 0, 0, 0, 0, 0)
            data[name_offset:name_offset + len(encoded)] = encoded
            name_offset += len(encoded)
    return bytes(data)


def bundle(root):
    for name in REQUIRED_CRT:
        (root / name).write_bytes(pe(['KERNEL32.dll']))
    (root / 'cjn_iptv.exe').write_bytes(pe(['flutter_windows.dll', 'MSVCP140.dll',
                                         'VCRUNTIME140.dll', 'api-ms-win-crt-runtime-l1-1-0.dll']))
    (root / 'flutter_windows.dll').write_bytes(pe(['USER32.dll', 'UIAutomationCore.dll', 'VCRUNTIME140_1.dll']))
    for name in ['data/app.so', 'data/icudtl.dat', 'data/flutter_assets/AssetManifest.bin']:
        path = root / name
        path.parent.mkdir(parents=True, exist_ok=True)
        path.write_bytes(b'synthetic-data')


class WindowsBundleTests(unittest.TestCase):
    def test_valid_x64_release_bundle_reports_all_imports_and_runtime_hashes(self):
        with tempfile.TemporaryDirectory() as temp:
            root = pathlib.Path(temp)
            bundle(root)
            (root / 'libmpv-2.dll').write_bytes(pe(['AVICAP32.dll']))
            report = verify_bundle(root)
            self.assertEqual(report['architecture'], 'x64')
            self.assertEqual(set(report['runtimeFiles']), REQUIRED_CRT)
            self.assertEqual(len(report['nativeFiles']), 6)
            self.assertTrue(all(len(record['sha256']) == 64 for record in report['nativeFiles']))

    def test_rejects_debug_runtime_in_a_transitive_plugin_and_delay_import(self):
        with tempfile.TemporaryDirectory() as temp:
            root = pathlib.Path(temp)
            bundle(root)
            for normal, delayed in [(['MSVCP140D.dll'], []), ([], ['VCRUNTIME140D.dll']), (['ucrtbased.dll'], [])]:
                (root / 'plugin.dll').write_bytes(pe(normal, delayed))
                with self.assertRaisesRegex(BundleError, 'non-redistributable debug runtime'):
                    verify_bundle(root)

    def test_missing_runtime_or_dependency_cannot_fall_back_to_developer_machine(self):
        with tempfile.TemporaryDirectory() as temp:
            root = pathlib.Path(temp)
            bundle(root)
            (root / 'vcruntime140_1.dll').unlink()
            with self.assertRaisesRegex(BundleError, 'application-local runtime'):
                verify_bundle(root)
            bundle(root)
            for dependency in ['third_party_codec.dll', 'zlib.dll']:
                (root / 'plugin.dll').write_bytes(pe(delay=[dependency]))
                with self.assertRaisesRegex(BundleError, 'missing application-local dependency'):
                    verify_bundle(root)

    def test_android_only_java_bridge_must_not_introduce_an_unbundled_windows_jvm(self):
        with tempfile.TemporaryDirectory() as temp:
            root = pathlib.Path(temp)
            bundle(root)
            (root / 'dartjni.dll').write_bytes(pe(['jvm.dll']))
            with self.assertRaisesRegex(BundleError, 'missing application-local dependency jvm.dll'):
                verify_bundle(root)

    def test_truncated_invalid_and_wrong_architecture_native_files_are_rejected(self):
        for binary in [b'MZ', b'not-a-binary', pe()[:0x100], pe(machine=0x14c)]:
            with self.assertRaises(BundleError):
                pe_imports(binary)
        self.assertEqual(pe_imports(pe(['Kernel32.dll'], ['WINMM.dll']))[1], {'kernel32.dll', 'winmm.dll'})

    def test_actual_loader_must_use_app_local_retail_runtime_not_system32_or_debug(self):
        folder = r'C:\portable\CJN Live'
        good = [('MSVCP140.dll', folder + r'\msvcp140.dll'),
                ('vcruntime140.dll', folder + r'\vcruntime140.dll')]
        self.assertEqual(verify_runtime_locations(good, folder), ['msvcp140.dll', 'vcruntime140.dll'])
        for bad in [[], [('MSVCP140.dll', r'C:\Windows\System32\msvcp140.dll')],
                    [('MSVCP140D.dll', folder + r'\msvcp140d.dll')]]:
            with self.assertRaises(BundleError):
                verify_runtime_locations(bad, folder)

    def test_debug_dart_assets_and_bare_executable_are_not_distributable_packages(self):
        with tempfile.TemporaryDirectory() as temp:
            root = pathlib.Path(temp)
            (root / 'cjn_iptv.exe').write_bytes(pe())
            with self.assertRaisesRegex(BundleError, 'Missing Release bundle file'):
                verify_bundle(root)
            bundle(root)
            (root / 'data/flutter_assets/kernel_blob.bin').write_bytes(b'debug')
            with self.assertRaisesRegex(BundleError, 'Debug Dart kernel'):
                verify_bundle(root)


if __name__ == '__main__':
    unittest.main()
