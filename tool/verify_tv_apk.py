#!/usr/bin/env python3
"""Inspect the compiled APK, rather than relying only on manifest source tests."""
import os
import pathlib
import shutil
import subprocess
import sys


def main():
    if len(sys.argv) != 2:
        raise SystemExit('Usage: python tool/verify_tv_apk.py APK')
    aapt = shutil.which('aapt')
    if aapt is None:
        sdk = os.environ.get('ANDROID_HOME') or os.environ.get('ANDROID_SDK_ROOT')
        candidates = sorted(pathlib.Path(sdk or '').glob('build-tools/*/aapt'))
        if candidates:
            aapt = str(candidates[-1])
    if aapt is None:
        raise SystemExit('Android SDK aapt is required.')
    badging = subprocess.check_output([aapt, 'dump', 'badging', sys.argv[1]], text=True)
    required = ["leanback-launchable-activity:",
        "uses-feature: name='android.software.leanback'",
        "uses-feature-not-required: name='android.hardware.touchscreen'",
        "uses-permission: name='android.permission.INTERNET'"]
    for entry in required:
        if entry not in badging:
            raise SystemExit(f'Compiled TV manifest is missing: {entry}')
    print('Verified compiled TV launcher, optional touchscreen, and network permission.')


if __name__ == '__main__':
    main()
