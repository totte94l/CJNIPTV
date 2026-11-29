"""Readiness retries cannot hide test failures or act on a physical TV."""
import subprocess
import unittest
from wait_android_tv import wait_for_tv


class TvBootTests(unittest.TestCase):
    def setUp(self):
        self.now = 0
        self.calls = []

    def pause(self, seconds):
        self.now += seconds

    def wait(self, run):
        wait_for_tv('emulator-5554', 6, run=run,
                    clock=lambda: self.now, pause=self.pause)

    def result(self, args, code=0, stdout=''):
        self.calls.append(args[3:])
        return subprocess.CompletedProcess(args, code, stdout, '')

    def test_boot_flag_does_not_bypass_unready_remote_input(self):
        unlocks = 0

        def run(args, **kwargs):
            nonlocal unlocks
            if 'getprop' in args:
                return self.result(args, stdout='1\n')
            if 'input' in args:
                unlocks += 1
                return self.result(args, code=255 if unlocks == 1 else 0)
            return self.result(args)

        self.wait(run)
        self.assertEqual(unlocks, 2)
        self.assertEqual(sum('settings' in c for c in self.calls), 3)
        self.assertEqual(self.now, 2)

    def test_offline_device_and_command_timeout_are_bounded_before_input(self):
        attempts = 0

        def run(args, **kwargs):
            nonlocal attempts
            attempts += 1
            if attempts == 1:
                raise subprocess.TimeoutExpired(args, kwargs['timeout'])
            return self.result(args, code=1)

        with self.assertRaisesRegex(TimeoutError, 'no app tests ran'):
            self.wait(run)
        self.assertEqual(self.now, 6)
        self.assertFalse(any('input' in c for c in self.calls))

    def test_permanent_input_failure_is_not_reported_as_ready(self):
        def run(args, **kwargs):
            return self.result(args, stdout='1' if 'getprop' in args else '',
                               code=255 if 'input' in args else 0)

        with self.assertRaises(TimeoutError):
            self.wait(run)
        self.assertFalse(any('settings' in c for c in self.calls))

    def test_physical_device_is_rejected_before_any_command(self):
        with self.assertRaises(ValueError):
            wait_for_tv('physical-tv', run=lambda *a, **k: self.fail('Must not run adb'))

    def test_dead_emulator_fails_immediately_without_waiting_out_the_boot_deadline(self):
        with self.assertRaisesRegex(RuntimeError, 'exited before input readiness'):
            wait_for_tv('emulator-5554', process_running=lambda: False,
                        run=lambda *a, **k: self.fail('Dead emulator must not run adb'))


if __name__ == '__main__':
    unittest.main()
