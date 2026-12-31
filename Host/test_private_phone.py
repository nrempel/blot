"""Private HTTPS protocol on localhost. Optional real Chromium, never a public bind."""
import base64
import http.client
import json
from pathlib import Path
import socket
import ssl
import subprocess
import sys
import tempfile
import time
import unittest
from uuid import uuid4
from unittest.mock import patch

from jobs import PAGES, WIKIPEDIA, inspect, reconcile
from live_client import CHECK, client
from loopback import session
from private_phone import device, tls

HOST = "test-node.example.ts.net"
LIVE = "--live" in sys.argv


class Pairing(unittest.TestCase):
    def setUp(self):
        folder = tempfile.TemporaryDirectory()
        self.addCleanup(folder.cleanup)
        self.root = Path(folder.name)
        self.job = str(uuid4())
        self.path = "/v1/snapshots/" + self.job
        cert, key = self.root / "test.crt", self.root / "test.key"
        subprocess.run(["openssl", "req", "-x509", "-newkey", "rsa:2048", "-nodes", "-days", "1",
                        "-keyout", key, "-out", cert, "-subj", "/CN=" + HOST,
                        "-addext", "subjectAltName=DNS:" + HOST], check=True, stderr=subprocess.PIPE)
        self.private = HOST, "127.0.0.1", tls(cert, key), "01234567"
        self.client = ssl.create_default_context(cafile=cert)

    def request(self, path="/v1/pair", method="POST", body="01234567", **headers):
        connection = http.client.HTTPConnection(HOST, 8443)
        with socket.create_connection(("127.0.0.1", 8443), timeout=125) as sock:
            connection.sock = self.client.wrap_socket(sock, server_hostname=HOST)
            try:
                connection.request(method, path, body, headers)
                response = connection.getresponse()
                raw = response.read()
                self.payload = base64.b64encode(raw).decode()
                return response.status, json.loads(raw)
            finally:
                connection.close()

    def test_access(self):
        with session(self.root, self.job, PAGES[0], private=self.private) as grant:
            self.assertEqual(self.request(Origin="https://example.com")[0], 403)
            self.assertEqual(self.request(Host="localhost:8443")[0], 403)
            self.assertEqual(self.request(body="12345678")[0], 403)
            status, issued = self.request()
            self.assertEqual(status, 200)
            self.assertTrue(issued == grant)
            self.assertEqual(self.request()[0], 403)
            self.assertEqual(self.request(self.path, "GET", None)[0], 403)
            auth = "Bearer " + issued["secret"]
            self.assertEqual(self.request(self.path, "PUT", PAGES[1], Authorization=auth)[0], 400)
            self.assertFalse((self.root / self.job).exists())
        with session(self.root, self.job, PAGES[0], private=self.private):
            self.assertEqual(self.request(self.path, "GET", None, Authorization=auth)[0], 403)
            for _ in range(5):
                self.assertEqual(self.request(body="12345678")[0], 403)
            self.assertEqual(self.request()[0], 403)

    @patch("loopback.submit", side_effect=OSError("acknowledgement lost"))
    def test_article_reservation(self, submit):
        with session(self.root, self.job, WIKIPEDIA, private=self.private):
            status, grant = self.request()
            self.assertEqual(status, 200)
            auth = "Bearer " + grant["secret"]
            for invalid in [PAGES[0], WIKIPEDIA, WIKIPEDIA + "User:Example", WIKIPEDIA + "A?x=1"]:
                self.assertEqual(self.request(self.path, "PUT", invalid, Authorization=auth)[0], 400)
            submit.assert_not_called()
            page = WIKIPEDIA + "Design_thinking"
            self.assertEqual(self.request(self.path, "PUT", page, Authorization=auth)[0], 503)
            self.assertEqual(self.request(self.path, "PUT", WIKIPEDIA + "Other", Authorization=auth)[0], 400)
            submit.assert_called_once_with(self.root, self.job, page)

    def test_private_address(self):
        node = {"DNSName": HOST + ".", "TailscaleIPs": ["100.100.7.1"]}
        status = {"Self": node, "BackendState": "Running"}
        self.assertEqual(device(status), (HOST, "100.100.7.1"))
        for wrong in ["0.0.0.0", "127.0.0.1", "192.168.0.2", "203.0.113.1", "::"]:
            node["TailscaleIPs"] = [wrong]
            with self.assertRaises(ValueError):
                device(status)

    @unittest.skipUnless(LIVE, "Pass --live for one Wikipedia read with rootless Docker")
    def test_read_and_resume(self):
        self.assertTrue(CHECK.exists(), "Build Swift checks with scripts/test.sh first")
        archive = self.root / "swift"
        archive.mkdir()
        page = WIKIPEDIA + "Design_thinking"
        with session(self.root, self.job, WIKIPEDIA, private=self.private):
            status, grant = self.request()
            self.assertEqual(status, 200)
            original = grant["secret"]
            self.assertEqual(client("private-reserve", archive, {"invitation": self.payload}), "reserved")
            auth = "Bearer " + original
            self.assertEqual(self.request(self.path, "PUT", page, Authorization=auth)[0], 202)
        try:
            with session(self.root, self.job, page, private=self.private):
                status, grant = self.request()
                self.assertEqual(status, 200)
                self.assertFalse(grant["canStart"])
                invitation = self.payload
                auth = "Bearer " + grant["secret"]
                self.assertEqual(self.request(self.path, "PUT", page, Authorization=auth)[0], 403)
                for _ in range(60):
                    status, result = self.request(self.path, "GET", None, Authorization=auth)
                    self.assertEqual(status, 200)
                    if result["status"] != "running":
                        break
                    time.sleep(1)
                self.assertEqual(result["status"], "finished")
                self.assertEqual(result["id"], self.job)
                self.assertEqual(result["url"], page)
                self.assertIn("design thinking", result["untrustedPage"]["text"].lower())
                self.assertEqual(client("private-recover", archive, {
                    "invitation": invitation, "result": self.payload,
                }), "recovered")
                print("TLS reconnect:", result["untrustedPage"]["title"],
                      "viewport:", "viewport" in result["untrustedPage"])
            self.assertEqual(client("attach", archive, self.job), "attached " + page)
            for saved in archive.rglob("*"):
                if saved.is_file():
                    self.assertTrue(all(secret.encode() not in saved.read_bytes()
                                        for secret in (original, grant["secret"])))
            print("Swift reservation, relaunch, recovery and offline attachment passed")
        finally:
            reconcile(self.root, self.job, "stop")
            container, state = inspect(self.root / self.job)
            if state["Status"] == "exited":
                subprocess.run(["docker", "rm", container], check=True, stdout=subprocess.DEVNULL)


if __name__ == "__main__":
    unittest.main(argv=[sys.argv[0]])
