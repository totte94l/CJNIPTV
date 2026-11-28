import http.server
import pathlib
import tempfile
import threading
import unittest
import urllib.error
import urllib.request
from run_native_check import fixture_handler


class NativeFixtureTests(unittest.TestCase):
    def test_loopback_fixture_supports_ranges_and_exposes_only_the_fixture(self):
        with tempfile.TemporaryDirectory() as temp:
            media = pathlib.Path(temp) / 'synthetic.mp4'
            media.write_bytes(b'0123456789')
            server = http.server.ThreadingHTTPServer(('127.0.0.1', 0), fixture_handler(media))
            thread = threading.Thread(target=server.serve_forever, daemon=True)
            thread.start()
            try:
                url = f'http://127.0.0.1:{server.server_port}'
                request = urllib.request.Request(url + '/fixture.mp4', headers={'Range': 'bytes=2-5'})
                with urllib.request.urlopen(request) as response:
                    self.assertEqual(response.status, 206)
                    self.assertEqual(response.headers['Content-Range'], 'bytes 2-5/10')
                    self.assertEqual(response.read(), b'2345')
                with self.assertRaises(urllib.error.HTTPError) as error:
                    urllib.request.urlopen(url + '/unrelated-file')
                self.assertEqual(error.exception.code, 404)
            finally:
                server.shutdown()
                server.server_close()
                thread.join()


if __name__ == '__main__':
    unittest.main()
