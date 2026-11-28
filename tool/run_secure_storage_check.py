#!/usr/bin/env python3
"""Verify OS-backed credentials across two real application processes."""
import shutil
import subprocess
import sys
import uuid


def main():
    if len(sys.argv) != 2:
        raise SystemExit('Usage: python tool/run_secure_storage_check.py FLUTTER_DEVICE_ID')
    flutter = shutil.which('flutter')
    if flutter is None:
        raise SystemExit('Flutter 3.38.5 must be on PATH.')
    run = uuid.uuid4().hex
    for phase in ('write', 'verify'):
        subprocess.run([
            flutter, 'test', 'integration_test/secure_restart_test.dart',
            '-d', sys.argv[1], f'--dart-define=VAULT_PHASE={phase}',
            f'--dart-define=VAULT_RUN={run}',
        ], check=True)


if __name__ == '__main__':
    main()
