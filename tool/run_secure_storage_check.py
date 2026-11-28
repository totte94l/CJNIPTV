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
    if sys.argv[1] == 'macos':
        # Rebuilding between phases changes the ad-hoc code requirement and can
        # trigger a Keychain authorization prompt. A restart uses the same bits.
        subprocess.run([
            flutter, 'build', 'macos', '--debug',
            '--target=integration_test/secure_restart_test.dart',
            f'--dart-define=VAULT_RUN={run}',
        ], check=True)
        bundle = pathlib.Path('build/macos/Build/Products/Debug/cjn_iptv.app').resolve(strict=True)
        signed_files = [bundle / 'Contents/MacOS/cjn_iptv', bundle / 'Contents/_CodeSignature/CodeResources']
        original = [hashlib.sha256(path.read_bytes()).digest() for path in signed_files]
        for phase in ('write', 'verify'):
            subprocess.run([
                flutter, 'drive', '-d', 'macos', '--no-pub',
                f'--use-application-binary={bundle}',
                '--target=integration_test/secure_restart_test.dart',
                '--driver=integration_test/secure_restart_driver.dart',
                f'--dart-define=VAULT_RUN={run}',
            ], env={**os.environ, 'CJN_VAULT_PHASE': phase}, check=True)
            if [hashlib.sha256(path.read_bytes()).digest() for path in signed_files] != original:
                raise SystemExit('The restart check unexpectedly modified the signed app.')
        return
    for phase in ('write', 'verify'):
        subprocess.run([
            flutter, 'test', 'integration_test/secure_restart_test.dart',
            '-d', sys.argv[1], f'--dart-define=VAULT_PHASE={phase}',
            f'--dart-define=VAULT_RUN={run}',
        ], check=True)


if __name__ == '__main__':
    main()
