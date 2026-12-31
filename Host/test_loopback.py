import http.client
from pathlib import Path
import tempfile
import unittest
from unittest.mock import patch
from uuid import uuid4

from loopback import session, PAGES


def send(grant, method, *, key=None, url=None, origin=None):
    headers = {"Authorization": "Bearer " + grant["secret"]}
    if origin:
        headers["Origin"] = origin
    client = http.client.HTTPConnection("127.0.0.1", grant["port"], timeout=5)
    try:
        client.request(method, "/v1/snapshots/" + (key or grant["id"]), body=url, headers=headers)
        return client.getresponse().status
    finally:
        client.close()


class Transport(unittest.TestCase):
    @patch("loopback.reconcile")
    @patch("loopback.read_source")
    def test_stop(self, source, reconcile):
        with tempfile.TemporaryDirectory() as folder:
            key = str(uuid4())
            root = Path(folder)
            (root / key).mkdir()
            with session(root, key, PAGES[0]) as grant:
                source.return_value = {"id": key, "url": PAGES[1]}
                self.assertEqual(send(grant, "DELETE"), 409)
                source.return_value = {"id": str(uuid4()), "url": PAGES[0]}
                self.assertEqual(send(grant, "DELETE"), 409)
                reconcile.assert_not_called()
                source.return_value = {"id": key, "url": PAGES[0]}
                reconcile.side_effect = OSError()
                self.assertEqual(send(grant, "DELETE"), 503)
                reconcile.assert_called_once_with(root, key, "stop")

    @patch("loopback.submit")
    def test_scope(self, submit):
        with tempfile.TemporaryDirectory() as folder:
            key = str(uuid4())
            with session(Path(folder), key, PAGES[0]) as grant:
                self.assertEqual(send(grant, "GET"), 404)
                self.assertEqual(send(grant, "PUT", key=str(uuid4()), url=PAGES[0]), 404)
                self.assertEqual(send(grant, "PUT", url=PAGES[1]), 400)
                self.assertEqual(send(grant, "PUT", origin="https://example.org", url=PAGES[0]), 403)
                self.assertEqual(send(dict(grant, secret="other"), "DELETE"), 403)
                submit.assert_not_called()
                self.assertEqual(send(grant, "PUT", url=PAGES[0]), 202)
                submit.assert_called_once_with(Path(folder), key, PAGES[0])
            with session(Path(folder), key, PAGES[0]) as fresh:
                self.assertEqual(send(dict(fresh, secret=grant["secret"]), "GET"), 403)


if __name__ == "__main__":
    unittest.main()
