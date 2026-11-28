#!/usr/bin/env python3
"""Verify OS-backed credentials across two real application processes."""
import shutil
import subprocess
import sys
import uuid
import os
import pathlib
import hashlib


def main():
    if len(sys.argv) != 2:
        raise SystemExit('Usage: python tool/run_secure_storage_check.py FLUTTER_DEVICE_ID')
    flutter = shutil.which('flutter')
    if flutter is None:
        raise SystemExit('Flutter 3.38.5 must be on PATH.')
    run = uuid.uuid4().hex
    device = sys.argv[1]
    target = device if device in ('macos', 'windows') else 'apk'
    # `flutter test` uninstalls Android apps on teardown. Rebuilding macOS apps
    # also changes ad-hoc identity. Drive the same prebuilt app without either.
    subprocess.run([
        flutter, 'build', target, '--debug',
        '--target=integration_test/secure_restart_test.dart',
        f'--dart-define=VAULT_RUN={run}',
    ], check=True)
    paths = {
        'macos': 'build/macos/Build/Products/Debug/cjn_iptv.app',
        'windows': 'build/windows/x64/runner/Debug/cjn_iptv.exe',
        'apk': 'build/app/outputs/flutter-apk/app-debug.apk',
    }
    binary = pathlib.Path(paths[target]).resolve(strict=True)
    checked_files = ([binary / 'Contents/MacOS/cjn_iptv', binary / 'Contents/_CodeSignature/CodeResources']
                     if target == 'macos' else [binary])
    original = [hashlib.sha256(path.read_bytes()).digest() for path in checked_files]
    for phase in ('write', 'verify'):
        print(f'Vault phase: {phase}; unchanged prebuilt application', flush=True)
        subprocess.run([
            flutter, 'drive', '-d', device, '--no-pub', '--no-keep-app-running',
            f'--use-application-binary={binary}',
            '--target=integration_test/secure_restart_test.dart',
            '--driver=integration_test/secure_restart_driver.dart',
            f'--dart-define=VAULT_RUN={run}',
        ], env={**os.environ, 'CJN_VAULT_PHASE': phase}, check=True)
        if [hashlib.sha256(path.read_bytes()).digest() for path in checked_files] != original:
            raise SystemExit('The restart check unexpectedly modified the built app.')


if __name__ == '__main__':
    main()
