import json
import threading
import unittest
from urllib.request import urlopen
from urllib.error import HTTPError
from app import ThreadingHTTPServer, Handler

class ServiceTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.server = ThreadingHTTPServer(("127.0.0.1", 0), Handler)
        cls.thread = threading.Thread(target=cls.server.serve_forever, daemon=True)
        cls.thread.start()
        cls.base = f"http://127.0.0.1:{cls.server.server_port}"

    @classmethod
    def tearDownClass(cls):
        cls.server.shutdown()
        cls.server.server_close()

    def test_health(self):
        with urlopen(self.base + "/health") as response:
            self.assertEqual(response.status, 200)
            self.assertEqual(json.load(response), {"status": "ok"})

    def test_root(self):
        with urlopen(self.base + "/") as response:
            data = json.load(response)
            self.assertEqual(data["service"], "lab6-demo-service")

    def test_unknown_path(self):
        with self.assertRaises(HTTPError) as ctx:
            urlopen(self.base + "/missing")
        self.assertEqual(ctx.exception.code, 404)

if __name__ == "__main__":
    unittest.main()
