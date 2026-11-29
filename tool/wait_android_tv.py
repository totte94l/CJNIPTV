#!/usr/bin/env python3
"""Wait for a CI TV emulator's framework/input services, not just its boot flag.

API 36 can report sys.boot_completed=1 while `input keyevent` still exits 255.
Retry only this pre-test readiness stage; application/test failures never retry.
"""
import argparse
import os
import re
import shutil
import subprocess
import time


def wait_for_tv(serial, timeout=600, *, adb='adb', run=subprocess.run,
                clock=time.monotonic, pause=time.sleep, process_running=None):
    if not re.fullmatch(r'emulator-\d+', serial) or timeout <= 0:
        raise ValueError('A CI emulator serial and positive timeout are required.')
    deadline = clock() + timeout
    commands = [
        ['shell', 'input', 'keyevent', '82'],
        *[['shell', 'settings', 'put', 'global', key, '0.0'] for key in (
            'window_animation_scale', 'transition_animation_scale', 'animator_duration_scale')],
    ]

    def execute(args):
        return run([adb, '-s', serial, *args], capture_output=True, text=True,
                   timeout=min(10, max(.1, deadline - clock())))

    while clock() < deadline:
        if process_running is not None and not process_running():
            raise RuntimeError('The CI TV emulator exited before input readiness; no app tests ran.')
        try:
            boot = execute(['shell', 'getprop', 'sys.boot_completed'])
            if boot.returncode == 0 and boot.stdout.strip() == '1':
                if all(execute(command).returncode == 0 for command in commands):
                    print('Android TV boot, remote input and animation settings are ready.')
                    return
        except subprocess.TimeoutExpired:
            pass
        pause(min(2, max(0, deadline - clock())))
    raise TimeoutError('Android TV input/framework services did not become ready before the deadline; no app tests ran.')


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('serial')
    parser.add_argument('--timeout', type=float, default=600)
    parser.add_argument('--emulator-pid', type=int)
    args = parser.parse_args()
    adb = shutil.which('adb')
    if not adb:
        raise SystemExit('Android SDK platform-tools/adb is required.')

    def process_running():
        if args.emulator_pid is None:
            return True
        if args.emulator_pid <= 0:
            raise ValueError('A positive emulator process ID is required.')
        try:
            os.kill(args.emulator_pid, 0)
            return True
        except ProcessLookupError:
            return False

    try:
        wait_for_tv(args.serial, args.timeout, adb=adb, process_running=process_running)
    except (ValueError, TimeoutError, RuntimeError) as error:
        raise SystemExit(str(error)) from None


if __name__ == '__main__':
    main()
