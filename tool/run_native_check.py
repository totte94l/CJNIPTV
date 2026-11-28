#!/usr/bin/env python3
"""Run real decoder checks with a synthetic fixture; no provider account required."""
import http.server
import argparse
import pathlib
import re
import shutil
import subprocess
import threading
import tempfile
import time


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


def live_handler(directory):
    class LiveHandler(http.server.SimpleHTTPRequestHandler):
        extensions_map = {'.m3u8': 'application/vnd.apple.mpegurl', '.ts': 'video/mp2t'}

        def __init__(self, *args, **kwargs):
            super().__init__(*args, directory=str(directory), **kwargs)

        def do_GET(self):
            if not re.fullmatch(r'/(live\.m3u8|segment\d{6}\.ts)', self.path):
                self.send_error(404)
                return
            super().do_GET()

        def do_HEAD(self):
            if not re.fullmatch(r'/(live\.m3u8|segment\d{6}\.ts)', self.path):
                self.send_error(404)
                return
            super().do_HEAD()

        def end_headers(self):
            self.send_header('Cache-Control', 'no-store')
            super().end_headers()

        def copyfile(self, source, outputfile):
            try:
                super().copyfile(source, outputfile)
            except (BrokenPipeError, ConnectionResetError):
                pass  # Seeking/probing may close a synthetic segment early.

        def log_message(self, *_):
            pass
    return LiveHandler


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('device', help='windows, macos, or an Android TV Flutter device ID')
    parser.add_argument('media', type=pathlib.Path, help='Generated synthetic MP4 fixture')
    parser.add_argument('--live-hls', action='store_true', help='Loop the fixture into a rolling live HLS window')
    parser.add_argument('--media-host', help='HTTP host visible to the device; emulator default is 10.0.2.2')
    args = parser.parse_args()
    media = args.media.resolve(strict=True)
    flutter = shutil.which('flutter')
    if flutter is None:
        raise SystemExit('Flutter 3.38.5 must be on PATH.')
    server = thread = encoder = temporary = None
    fixture_url = media.as_uri()
    desktop = args.device in ('windows', 'macos')
    try:
        if args.live_hls:
            ffmpeg = shutil.which('ffmpeg')
            if ffmpeg is None:
                raise SystemExit('FFmpeg is required for the synthetic live HLS test.')
            temporary = tempfile.TemporaryDirectory(prefix='cjn-live-')
            directory = pathlib.Path(temporary.name)
            encoder = subprocess.Popen([
                ffmpeg, '-hide_banner', '-loglevel', 'error', '-re',
                '-stream_loop', '-1', '-i', str(media), '-c', 'copy',
                '-f', 'hls', '-hls_time', '2', '-hls_list_size', '6',
                '-hls_flags', 'delete_segments+omit_endlist',
                '-hls_segment_filename', str(directory / 'segment%06d.ts'),
                str(directory / 'live.m3u8'),
            ], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
            deadline = time.monotonic() + 25
            while not (directory / 'live.m3u8').exists():
                if encoder.poll() is not None or time.monotonic() > deadline:
                    raise SystemExit('Synthetic HLS startup failed. Regenerate the fixture with tool/generate_test_media.sh.')
                time.sleep(.1)
            handler, leaf = live_handler(directory), 'live.m3u8'
        else:
            handler, leaf = fixture_handler(media), 'fixture.mp4'
        if args.live_hls or args.device == 'macos' or not desktop:
            # Only synthetic fixture paths are served; no directory listing.
            server = http.server.ThreadingHTTPServer(('127.0.0.1' if desktop else '0.0.0.0', 0), handler)
            thread = threading.Thread(target=server.serve_forever, daemon=True)
            thread.start()
            host = args.media_host or ('127.0.0.1' if desktop else '10.0.2.2')
            fixture_url = f'http://{host}:{server.server_port}/{leaf}'
        print('Native source: rolling live HLS' if args.live_hls else 'Native source: finite MP4', flush=True)
        result = subprocess.run([flutter, 'test', 'integration_test/native_continuity_test.dart',
            '-d', args.device, '--verbose',
            f'--dart-define=TEST_MEDIA={fixture_url}'], check=False)
        raise SystemExit(result.returncode)
    finally:
        if server:
            server.shutdown()
            server.server_close()
            thread.join()
        if encoder:
            encoder.terminate()
            try:
                encoder.wait(timeout=5)
            except subprocess.TimeoutExpired:
                encoder.kill()
                encoder.wait()
        if temporary:
            temporary.cleanup()


if __name__ == '__main__':
    main()
