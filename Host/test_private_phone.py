"""Private HTTPS protocol on localhost. Optional real Chromium, never a public bind."""
import base64
from concurrent.futures import ThreadPoolExecutor
from threading import Barrier, Event
from contextlib import contextmanager
import http.client
import multiprocessing
import json
import os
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

from jobs import PAGES, WIKIPEDIA, inspect, reconcile, restore_waiter, start_waiter
from live_client import CHECK, client
from loopback import ScheduledReturns, restore_returns, saved_return, session, sessions
from private_phone import (close_access, keep_access, pairing_window, device, expired_pairing_jobs,
                           main, pairing_text, render_qr, tls, watch)

HOST = "test-node.example.ts.net"
LIVE = "--live" in sys.argv


def serve(connection, root, jobs, codes, independent, interrupt):
    """No parent Python objects, grants or open sockets survive this launch."""
    children = {}
    def track(folder, record):
        children[record["id"]] = start_waiter(folder, record)

    with connection, patch("jobs.start_waiter", side_effect=track):
        private = HOST, "127.0.0.1", tls(root / "test.crt", root / "test.key"), *codes
        if not codes:
            with restore_returns(root, [key for key, _ in jobs], private):
                connection.send("ready")
                connection.recv()
            return
        with sessions(root, jobs, private=private, independent=independent,
                      returns=ScheduledReturns() if independent else None):
            connection.send("ready")
            connection.recv()
        if interrupt in children:
            children[interrupt].kill()
            children[interrupt].wait(timeout=5)


