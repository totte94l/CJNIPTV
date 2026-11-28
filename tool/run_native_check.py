#!/usr/bin/env python3
"""Run native decoder preflight with a synthetic fixture over loopback HTTP.

Serving only this fixture avoids relying on desktop sandbox file-picker grants.
"""
import http.server
import pathlib
import shutil
import subprocess
import sys
import threading


def main():
    if len(sys.argv) != 3 or sys.argv[1] not in ('windows', 'macos'):
        raise SystemExit('Usage: python tool/run_native_check.py windows|macos LOCAL_MP4_FIXTURE')
    media = pathlib.Path(sys.argv[2]).resolve(strict=True)
    flutter = shutil.which('flutter')
    if flutter is None:
        raise SystemExit('Flutter 3.38.5 must be on PATH.')

    class FixtureHandler(http.server.BaseHTTPRequestHandler):
        def do_HEAD(self):
            if self.path != '/fixture.mp4':
                self.send_error(404)
                return False
            self.send_response(200)
            self.send_header('Content-Type', 'video/mp4')
            self.send_header('Content-Length', str(media.stat().st_size))
            self.end_headers()
            return True

        def do_GET(self):
            if self.do_HEAD():
                with media.open('rb') as source:
                    shutil.copyfileobj(source, self.wfile)

        def log_message(self, *_):
            pass

    server = http.server.ThreadingHTTPServer(('127.0.0.1', 0), FixtureHandler)
    thread = threading.Thread(target=server.serve_forever, daemon=True)
    thread.start()
    try:
        fixture_url = f'http://127.0.0.1:{server.server_port}/fixture.mp4'
        result = subprocess.run([flutter, 'test', 'integration_test/native_continuity_test.dart',
            '-d', sys.argv[1], f'--dart-define=TEST_MEDIA={fixture_url}'], check=False)
        raise SystemExit(result.returncode)
    finally:
        server.shutdown()
        server.server_close()
        thread.join()


if __name__ == '__main__':
    main()
