#!/usr/bin/env python3
"""Run real decoder checks with a synthetic fixture; no provider account required."""
import http.server
import pathlib
import re
import shutil
import subprocess
import sys
import threading


def fixture_handler(media):
    class FixtureHandler(http.server.BaseHTTPRequestHandler):
        def send_fixture_headers(self):
            if self.path != '/fixture.mp4':
                self.send_error(404)
                return None
            total = media.stat().st_size
            start, end, status = 0, total - 1, 200
            requested = self.headers.get('Range')
            if requested:
                match = re.fullmatch(r'bytes=(\d*)-(\d*)', requested)
                if not match or not any(match.groups()):
                    self.send_error(416)
                    return None
                first, last = match.groups()
                if first:
                    start = int(first)
                    end = min(int(last), end) if last else end
                else:
                    start = max(0, total - int(last))
                if start > end or start >= total:
                    self.send_error(416)
                    return None
                status = 206
            self.send_response(status)
            self.send_header('Content-Type', 'video/mp4')
            self.send_header('Accept-Ranges', 'bytes')
            self.send_header('Content-Length', str(end - start + 1))
            if status == 206:
                self.send_header('Content-Range', f'bytes {start}-{end}/{total}')
            self.end_headers()
            return start, end - start + 1

        def do_HEAD(self):
            self.send_fixture_headers()

        def do_GET(self):
            selected = self.send_fixture_headers()
            if selected is None:
                return
            start, remaining = selected
            try:
                with media.open('rb') as source:
                    source.seek(start)
                    while remaining:
                        chunk = source.read(min(65536, remaining))
                        if not chunk:
                            break
                        self.wfile.write(chunk)
                        remaining -= len(chunk)
            except (BrokenPipeError, ConnectionResetError):
                pass  # A player may cancel a read or close after the test.

        def log_message(self, *_):
            pass
    return FixtureHandler


def main():
    if len(sys.argv) != 3 or sys.argv[1] not in ('windows', 'macos'):
        raise SystemExit('Usage: python tool/run_native_check.py windows|macos LOCAL_MP4_FIXTURE')
    media = pathlib.Path(sys.argv[2]).resolve(strict=True)
    flutter = shutil.which('flutter')
    if flutter is None:
        raise SystemExit('Flutter 3.38.5 must be on PATH.')
    server = thread = None
    fixture_url = media.as_uri()
    if sys.argv[1] == 'macos':
        # A loopback source avoids relying on macOS sandbox file-picker grants.
        server = http.server.ThreadingHTTPServer(('127.0.0.1', 0), fixture_handler(media))
        thread = threading.Thread(target=server.serve_forever, daemon=True)
        thread.start()
        fixture_url = f'http://127.0.0.1:{server.server_port}/fixture.mp4'
    try:
        result = subprocess.run([flutter, 'test', 'integration_test/native_continuity_test.dart',
            '-d', sys.argv[1], '--verbose',
            f'--dart-define=TEST_MEDIA={fixture_url}'], check=False)
        raise SystemExit(result.returncode)
    finally:
        if server:
            server.shutdown()
            server.server_close()
            thread.join()


if __name__ == '__main__':
    main()