@contextmanager
def host_process(root, jobs, codes, *, independent=False, interrupt=None):
    context = multiprocessing.get_context("spawn")
    parent, child = context.Pipe()
    process = context.Process(target=serve, args=(child, root, jobs, codes, independent, interrupt))
    with parent:
        process.start()
        child.close()
        try:
            if not parent.poll(10) or parent.recv() != "ready":
                raise RuntimeError("Test listener did not start")
            yield
        finally:
            try:
                if process.is_alive():
                    parent.send("shutdown")
            finally:
                process.join(10)
                if process.is_alive():
                    process.terminate()
                    process.join()
                if process.exitcode != 0:
                    raise RuntimeError("Test listener failed to exit normally")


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
                self.access = response.getheader("Blot-Browser-Access")
                raw = response.read()
                self.payload = base64.b64encode(raw).decode()
                return response.status, json.loads(raw)
            finally:
                connection.close()

    def test_scanned_invitation(self):
        archive = self.root / "swift"
        archive.mkdir()
        with session(self.root, self.job, PAGES[0], private=self.private) as grant:
            payload = pairing_text(HOST, self.job, self.private[-1], grant["expires"])
            self.assertNotIn(PAGES[0], payload)
            self.assertTrue(all(grant[key] not in payload for key in ("secret", "readSecret")))
            self.assertFalse((self.root / self.job).exists())
            status, _ = self.request(body=payload.split(" ")[3])
            self.assertEqual(status, 200)
            self.assertEqual(client("private-scan", archive, {
                "payload": payload, "invitation": self.payload}), "matched")
            self.assertEqual(self.request()[0], 403)
            self.assertFalse((self.root / self.job).exists())

    @unittest.skipUnless("--qr" in sys.argv, "Pass --qr with qrcode, numpy and zxing-cpp installed")
    def test_terminal_qr(self):
        import numpy as np
        import zxingcpp

        archive = self.root / "swift"
        archive.mkdir()
        with session(self.root, self.job, PAGES[0], private=self.private) as grant:
            payload = pairing_text(HOST, self.job, self.private[-1], grant["expires"])
            self.assertIsNone(render_qr(payload, 20))
            rows = []
            for line in render_qr(payload, 80).splitlines():
                cells = line.removeprefix("\033[30;107m").removesuffix("\033[0m")
                for half in (1, 2):
                    rows.append([0 if " ▀▄█".index(char) & half else 255 for char in cells])
            pixels = np.array(rows, dtype=np.uint8).repeat(6, 0).repeat(6, 1)
            result = zxingcpp.read_barcode(pixels)
            self.assertIsNotNone(result)
            self.assertTrue(result.text == payload)
            self.assertEqual(self.request(body=result.text.split(" ")[3])[0], 200)
            self.assertEqual(client("private-scan", archive, {
                "payload": result.text, "invitation": self.payload}), "matched")

    def test_later_needs_both_permissions(self):
        due = int(time.time()) + 120
        path = self.path + "/at/" + str(due)
        with session(self.root, self.job, PAGES[0], private=self.private):
            auth = "Bearer " + self.request()[1]["secret"]
            self.assertEqual(self.request(path, "PUT", PAGES[0], Authorization=auth)[0], 404)
        reservations = []
        with sessions(self.root, [(self.job, PAGES[0])], private=self.private, on_schedule=reservations.append):
            grant = self.request()[1]
            auth = "Bearer " + grant["secret"]
            read = "Bearer " + grant["readSecret"]
            self.assertEqual(self.request(path, "PUT", PAGES[0], Authorization=read)[0], 403)
            self.assertEqual(self.request(path, "PUT", PAGES[1], Authorization=auth)[0], 400)
            self.assertEqual(self.request(path + "/return", "PUT", PAGES[0], Authorization=auth)[0], 403)
            self.assertEqual(self.request(path + "/independent", "PUT", PAGES[0], Authorization=auth)[0], 403)
            self.assertEqual(reservations, [])
            status, receipt = self.request(path, "PUT", PAGES[0], Authorization=auth)
            self.assertEqual(status, 202)
            self.assertEqual(receipt["scheduledFor"], due)
            self.assertNotEqual(self.request(path, "PUT", PAGES[0], Authorization=auth)[0], 202)
            self.assertEqual(reservations, [receipt])
            self.assertEqual(self.request(self.path, "GET", None, Authorization=read), (200, receipt))
            self.assertEqual(self.request(self.path, "DELETE", None, Authorization=auth)[1]["status"], "interrupted")
            watch(self.root, receipt, Event())
            self.assertFalse((self.root / self.job / "claimed.json").exists())

    def reserve_with_ticket(self, archive, **options):
        # Use a private pipe in place of device Keychain in this Linux test.
        # Only the Swift reservation client sees the paired invitation.
        incoming, outgoing = os.pipe()
        with os.fdopen(incoming, "rb") as reader:
            with os.fdopen(outgoing, "wb"):
                process = subprocess.run(
                    [str(CHECK), "--loopback-check", "private-reserve", archive],
                    input=json.dumps({"invitation": self.payload, **options}), text=True,
                    capture_output=True, timeout=30, pass_fds=(outgoing,),
                    env={**os.environ, "BLOT_TEST_TICKET_FD": str(outgoing)},
                )
                self.assertEqual(process.returncode, 0)
            ticket = reader.read(2048)
        return process.stdout.strip(), ticket

    def test_scheduled_return_is_read_only_and_job_scoped(self):
        windows = ScheduledReturns()
        reservations = []
        due = int(time.time()) + 1200
        second = str(uuid4())
        other = "/v1/snapshots/" + second
        jobs = [(self.job, PAGES[0]), (second, PAGES[1])]
        with sessions(self.root, jobs, private=(*self.private, "87654321"),
                      on_schedule=reservations.append, returns=windows):
            first = self.request()[1]
            sibling = self.request(body="87654321")[1]
            self.assertTrue(first["allowReturn"])
            control = "Bearer " + first["secret"]
            read = "Bearer " + first["readSecret"]
            suffix = "/at/" + str(due)
            approved = self.path + suffix + "/return"
            self.assertEqual(self.request(approved, "PUT", PAGES[1], Authorization=control)[0], 400)
            self.assertEqual(windows.deadline(), 0)
            self.assertEqual(self.request(approved, "PUT", PAGES[0], Authorization=control)[0], 202)
            self.assertEqual(self.request(other + suffix, "PUT", PAGES[1],
                                          Authorization="Bearer " + sibling["secret"])[0], 202)
            self.assertNotEqual(self.request(other + suffix + "/return", "PUT", PAGES[1],
                                             Authorization="Bearer " + sibling["secret"])[0], 202)
            self.assertEqual(windows.deadline(second), 0)
            self.assertEqual(windows.deadline(), due + 3600)
            with patch("loopback.time") as clock:
                clock.time.return_value = first["expires"] + 1
                self.assertEqual(self.request()[0], 403)
                self.assertEqual(self.request(self.path, "GET", None, Authorization=read), (200, reservations[0]))
                self.assertEqual(self.request(self.path, "GET", None, Authorization=control)[0], 403)
                self.assertEqual(self.request(other, "GET", None, Authorization="Bearer " + sibling["readSecret"])[0], 403)
                self.assertNotEqual(self.request(other, "GET", None, Authorization=read)[0], 200)
                for key in (control, read):
                    for method in ("PUT", "DELETE", "PATCH"):
                        self.assertEqual(self.request(self.path, method, PAGES[0], Authorization=key)[0], 403)
                clock.time.return_value = due + 3600
                self.assertEqual(self.request(self.path, "GET", None, Authorization=read)[0], 403)

    @unittest.skipUnless(LIVE, "Pass --live for scheduled recovery")
    def test_return_live(self):
        archive = self.root / "swift"
        archive.mkdir()
        cancel = Event()
        try:
            with ThreadPoolExecutor(max_workers=1) as pool:
                workers = []
                def queue(record):
                    workers.append(pool.submit(watch, self.root, record, cancel))
                with sessions(self.root, [(self.job, PAGES[0])], private=self.private,
                              on_schedule=queue, returns=ScheduledReturns()):
                    grant = self.request()[1]
                    due = int(time.time()) + 5
                    path, ticket = self.reserve_with_ticket(archive, due=due, recoverAfterClose=True)
                    self.assertEqual(path, self.path + "/at/" + str(due) + "/return")
                    self.assertEqual(json.loads(ticket)["expires"], due + 3600)
                    self.assertTrue(grant["secret"].encode() not in ticket)
                    self.assertEqual(self.request(path, "PUT", PAGES[0], Authorization="Bearer " + grant["secret"])[0], 202)
                    workers[0].result(timeout=120)
                    with patch("loopback.time") as clock:
                        clock.time.return_value = grant["expires"] + 1
                        for _ in range(60):
                            status, receipt = self.request(self.path, "GET", None,
                                                           Authorization="Bearer " + json.loads(ticket)["key"])
                            if receipt.get("status") != "running":
                                break
                            time.sleep(1)
                    self.assertEqual((status, receipt["status"]), (200, "finished"))
                    self.assertEqual(client("private-read", archive, {
                        "ticket": base64.b64encode(ticket).decode(), "result": self.payload,
                    }), "recovered read-only")
                    self.assertEqual(client("attach", archive, self.job), "attached " + PAGES[0])
                    print("Scheduled Chromium result recovered after simulated control expiry without re-pairing")
        finally:
            cancel.set()
            if (self.root / self.job / "source.json").exists():
                reconcile(self.root, self.job, "stop")
                container, state = inspect(self.root / self.job)
                if state["Status"] == "exited":
                    subprocess.run(["docker", "rm", container], check=True, stdout=subprocess.DEVNULL)

    def assert_retired(self, folder):
        for _ in range(100):
            if not (folder / "document.html").exists():
                break
            time.sleep(0.1)
        self.assertFalse((folder / "document.html").exists())
        container = json.loads((folder / "browser.json").read_text())
        self.assertEqual(subprocess.check_output(
            ["docker", "ps", "-aq", "--filter", "id=" + container]), b"")
        self.assertTrue((folder / "evidence.json").exists())

    @unittest.skipUnless(LIVE, "Pass --live for independent read-only recovery")
    def test_independent_return_live(self):
        archive = self.root / "swift"
        archive.mkdir()
        folder = self.root / self.job
        windows = ScheduledReturns()
        try:
            with sessions(self.root, [(self.job, PAGES[0])], private=self.private,
                          independent=True, returns=windows):
                grant = self.request()[1]
                due = int(time.time()) + 5
                path, ticket = self.reserve_with_ticket(archive, due=due, independent=True, recoverAfterClose=True)
                self.assertEqual(path, self.path + "/at/" + str(due) + "/independent/return")
                control = "Bearer " + grant["secret"]
                read = "Bearer " + json.loads(ticket)["key"]
                self.assertNotIn(grant["secret"].encode(), ticket)
                self.assertEqual(self.request(path, "PUT", PAGES[0], Authorization=read)[0], 403)
                self.assertEqual(windows.deadline(), 0)
                status, receipt = self.request(path, "PUT", PAGES[0], Authorization=control)
                self.assertEqual((status, receipt["independent"]), (202, True))
                self.assertEqual(windows.deadline(self.job), due + 3600)
                # Wait for durable evidence without polling or driving the worker.
                for _ in range(155):
                    if (folder / "evidence.json").exists():
                        break
                    time.sleep(1)
                self.assertTrue((folder / "evidence.json").exists())
                with patch("loopback.time") as clock:
                    clock.time.return_value = grant["expires"] + 1
                    self.assertEqual(self.request(self.path, "GET", None, Authorization=control)[0], 403)
                    self.assertEqual(self.request(self.path, "DELETE", None, Authorization=read)[0], 403)
                    status, receipt = self.request(self.path, "GET", None, Authorization=read)
                    self.assertEqual((status, receipt["status"]), (200, "finished"))
                    clock.time.return_value = due + 3600
                    self.assertEqual(self.request(self.path, "GET", None, Authorization=read)[0], 403)
            self.assert_retired(folder)
            with host_process(self.root, [(self.job, PAGES[0])], []):
                self.assertEqual(self.request()[0], 403)
                self.assertEqual(self.request(self.path, "GET", None, Authorization=control)[0], 403)
                self.assertEqual(self.request(self.path, "GET", None, Authorization=read), (200, receipt))
                self.assertEqual(client("private-read", archive, {
                    "ticket": base64.b64encode(ticket).decode(), "result": self.payload,
                }), "recovered read-only")
                self.assertEqual(client("attach", archive, self.job), "attached " + PAGES[0])
                print("Fresh status-only process returned identical evidence to the original key")
                print("Detached Chromium result recovered with the original read-only ticket after simulated control expiry")
        finally:
            if (folder / "schedule.json").exists():
                reconcile(self.root, self.job, "stop")
            if (folder / "document.html").exists() and (folder / "source.json").exists():
                container, state = inspect(folder)
                if state["Status"] == "exited":
                    subprocess.run(["docker", "rm", container], check=True, stdout=subprocess.DEVNULL)

    @unittest.skipUnless(LIVE, "Pass --live for a read after pairing closes")
    def test_keep_live(self):
        archive = self.root / "swift"
        archive.mkdir()
        folder = self.root / self.job
        child = None
        try:
            windows = ScheduledReturns()
            with sessions(self.root, [(self.job, PAGES[0])], private=self.private,
                          independent=True, returns=windows) as grants:
                grant = self.request()[1]
                due = int(time.time()) + 8
                path, ticket = self.reserve_with_ticket(archive, due=due, independent=True, recoverAfterClose=True)
                control = "Bearer " + grant["secret"]
                self.assertEqual(self.request(path, "PUT", PAGES[0], Authorization=control)[0], 202)
            with patch("private_phone.time") as clock:
                clock.time.return_value = grants[0]["expires"]
                handoff = expired_pairing_jobs(grants, windows, self.root, HOST)
            self.assertEqual(handoff, [self.job])
            child = self.keep(handoff)
            self.assertLess(time.time(), due)
            self.assertFalse((folder / "claimed.json").exists())
            for _ in range(155):
                if (folder / "evidence.json").exists():
                    break
                time.sleep(1)
            self.assert_retired(folder)
            receipt = json.loads((folder / "evidence.json").read_text())
            self.assertEqual(receipt["status"], "finished")
            self.assertEqual(self.request(self.path, "GET", None, Authorization=control)[0], 403)
            read = "Bearer " + json.loads(ticket)["key"]
            self.assertEqual(self.request(self.path, "GET", None, Authorization=read), (200, receipt))
            self.assertEqual(client("private-read", archive, {
                "ticket": base64.b64encode(ticket).decode(), "result": self.payload,
            }), "recovered read-only")
            self.assertEqual(client("attach", archive, self.job), "attached " + PAGES[0])
            print("Background listener returned a real Chromium read after pairing closed before dispatch")
        finally:
            close_access(self.root, self.job)
            if child:
                child.wait(timeout=6)
            if (folder / "schedule.json").exists():
                reconcile(self.root, self.job, "stop")
            if (folder / "document.html").exists() and (folder / "source.json").exists():
                container, state = inspect(folder)
                if state["Status"] == "exited":
                    subprocess.run(["docker", "rm", container], check=True, stdout=subprocess.DEVNULL)

    def test_optional_verifier(self):
        windows = ScheduledReturns()
        second = str(uuid4())
        jobs = [(self.job, PAGES[0]), (second, PAGES[1])]
        due = int(time.time()) + 120
        try:
            with sessions(self.root, jobs, private=(*self.private, "87654321"),
                          independent=True, returns=windows):
                for index, code in enumerate(["01234567", "87654321"]):
                    key, url = jobs[index]
                    grant = self.request(body=code)[1]
                    path = "/v1/snapshots/" + key
                    approved = path + "/at/" + str(due) + "/independent" + ("/return" if index else "")
                    with patch("loopback.persist", side_effect=OSError("full")) as save, patch("builtins.print"):
                        status, receipt = self.request(approved, "PUT", url, Authorization="Bearer " + grant["secret"])
                        self.assertEqual(save.call_count, index)
                    self.assertEqual((status, receipt["status"]), (202, "scheduled"))
                    self.assertEqual(windows.deadline(key), due + 3600 if index else 0)
                    self.assertFalse((self.root / key / "return.json").exists())
                    self.assertEqual(self.request(path, "GET", None,
                                                  Authorization="Bearer " + grant["readSecret"]), (200, receipt))
        finally:
            for key, _ in jobs:
                if (self.root / key / "schedule.json").exists():
                    reconcile(self.root, key, "stop")

    def keep(self, keys):
        for suffix in [".crt", ".key"]:
            (self.root / (HOST + suffix)).symlink_to(self.root / ("test" + suffix))
        return keep_access(self.root, HOST, "127.0.0.1", keys)

    def test_expiry_requires_independent_recovery(self):
        for args in ([], ["--independent"], ["--allow-later", "--allow-return"], ["--allow-return"]):
            with patch.object(sys, "argv", ["host", "--page", PAGES[0], "--keep-after-pairing", *args]), patch(
                    "sys.stderr"), self.assertRaises(SystemExit) as caught:
                main()
            self.assertEqual(caught.exception.code, 2)

    def test_expiry_one_of_two(self):
        other = str(uuid4())
        jobs = [(self.job, PAGES[0]), (other, PAGES[1])]
        windows = ScheduledReturns()
        due = int(time.time()) + 1200
        child = None
        try:
            with sessions(self.root, jobs, private=(*self.private, "87654321"),
                          independent=True, returns=windows) as grants:
                for index, code in enumerate(["01234567", "87654321"]):
                    key, url = jobs[index]
                    grant = self.request(body=code)[1]
                    path = "/v1/snapshots/" + key + "/at/" + str(due) + "/independent"
                    if index == 0:
                        path += "/return"
                    self.assertEqual(self.request(path, "PUT", url, Authorization="Bearer " + grant["secret"])[0], 202)

            def approved():
                return expired_pairing_jobs(grants, windows, self.root, HOST)

            self.assertEqual(approved(), [])
            with patch("private_phone.time") as clock:
                clock.time.return_value = due + 3600
                self.assertEqual(approved(), [])
                clock.time.return_value = grants[0]["expires"]
                with patch.dict(grants[0], readSecret=grants[1]["readSecret"]), patch("builtins.print"):
                    self.assertEqual(approved(), [])
                handoff = approved()
                self.assertEqual(handoff, [self.job])
            child = self.keep(handoff)
            read = "Bearer " + grants[0]["readSecret"]
            self.assertEqual(self.request(self.path, "GET", None, Authorization=read)[0], 200)
            self.assertEqual(self.access, "status-only")
            self.assertEqual(self.request("/v1/snapshots/" + other, "GET", None,
                                          Authorization="Bearer " + grants[1]["readSecret"])[0], 403)
            self.assertEqual(self.request(self.path, "DELETE", None, Authorization=read)[0], 403)
            self.assertEqual(self.request()[0], 403)
            close_access(self.root, self.job)
            self.assertEqual(child.wait(timeout=6), 0)
            for key, _ in jobs:
                self.assertEqual(reconcile(self.root, key)["status"], "scheduled")
        finally:
            for key, _ in jobs:
                close_access(self.root, key)
                if (self.root / key / "schedule.json").exists():
                    reconcile(self.root, key, "stop")
            if child:
                child.wait(timeout=6)

    def test_keep_both(self):
        keys = [self.job, str(uuid4())]
        jobs = list(zip(keys, PAGES))
        windows = ScheduledReturns()
        due = int(time.time()) + 120
        child = None

        def terminal(grants, command):
            with patch("private_phone.select.select", return_value=([1], [], [])), patch(
                    "private_phone.sys.stdin.readline", side_effect=[command, ""]), patch("builtins.print"):
                return pairing_window(grants, windows, self.root, HOST)

        try:
            with sessions(self.root, jobs, private=(*self.private, "87654321"),
                          independent=True, returns=windows) as grants:
                for index, code in enumerate(["01234567", "87654321"]):
                    self.assertEqual(terminal(grants, "keep"), [])
                    grant = self.request(body=code)[1]
                    key, url = jobs[index]
                    path = "/v1/snapshots/" + key + "/at/" + str(due) + "/independent/return"
                    self.assertEqual(self.request(path, "PUT", url, Authorization="Bearer " + grant["secret"])[0], 202)
                self.assertIsNone(self.access)
                self.assertEqual(terminal(grants, ""), [])
                self.assertEqual(terminal(grants, "no"), [])
                handoff = terminal(grants, "keep")
                self.assertEqual(handoff, keys)
            child = self.keep(handoff)
            self.assertEqual(os.getsid(child.pid), child.pid)
            self.assertEqual(self.request()[0], 403)
            close_access(self.root, keys[0])
            for index, grant in enumerate(grants):
                path = "/v1/snapshots/" + grant["id"]
                read = "Bearer " + grant["readSecret"]
                self.assertEqual(self.request(path, "GET", None, Authorization=read)[0], 200 if index else 403)
                self.assertEqual(self.access, "status-only")
                self.assertEqual(self.request(path, "DELETE", None, Authorization="Bearer " + grant["secret"])[0], 403)
                self.assertEqual(self.access, "status-only")
                self.assertEqual(reconcile(self.root, grant["id"])["status"], "scheduled")
            close_access(self.root, keys[1])
            self.assertEqual(child.wait(timeout=6), 0)
        finally:
            for key in keys:
                close_access(self.root, key)
                if (self.root / key / "schedule.json").exists():
                    reconcile(self.root, key, "stop")
            if child:
                child.wait(timeout=6)

    def test_restore_windows(self):
        second = str(uuid4())
        jobs = [(self.job, PAGES[0]), (second, PAGES[1])]
        keys = []
        due = int(time.time()) + 120
        try:
            with host_process(self.root, jobs, ["01234567", "87654321"], independent=True):
                for index, code in enumerate(["01234567", "87654321"]):
                    grant = self.request(body=code)[1]
                    key, url = jobs[index]
                    path = "/v1/snapshots/" + key
                    approved = path + "/at/" + str(due + 60 * index) + "/independent/return"
                    control = "Bearer " + grant["secret"]
                    self.assertEqual(self.request(approved, "PUT", url, Authorization=control)[0], 202)
                    saved = self.root / key / "return.json"
                    self.assertFalse(saved.stat().st_mode & 0o077)
                    for field in ("secret", "readSecret"):
                        self.assertNotIn(grant[field], saved.read_text())
                    keys.append(("Bearer " + grant["readSecret"], path))
            with restore_returns(self.root, [self.job, second], self.private[:3]) as windows:
                self.assertEqual(windows.deadline, due + 3660)
                self.assertEqual(self.request()[0], 403)
                for index, (read, path) in enumerate(keys):
                    self.assertEqual(self.request(path, "GET", None, Authorization=read)[1]["status"], "scheduled")
                    digest = saved_return(self.root, HOST, jobs[index][0])["digest"]
                    for wrong in [control, keys[1 - index][0], "Bearer " + digest]:
                        self.assertEqual(self.request(path, "GET", None, Authorization=wrong)[0], 403)
                    for method in ["PUT", "PATCH", "DELETE"]:
                        self.assertEqual(self.request(path, method, None, Authorization=read)[0], 403)
                with patch("loopback.time") as clock:
                    clock.time.return_value = due + 3600
                    self.assertEqual(self.request(self.path, "GET", None, Authorization=keys[0][0])[0], 403)
                    self.assertEqual(self.request(keys[1][1], "GET", None, Authorization=keys[1][0])[0], 200)
                    with self.assertRaises(ValueError):
                        saved_return(self.root, HOST, self.job)
            with self.assertRaises(ValueError):
                saved_return(self.root, "other.example.ts.net", self.job)
            saved = self.root / self.job / "return.json"
            saved.write_bytes((self.root / second / "return.json").read_bytes())
            with self.assertRaises(ValueError):
                saved_return(self.root, HOST, self.job)
        finally:
            for key, _ in jobs:
                if (self.root / key / "schedule.json").exists():
                    reconcile(self.root, key, "stop")

    def test_independent_disconnect(self):
        children = []
        def capture(folder, record):
            children.append(start_waiter(folder, record))

        with patch("jobs.start_waiter", side_effect=capture), sessions(
                self.root, [(self.job, PAGES[0])], private=self.private, independent=True):
            grant = self.request()[1]
            auth = "Bearer " + grant["secret"]
            read = "Bearer " + grant["readSecret"]
            due = int(time.time()) + 120
            path = self.path + "/at/" + str(due) + "/independent"
            status, receipt = self.request(path, "PUT", PAGES[0], Authorization=auth)
            self.assertEqual(status, 202)
            children[0].kill()
            children[0].wait(timeout=5)
            self.assertEqual(self.request(self.path, "GET", None, Authorization=read),
                             (200, dict(receipt, status="waiter-stopped")))
            self.assertNotEqual(self.request(path, "PUT", PAGES[0], Authorization=auth)[0], 202)
            self.assertEqual(len(children), 1)
        child = restore_waiter(self.root, self.job, PAGES[0], due)
        self.assertEqual(reconcile(self.root, self.job), receipt)
        self.assertEqual(reconcile(self.root, self.job, "stop")["status"], "interrupted")
        self.assertEqual(child.wait(timeout=6), 0)

    def test_independent_stop(self):
        with sessions(self.root, [(self.job, PAGES[0])], private=self.private, independent=True):
            grant = self.request()[1]
            auth = "Bearer " + grant["secret"]
            read = "Bearer " + grant["readSecret"]
            due = int(time.time()) + 120
            path = self.path + "/at/" + str(due)
            self.assertEqual(self.request(path, "PUT", PAGES[0], Authorization=auth)[0], 403)
            path += "/independent"
            self.assertEqual(self.request(path + "/return", "PUT", PAGES[0], Authorization=auth)[0], 403)
            self.assertEqual(self.request(path, "PUT", PAGES[0], Authorization=read)[0], 403)
            self.assertEqual(self.request(path, "PUT", PAGES[1], Authorization=auth)[0], 400)
            self.assertFalse((self.root / self.job).exists())
            status, receipt = self.request(path, "PUT", PAGES[0], Authorization=auth)
            self.assertEqual(status, 202)
            self.assertTrue(receipt["independent"])
            self.assertFalse((self.root / self.job / "return.json").exists())
            self.assertNotEqual(self.request(path, "PUT", PAGES[0], Authorization=auth)[0], 202)
            self.assertEqual(self.request(self.path, "DELETE", None, Authorization=auth)[1]["status"], "interrupted")
        self.assertEqual(reconcile(self.root, self.job)["status"], "interrupted")
        self.assertFalse((self.root / self.job / "claimed.json").exists())

    @unittest.skipUnless(LIVE, "Pass --live for independent Chromium")
    def test_independent_live(self):
        archive = self.root / "swift"
        archive.mkdir()
        jobs = [(self.job, PAGES[0]), (str(uuid4()), PAGES[1])]
        codes = ["01234567", "87654321"]
        released = set()
        try:
            with host_process(self.root, jobs, codes, independent=True, interrupt=self.job):
                due = int(time.time()) + 10
                for index, (key, page) in enumerate(jobs):
                    grant = self.request(body=codes[index])[1]
                    action = ["private-reserve", "private-add"][index]
                    path = client(action, archive, {
                        "invitation": self.payload, "due": due, "independent": True})
                    self.assertEqual(path, "/v1/snapshots/" + key + "/at/" + str(due) + "/independent")
                    status, receipt = self.request(path, "PUT", page, Authorization="Bearer " + grant["secret"])
                    self.assertEqual((status, receipt["status"], receipt["independent"]), (202, "scheduled", True))
            self.assertLess(time.time(), due)
            for key, _ in jobs:
                self.assertFalse((self.root / key / "claimed.json").exists())
            # One worker died before dispatch. Restore its exact reservation while
            # the sibling keeps waiting without a listener.
            restore_waiter(self.root, self.job, PAGES[0], due)
            with self.assertRaises(ValueError):
                restore_waiter(self.root, jobs[1][0], PAGES[1], due)
            # No phone or listener checks status. Both waiters must commit results.
            for _ in range(155):
                if all((self.root / key / "evidence.json").exists() for key, _ in jobs):
                    break
                time.sleep(1)
            for key, page in jobs:
                folder = self.root / key
                receipt = json.loads((folder / "evidence.json").read_text())
                self.assertEqual((receipt["id"], receipt["url"], receipt["status"]), (key, page, "finished"))
                self.assertIn("viewport", receipt["untrustedPage"])
                self.assert_retired(folder)
                released.add(key)
            codes = ["01357924", "24681357"]
            with host_process(self.root, jobs, codes):
                for index in (1, 0):
                    key, page = jobs[index]
                    renewed = self.request(body=codes[index])[1]
                    invitation = self.payload
                    self.assertFalse(renewed["canStart"])
                    status, receipt = self.request("/v1/snapshots/" + key, "GET", None,
                                                   Authorization="Bearer " + renewed["readSecret"])
                    self.assertEqual((status, receipt["status"]), (200, "finished"))
                    self.assertEqual(client("private-recover", archive, {
                        "invitation": invitation, "result": self.payload}), "recovered")
            for key, page in jobs:
                self.assertEqual(client("attach", archive, key), "attached " + page)
            print("Two independent reads archived without clients and recovered after container removal")
        finally:
            for key, _ in jobs:
                folder = self.root / key
                if key in released or not (folder / "schedule.json").exists():
                    continue
                reconcile(self.root, key, "stop")
                if (folder / "source.json").exists():
                    container, state = inspect(folder)
                    if state["Status"] == "exited":
                        subprocess.run(["docker", "rm", container], check=True, stdout=subprocess.DEVNULL)

    @unittest.skipUnless(LIVE, "Pass --live for deferred Chromium")
    def test_scheduled_live(self):
        archive = self.root / "swift"
        archive.mkdir()
        page = PAGES[0]
        cancel = Event()
        try:
            with ThreadPoolExecutor(max_workers=1) as pool:
                workers = []
                def queue(record):
                    workers.append(pool.submit(watch, self.root, record, cancel))
                with sessions(self.root, [(self.job, page)], private=self.private, on_schedule=queue):
                    grant = self.request()[1]
                    due = int(time.time()) + 5
                    path = client("private-reserve", archive, {"invitation": self.payload, "due": due})
                    self.assertEqual(path, self.path + "/at/" + str(due))
                    status, receipt = self.request(path, "PUT", page, Authorization="Bearer " + grant["secret"])
                    self.assertEqual((status, receipt["status"]), (202, "scheduled"))
                self.assertLess(time.time(), due)
                self.assertFalse((self.root / self.job / "document.html").exists())
                workers[0].result(timeout=120)
            with session(self.root, self.job, page, private=self.private):
                renewed = self.request()[1]
                self.assertFalse(renewed["canStart"])
                invitation = self.payload
                for _ in range(60):
                    status, receipt = self.request(self.path, "GET", None, Authorization="Bearer " + renewed["secret"])
                    if receipt.get("status") != "running":
                        break
                    time.sleep(1)
                self.assertEqual((status, receipt["status"]), (200, "finished"))
                self.assertEqual(client("private-recover", archive, {
                    "invitation": invitation, "result": self.payload}), "recovered")
            self.assertEqual(client("attach", archive, self.job), "attached " + page)
            print("One deferred public read after Swift exit and listener shutdown, recovered with fresh access")
        finally:
            cancel.set()
            if (self.root / self.job / "source.json").exists():
                reconcile(self.root, self.job, "stop")
                container, state = inspect(self.root / self.job)
                if state["Status"] == "exited":
                    subprocess.run(["docker", "rm", container], check=True, stdout=subprocess.DEVNULL)

    @unittest.skipUnless(LIVE, "Pass --live for interactive Chromium")
    def test_inspect_live(self):
        archive = self.root / "swift"
        archive.mkdir()
        page = WIKIPEDIA + "Design_thinking"
        second = str(uuid4())
        jobs = [(self.job, page), (second, PAGES[0])]
        try:
            with sessions(self.root, jobs, private=(*self.private, "87654321"), allow_inspection=True):
                grant = self.request()[1]
                invitation = self.payload
                auth = "Bearer " + grant["secret"]
                read = "Bearer " + grant["readSecret"]
                sibling = "Bearer " + self.request(body="87654321")[1]["secret"]
                path = "/v1/snapshots/" + second
                start = client("private-reserve", archive, {"invitation": invitation, "inspection": True})
                self.assertEqual(start, self.path + "/inspect")
                self.assertEqual(self.request(start, "PUT", page, Authorization=auth)[0], 202)
                def status(path, auth):
                    for _ in range(60):
                        code, value = self.request(path, "GET", None, Authorization=auth)
                        self.assertEqual(code, 200)
                        if value["status"] != "running":
                            return value
                        time.sleep(1)
                    self.fail("Browser did not reach a stable state")
                first = status(self.path, read)
                self.assertEqual(first["status"], "inspecting")
                down = client("private-inspect", archive, {
                    "invitation": invitation, "result": self.payload, "command": "down"})
                self.assertEqual(down, "0:down")
                original = inspect(self.root / self.job)[0]
                self.assertEqual(first["screen"]["revision"], 0)
                self.assertTrue(first["screen"]["down"])
                self.assertEqual(self.request(self.path, "PATCH", "0:down", Authorization=read)[0], 403)
                self.assertEqual(self.request(self.path, "PATCH", "0:down", Authorization=sibling)[0], 403)
                self.assertEqual(self.request(path, "PUT", PAGES[0], Authorization=sibling)[0], 202)
                self.assertEqual(status(path, sibling)["status"], "finished")
                self.assertEqual(status(self.path, auth), first)
                code, moved = self.request(self.path, "PATCH", down, Authorization=auth)
                self.assertEqual(code, 200)
                if moved["status"] == "running":
                    moved = status(self.path, auth)
                self.assertEqual(moved["status"], "inspecting")
                frame = moved["screen"]["viewport"]
                self.assertGreater(frame["offset"], 0)
                self.assertNotEqual(frame["png"], first["screen"]["viewport"]["png"])
                self.assertEqual(self.request(self.path, "PATCH", "0:finish", Authorization=auth)[0], 409)
                self.assertEqual(status(self.path, read), moved)
            with sessions(self.root, [jobs[0]], private=self.private, allow_inspection=True):
                grant = self.request()[1]
                invitation = self.payload
                self.assertFalse(grant["canStart"])
                auth = "Bearer " + grant["secret"]
                self.assertEqual(status(self.path, auth), moved)
                finish = client("private-inspect", archive, {
                    "invitation": invitation, "result": self.payload, "command": "finish"})
                self.assertEqual(finish, "1:finish")
                self.assertEqual(self.request(self.path, "PATCH", finish, Authorization=auth)[0], 200)
                result = status(self.path, auth)
                self.assertEqual(result["status"], "finished")
                self.assertEqual(inspect(self.root / self.job)[0], original)
                self.assertEqual(result["untrustedPage"]["viewport"], frame)
                self.assertEqual(client("private-recover", archive, {
                    "invitation": invitation, "result": self.payload}), "recovered")
            self.assertEqual(client("attach", archive, self.job), "attached " + page)
            print("Same paused browser survived listener restart, sibling finished, handback retained selected viewport")
        finally:
            for key, _ in jobs:
                if (self.root / key / "source.json").exists():
                    reconcile(self.root, key, "stop")
                    container, state = inspect(self.root / key)
                    if state["Status"] == "exited":
                        subprocess.run(["docker", "rm", container], check=True, stdout=subprocess.DEVNULL)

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
            self.assertNotEqual(issued["readSecret"], issued["secret"])
            read = "Bearer " + issued["readSecret"]
            self.assertEqual(self.request(self.path, "PUT", PAGES[0], Authorization=read)[0], 403)
            self.assertEqual(self.request(self.path, "DELETE", None, Authorization=read)[0], 403)
            self.assertEqual(self.request(self.path, "GET", None, Authorization=read)[0], 404)
            self.assertEqual(self.request(self.path, "PUT", PAGES[1], Authorization=auth)[0], 400)
            self.assertEqual(self.request(self.path + "/inspect", "PUT", PAGES[0], Authorization=auth)[0], 403)
            self.assertEqual(self.request(self.path, "PATCH", "0:down", Authorization=auth)[0], 403)
            self.assertFalse((self.root / self.job).exists())
        with session(self.root, self.job, PAGES[0], private=self.private):
            self.assertEqual(self.request(self.path, "GET", None, Authorization=auth)[0], 403)
            self.assertEqual(self.request(self.path, "GET", None, Authorization=read)[0], 403)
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

    @patch("loopback.submit")
    def test_independent_invitations(self, submit):
        other = str(uuid4())
        other_path = "/v1/snapshots/" + other
        jobs = [(self.job, PAGES[0]), (other, PAGES[1])]
        with self.assertRaises(ValueError):
            with sessions(self.root, jobs, private=(*self.private, self.private[-1])):
                self.fail("Duplicate codes")
        with sessions(self.root, jobs, private=(*self.private, "87654321")):
            status, second = self.request(body="87654321")
            self.assertEqual(status, 200)
            self.assertEqual(second["id"], other)
            self.assertEqual(self.request(body="87654321")[0], 403)
            status, first = self.request()
            self.assertEqual(status, 200)
            self.assertEqual(first["id"], self.job)
            for grant, path, foreign, wrong in [
                (first, self.path, other_path, PAGES[1]), (second, other_path, self.path, PAGES[0])
            ]:
                auth = "Bearer " + grant["secret"]
                read = "Bearer " + grant["readSecret"]
                self.assertEqual(self.request(foreign, "GET", None, Authorization=read)[0], 404)
                for method in ("GET", "PUT", "DELETE"):
                    self.assertEqual(self.request(foreign, method, wrong, Authorization=auth)[0], 404)
                self.assertEqual(self.request(path, "PUT", wrong, Authorization=auth)[0], 400)
                self.assertEqual(self.request(path, "PUT", grant["url"], Authorization=auth)[0], 202)
            self.assertEqual(submit.call_count, 2)

    def test_simultaneous_claims(self):
        with session(self.root, self.job, PAGES[0], private=self.private):
            start = Barrier(3, timeout=5)

            def claim():
                start.wait()
                return self.request()[0]

            with ThreadPoolExecutor(max_workers=3) as pool:
                results = [pool.submit(claim) for _ in range(3)]
                self.assertEqual(sorted(task.result() for task in results), [200, 403, 403])

    @patch("loopback.reconcile")
    @patch("loopback.submit")
    def test_slow_fetch_does_not_block_another_job(self, submit, reconcile):
        other = str(uuid4())
        jobs = [(self.job, WIKIPEDIA), (other, PAGES[1])]
        path = "/v1/snapshots/" + other
        page = WIKIPEDIA + "Design_thinking"
        started, release = Event(), Event()

        def launch(root, key, url):
            if key == self.job:
                started.set()
                if not release.wait(8):
                    raise RuntimeError("Independent job stalled")
            (root / key).mkdir()
            (root / key / "source.json").write_text(json.dumps({"id": key, "url": url}))

        submit.side_effect = launch
        reconcile.return_value = {"id": other, "url": PAGES[1], "status": "interrupted"}
        with sessions(self.root, jobs, private=(*self.private, "87654321")):
            first = "Bearer " + self.request()[1]["secret"]
            with ThreadPoolExecutor(max_workers=3) as pool:
                slow = pool.submit(self.request, self.path, "PUT", page, Authorization=first)
                try:
                    self.assertTrue(started.wait(3))
                    conflict = pool.submit(self.request, self.path, "PUT", WIKIPEDIA + "Second",
                                           Authorization=first)
                    second = "Bearer " + pool.submit(self.request, body="87654321").result(3)[1]["secret"]
                    self.assertEqual(pool.submit(self.request, path, "PUT", PAGES[1],
                                                 Authorization=second).result(3)[0], 202)
                    self.assertEqual(pool.submit(self.request, path, "DELETE", None,
                                                 Authorization=second).result(3)[0], 200)
                    reconcile.assert_called_once_with(self.root, other, "stop")
                    self.assertFalse(slow.done())
                finally:
                    release.set()
                self.assertEqual(slow.result()[0], 202)
                self.assertEqual(conflict.result()[0], 400)
                self.assertEqual(submit.call_count, 2)

    def test_recover_after_host_exit(self):
        jobs = [(self.job, PAGES[0])]
        with host_process(self.root, jobs, ["01234567"]):
            status, first = self.request()
            self.assertEqual(status, 200)
            self.assertTrue(first["canStart"])
        # A durable receipt is the only job state available to the fresh host.
        folder = self.root / self.job
        folder.mkdir()
        receipt = {"id": self.job, "url": PAGES[0], "status": "source-unavailable"}
        (folder / "evidence.json").write_text(json.dumps(receipt))
        with host_process(self.root, jobs, ["87654321"]):
            for key in ["secret", "readSecret"]:
                self.assertEqual(self.request(self.path, "GET", None,
                                              Authorization="Bearer " + first[key])[0], 403)
            status, resumed = self.request(body="87654321")
            self.assertEqual(status, 200)
            self.assertFalse(resumed["canStart"])
            auth = "Bearer " + resumed["secret"]
            self.assertEqual(self.request(self.path, "PUT", PAGES[0], Authorization=auth)[0], 403)
            self.assertEqual(self.request(self.path, "GET", None, Authorization=auth), (200, receipt))

    @unittest.skipUnless(LIVE, "Pass --live for two private jobs with rootless Docker")
    def test_pair_relaunch(self):
        archive = self.root / "swift"
        archive.mkdir()
        jobs = [(self.job, PAGES[0]), (str(uuid4()), PAGES[1])]
        secrets = []
        try:
            with host_process(self.root, jobs, ["01234567", "87654321"]):
                for index, (key, page) in enumerate(jobs):
                    status, grant = self.request(body=["01234567", "87654321"][index])
                    self.assertEqual(status, 200)
                    secrets.extend([grant["secret"], grant["readSecret"]])
                    action = ["private-reserve", "private-add"][index]
                    self.assertEqual(client(action, archive, {"invitation": self.payload}), "reserved")
                # Both Swift clients have closed. Submit their approved pages in
                # parallel, then end the server and recover using new invitations.
                with ThreadPoolExecutor(max_workers=2) as pool:
                    starts = [pool.submit(self.request, "/v1/snapshots/" + key, "PUT", page,
                                          Authorization="Bearer " + secrets[2 * index])
                              for index, (key, page) in enumerate(jobs)]
                    self.assertEqual([task.result()[0] for task in starts], [202, 202])
            containers = {inspect(self.root / key)[0] for key, _ in jobs}
            self.assertEqual(len(containers), 2)
            with host_process(self.root, jobs, ["01357924", "24681357"]):
                for index, (key, page) in enumerate(jobs):
                    status, grant = self.request(body=["01357924", "24681357"][index])
                    self.assertEqual(status, 200)
                    self.assertFalse(grant["canStart"])
                    secrets.extend([grant["secret"], grant["readSecret"]])
                    invitation = self.payload
                    for _ in range(60):
                        status, result = self.request("/v1/snapshots/" + key, "GET", None,
                                                      Authorization="Bearer " + grant["secret"])
                        self.assertEqual(status, 200)
                        if result["status"] != "running":
                            break
                        time.sleep(1)
                    self.assertEqual(result["status"], "finished")
                    self.assertEqual(result["url"], page)
                    self.assertEqual(result["id"], key)
                    self.assertIn("viewport", result["untrustedPage"])
                    self.assertEqual(client("private-recover", archive, {
                        "invitation": invitation, "result": self.payload,
                    }), "recovered")
            self.assertEqual({inspect(self.root / key)[0] for key, _ in jobs}, containers)
            for key, page in reversed(jobs):
                self.assertEqual(client("attach", archive, key), "attached " + page)
            for saved in archive.rglob("*"):
                if saved.is_file():
                    self.assertTrue(all(secret.encode() not in saved.read_bytes() for secret in secrets))
            print("Two private jobs recovered into separate Swift channels and attached in reverse order")
        finally:
            for key, _ in jobs:
                if (self.root / key / "source.json").exists():
                    reconcile(self.root, key, "stop")
                    container, state = inspect(self.root / key)
                    if state["Status"] == "exited":
                        subprocess.run(["docker", "rm", container], check=True, stdout=subprocess.DEVNULL)

    @unittest.skipUnless(CHECK.is_file(), "Build the Swift test client first")
    def test_read_only_relaunch_offline(self):
        def submit(root, job, page):
            path = root / job
            path.mkdir()
            (path / "evidence.json").write_text(json.dumps({
                "id": job, "url": page, "status": "finished",
                "fetched": "2026-12-01T01:02:03.000Z", "finished": "2026-12-01T01:02:04.000Z",
                "untrustedPage": {"title": "Fixture", "text": "Design thinking", "truncated": False},
            }))

        with patch("loopback.submit", side_effect=submit) as dispatch:
            self.check_read_and_resume(live=False)
            dispatch.assert_called_once()

    @unittest.skipUnless(LIVE, "Pass --live for one Wikipedia read with rootless Docker")
    def test_read_and_resume(self):
        self.check_read_and_resume(live=True)

    def check_read_and_resume(self, *, live):
        self.assertTrue(CHECK.exists(), "Build Swift checks with scripts/test.sh first")
        archive = self.root / "swift"
        archive.mkdir()
        page = WIKIPEDIA + "Design_thinking"
        try:
            with session(self.root, self.job, WIKIPEDIA, private=self.private):
                status, grant = self.request()
                self.assertEqual(status, 200)
                original = grant["secret"]
                path, ticket = self.reserve_with_ticket(archive)
                self.assertEqual(path, "reserved")
                read = json.loads(ticket)["key"]
                self.assertTrue(original.encode() not in ticket and read == grant["readSecret"])
                auth = "Bearer " + original
                self.assertEqual(self.request(self.path, "PUT", page, Authorization=auth)[0], 202)
                auth = "Bearer " + read
                self.assertEqual(self.request(self.path, "DELETE", None, Authorization=auth)[0], 403)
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
                self.assertEqual(client("private-read", archive, {
                    "ticket": base64.b64encode(ticket).decode(), "result": self.payload,
                }), "recovered read-only")
                if live:
                    self.assertIn("viewport", result["untrustedPage"])
                    print("Read-only TLS recovery with viewport:", result["untrustedPage"]["title"])
            with session(self.root, self.job, page, private=self.private):
                status, grant = self.request()
                self.assertEqual(status, 200)
                self.assertFalse(grant["canStart"])
                self.assertEqual(self.request(self.path, "GET", None, Authorization=auth)[0], 403)
                auth = "Bearer " + grant["secret"]
                self.assertEqual(self.request(self.path, "PUT", page, Authorization=auth)[0], 403)
                self.assertEqual(self.request(self.path, "GET", None, Authorization=auth)[1], result)
            self.assertEqual(client("attach", archive, self.job), "attached " + page)
            for saved in archive.rglob("*"):
                if saved.is_file():
                    self.assertTrue(all(secret.encode() not in saved.read_bytes()
                                        for secret in (original, read, grant["secret"], grant["readSecret"])))
            print("Live" if live else "Fixture", "Swift reservation, read-only relaunch and offline attachment passed")
        finally:
            if (self.root / self.job / "source.json").exists():
                reconcile(self.root, self.job, "stop")
                container, state = inspect(self.root / self.job)
                if state["Status"] == "exited":
                    subprocess.run(["docker", "rm", container], check=True, stdout=subprocess.DEVNULL)


if __name__ == "__main__":
    unittest.main(argv=[sys.argv[0]])
