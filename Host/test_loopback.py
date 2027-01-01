import base64
from contextlib import ExitStack
from datetime import datetime, timezone
import struct
import time
import zlib
import http.client
import os
from pathlib import Path
import tempfile
import unittest
from unittest.mock import patch
from uuid import uuid4

from loopback import session, PAGES
from jobs import cancel_missing
from live_client import CHECK, client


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


def blank_viewport():
    """A bounded monochrome PNG for the screen receipt decoder."""
    def chunk(name, body):
        return struct.pack(">I", len(body)) + name + body + struct.pack(">I", zlib.crc32(name + body))
    header = struct.pack(">IIBBBBB", 1280, 900, 1, 0, 0, 0, 0)
    pixels = zlib.compress(bytes(161 * 900))
    png = bytes.fromhex("89504e470d0a1a0a") + chunk(b"IHDR", header) + chunk(b"IDAT", pixels) + chunk(b"IEND", b"")
    return base64.b64encode(png).decode("ascii")


class Transport(unittest.TestCase):
    @unittest.skipUnless(CHECK.is_file(), "Build Swift checks with scripts/test.sh first")
    @patch("loopback.submit")
    @patch("loopback.reconcile")
    def test_inspection_expiry(self, reconcile, submit):
        key, page = str(uuid4()), PAGES[0]
        with tempfile.TemporaryDirectory() as folder, tempfile.TemporaryDirectory() as archive:
            root = Path(folder)
            (root / key).mkdir()
            calls = []

            def receipt(directory, identifier, action):
                self.assertEqual((directory, identifier, action), (root, key, "status"))
                calls.append(time.monotonic())
                if len(calls) == 1:
                    frame = dict(png=blank_viewport(), offset=0,
                                 captured=datetime.now(timezone.utc).isoformat(timespec="milliseconds"))
                    screen = dict(excerpt="Example", revision=1, down=True,
                                  expires=int(time.time()) + 1, viewport=frame)
                    return dict(id=key, url=page, status="inspecting", screen=screen)
                return dict(id=key, url=page, status="interrupted")

            reconcile.side_effect = receipt
            with session(root, key, page) as grant:
                self.assertEqual(client("inspection-timeout", archive, grant), "inspection ended")
            self.assertEqual(len(calls), 2)
            self.assertGreaterEqual(calls[1] - calls[0], 1.9)
            submit.assert_not_called()

    @unittest.skipUnless(CHECK.is_file(), "Build Swift checks with scripts/test.sh first")
    @patch("jobs.docker", return_value="")
    @patch("jobs.fetch")
    def test_cancel_before_delivery(self, fetch, docker):
        key, page = str(uuid4()), PAGES[0]
        with tempfile.TemporaryDirectory() as folder, tempfile.TemporaryDirectory() as archive:
            root = Path(folder)
            with session(root, key, page) as grant:
                with patch("loopback.submit", side_effect=OSError("Never reached the host")):
                    with self.assertRaises(RuntimeError):
                        client("submit", archive, grant)
                self.assertFalse((root / key).exists())
                self.assertEqual(send(grant, "GET"), 404)
                cancel_missing(root, key, page)
                self.assertEqual(send(grant, "PUT", url=page), 503)
            with session(root, key, page) as fresh:
                self.assertFalse(fresh["canStart"])
                self.assertEqual(client("status", archive, fresh), "ended")
            fetch.assert_not_called()
            self.assertEqual(docker.call_count, 2)

    @unittest.skipUnless(CHECK.is_file(), "Build Swift checks with scripts/test.sh first")
    @patch("loopback.reconcile")
    @patch("loopback.submit")
    def test_outage_before_schedule(self, submit, reconcile):
        with tempfile.TemporaryDirectory() as folder, tempfile.TemporaryDirectory() as archive:
            root = Path(folder)
            key = str(uuid4())
            (root / key).mkdir()
            page = PAGES[0]

            def check(directory, identifier, operation):
                self.assertEqual((directory, identifier, operation), (root, key, "status"))
                # Stay offline through the due check and its first retry.
                if reconcile.call_count <= 5:
                    raise OSError("Host temporarily unavailable")
                stamp = datetime.now(timezone.utc).isoformat(timespec="milliseconds")
                return {
                    "id": key, "url": page, "status": "finished", "fetched": stamp, "finished": stamp,
                    "untrustedPage": {"title": "Example", "text": page, "truncated": False},
                }

            reconcile.side_effect = check
            with session(root, key, page) as grant:
                self.assertEqual(client("follow-schedule", archive, grant), "ready at due time")
            submit.assert_not_called()
            self.assertEqual(reconcile.call_count, 6)
            self.assertEqual(client("attach", archive, key), "attached " + page)

    @unittest.skipUnless(CHECK.is_file(), "Build Swift checks with scripts/test.sh first")
    @patch("loopback.reconcile")
    @patch("loopback.submit")
    def test_two_channels(self, submit, reconcile):
        with tempfile.TemporaryDirectory() as folder, tempfile.TemporaryDirectory() as archive:
            root = Path(folder)
            jobs = [(str(uuid4()), url) for url in PAGES[:2]]
            submit.side_effect = lambda directory, key, url: (directory / key).mkdir()
            with ExitStack() as stack:
                grants = [stack.enter_context(session(root, key, url)) for key, url in jobs]
                self.assertEqual(client("pair", archive, grants), "accepted both")
            calls = {key: 0 for key, url in jobs}
            # Optionally keep one job running past the original 47-second watch.
            running_checks = 9 if os.getenv("BLOT_SLOW_READ") == "1" else 1

            def check(directory, key, operation):
                self.assertEqual(operation, "status")
                url = dict(jobs)[key]
                calls[key] += 1
                if calls[key] == 1 and url == PAGES[0]:
                    raise OSError("Temporary outage")
                if calls[key] <= running_checks + 1 and url == PAGES[0]:
                    return {"id": key, "url": url, "status": "running"}
                return {
                    "id": key, "url": url, "status": "finished",
                    "fetched": "2026-12-01T01:02:03.000Z", "finished": "2026-12-01T01:02:04.000Z",
                    "untrustedPage": {"title": "Example", "text": url, "truncated": False},
                }

            reconcile.side_effect = check
            with ExitStack() as stack:
                fresh = [stack.enter_context(session(root, key, url)) for key, url in jobs]
                self.assertEqual(client("follow-pair", archive, fresh), "both ready")
                with self.assertRaises(RuntimeError):
                    client("follow-pair", archive, fresh)
            self.assertEqual(calls, {jobs[0][0]: running_checks + 2, jobs[1][0]: 1})
            for key, url in reversed(jobs):
                self.assertEqual(client("attach", archive, key), "attached " + url)
            self.assertEqual(submit.call_count, 2)
            self.assertEqual(reconcile.call_count, running_checks + 3)

    @unittest.skipUnless(CHECK.is_file(), "Build Swift checks with scripts/test.sh first")
    @patch("loopback.reconcile")
    @patch("loopback.submit")
    def test_lost_acknowledgment(self, submit, reconcile):
        with tempfile.TemporaryDirectory() as folder, tempfile.TemporaryDirectory() as archive:
            key = str(uuid4())
            root = Path(folder)

            def uncertain_start(directory, identifier, url):
                (directory / identifier).mkdir()
                raise OSError("Lost acknowledgment")

            submit.side_effect = uncertain_start
            with session(root, key, PAGES[0]) as grant:
                with self.assertRaises(RuntimeError):
                    client("submit", archive, grant)
            reconcile.return_value = {
                "id": key, "url": PAGES[0], "status": "finished",
                "fetched": "2026-12-01T01:02:03.000Z", "finished": "2026-12-01T01:02:04.000Z",
                "untrustedPage": {"title": "Example", "text": "Saved evidence", "truncated": False},
            }
            with session(root, key, PAGES[0]) as fresh:
                self.assertEqual(client("pending-start", archive, fresh), "start unconfirmed")
                with self.assertRaises(RuntimeError):
                    client("submit", archive, fresh)
                with self.assertRaises(RuntimeError):
                    client("follow", archive, dict(fresh, url=PAGES[1]))
                reconcile.assert_not_called()
                # A conflicting receipt is final for this watch, even when
                # the correct receipt would be available on the next GET.
                reconcile.side_effect = [dict(reconcile.return_value, id=str(uuid4())), reconcile.return_value]
                with self.assertRaises(RuntimeError):
                    client("follow", archive, fresh)
                reconcile.assert_called_once_with(root, key, "status")
                reconcile.reset_mock()
                reconcile.side_effect = OSError("Disconnected")
                with self.assertRaises(RuntimeError):
                    client("follow", archive, fresh)
                self.assertEqual([call.args for call in reconcile.call_args_list],
                                 [(root, key, "status")] * 3)
                reconcile.reset_mock(side_effect=True)
                self.assertEqual(client("follow", archive, fresh), "ready " + PAGES[0])
            self.assertEqual(client("attach", archive, key), "attached " + PAGES[0])
            submit.assert_called_once_with(root, key, PAGES[0])
            reconcile.assert_called_once_with(root, key, "status")

    @unittest.skipUnless(CHECK.is_file(), "Build Swift checks with scripts/test.sh first")
    @patch("loopback.reconcile")
    @patch("loopback.read_source")
    @patch("loopback.submit")
    def test_lost_stop(self, submit, source, reconcile):
        with tempfile.TemporaryDirectory() as folder, tempfile.TemporaryDirectory() as archive:
            root = Path(folder)
            key, url = str(uuid4()), PAGES[0]
            submit.side_effect = lambda directory, key, url: (directory / key).mkdir()
            source.return_value = {"id": key, "url": url}
            with session(root, key, url) as grant:
                self.assertEqual(client("submit", archive, grant), "accepted")
                reconcile.side_effect = OSError("Lost stop response")
                with self.assertRaises(RuntimeError):
                    client("stop", archive, grant)
            reconcile.assert_called_once_with(root, key, "stop")
            reconcile.reset_mock(side_effect=True)
            reconcile.return_value = {
                "id": key, "url": url, "status": "finished",
                "fetched": "2026-12-01T01:02:03.000Z", "finished": "2026-12-01T01:02:04.000Z",
                "untrustedPage": {"title": "Example", "text": "Completed first", "truncated": False},
            }
            with session(root, key, url) as fresh:
                self.assertEqual(client("pending-stop", archive, fresh), "stop unconfirmed")
                reconcile.side_effect = [OSError("Unavailable"), reconcile.return_value]
                self.assertEqual(client("follow", archive, fresh), "ready " + url)
            self.assertEqual([call.args for call in reconcile.call_args_list],
                             [(root, key, "status")] * 2)
            submit.assert_called_once_with(root, key, url)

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

    @patch("jobs.docker")
    @patch("jobs.fetch", side_effect=OSError())
    def test_stop_after_source_failure(self, fetch, docker):
        with tempfile.TemporaryDirectory() as folder:
            key = str(uuid4())
            with session(Path(folder), key, PAGES[0]) as grant:
                self.assertEqual(send(grant, "PUT", url=PAGES[0]), 503)
                self.assertEqual(send(grant, "DELETE"), 200)
            with session(Path(folder), key, PAGES[1]) as other:
                self.assertEqual(send(other, "DELETE"), 409)
            fetch.assert_called_once()
            docker.assert_not_called()

    @patch("loopback.submit")
    def test_expiry_and_resume(self, submit):
        with tempfile.TemporaryDirectory() as folder:
            key = str(uuid4())
            root = Path(folder)
            with session(root, key, PAGES[0]) as grant:
                self.assertTrue(grant["canStart"])
                with patch("loopback.time.time", return_value=grant["expires"]):
                    self.assertEqual(send(grant, "PUT", url=PAGES[0]), 403)
                    self.assertEqual(send(grant, "GET"), 403)
            (root / key).mkdir()
            with session(root, key, PAGES[0]) as grant:
                self.assertFalse(grant["canStart"])
                self.assertEqual(send(grant, "PUT", url=PAGES[0]), 403)
            submit.assert_not_called()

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
