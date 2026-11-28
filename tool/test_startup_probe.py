import pathlib
import unittest
from unittest import mock
from smoke_desktop_app import finish_probe, valid_report


class StartupProbeTests(unittest.TestCase):
    def test_only_a_populated_nonblack_screen_with_initialized_player_passes(self):
        good = dict(token='synthetic', status='ready', channels=48, volume=80,
                    width=800, height=600, colors=64, nonBlackRatio=.9)
        self.assertTrue(valid_report(good, 'synthetic'))
        for change in [dict(token='stale'), dict(status='failed'), dict(channels=0),
                       dict(volume=0), dict(width=0), dict(colors=1), dict(nonBlackRatio=0)]:
            self.assertFalse(valid_report({**good, **change}, 'synthetic'))

    def test_windows_probe_files_are_removed_only_after_process_exit_and_reader_close(self):
        events = []
        process, reader, capture = mock.Mock(), mock.Mock(), mock.Mock()
        process.poll.return_value = None
        process.terminate.side_effect = lambda: events.append('terminate')
        process.wait.side_effect = lambda **_: events.append('exit')
        reader.join.side_effect = lambda **_: events.append('reader')

        def unlink(**_):
            if 'exit' not in events:
                raise PermissionError('file still open by application')
            events.append('unlink')
        capture.unlink.side_effect = unlink
        finish_probe(process, reader, [capture])
        self.assertEqual(events, ['terminate', 'exit', 'reader', 'unlink'])
        capture.unlink.assert_called_once_with(missing_ok=True)

    def test_transient_cleanup_locks_are_bounded_and_do_not_hide_verified_readiness(self):
        process, reader = mock.Mock(), mock.Mock()
        process.poll.return_value = 0
        path = pathlib.Path('/synthetic-capture.json')
        with mock.patch.object(pathlib.Path, 'unlink', side_effect=[PermissionError(), None]) as unlink, \
                mock.patch('smoke_desktop_app.time.sleep') as wait:
            finish_probe(process, reader, [path])
            self.assertEqual(unlink.call_count, 2)
            wait.assert_called_once_with(.05)
        with mock.patch.object(pathlib.Path, 'unlink', side_effect=PermissionError('private path')) as unlink, \
                mock.patch('smoke_desktop_app.time.sleep'), mock.patch('builtins.print') as output:
            finish_probe(process, reader, [path])
            self.assertEqual(unlink.call_count, 5)
            output.assert_called_once_with('Temporary startup capture cleanup was deferred.')
        process.terminate.assert_not_called()


if __name__ == '__main__':
    unittest.main()
