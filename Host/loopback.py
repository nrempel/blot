"""Local integration transport. Each short-lived grant covers exactly one public read."""
from contextlib import contextmanager
from http.server import BaseHTTPRequestHandler, HTTPServer
import hashlib
import json
import secrets
import re
import time
import subprocess
from socketserver import ThreadingMixIn
from threading import BoundedSemaphore, Lock, Thread
from uuid import UUID

from jobs import persist, PAGES, WIKIPEDIA, article, read_source, reconcile, submit, supported, schedule, control


def transport(private):
    """Bounded listener shared by pairing and status-only sessions."""
    if private:
        host, address, context = private[:3]
    capacity = BoundedSemaphore(6)

    class Listener(ThreadingMixIn, HTTPServer):
        # Bound concurrent handshakes as well as requests. Wait for accepted
        # work at shutdown, but never start another operation after closing.
        closing = False
        daemon_threads = False

        def process_request(self, request, client_address):
            if not capacity.acquire(blocking=False):
                self.shutdown_request(request)
                return
            try:
                super().process_request(request, client_address)
            except BaseException:
                capacity.release()
                raise

        def process_request_thread(self, request, client_address):
            try:
                super().process_request_thread(request, client_address)
            finally:
                capacity.release()

        def finish_request(self, request, client_address):
            if not private:
                return super().finish_request(request, client_address)
            request.settimeout(5)
            try:
                secured = context.wrap_socket(request, server_side=True)
            except OSError:
                return
            try:
                super().finish_request(secured, client_address)
            finally:
                # The TLS wrapper owns the socket. Flush the response even
                # when a rejected request still has an unread body.
                self.shutdown_request(secured)

    class Request(BaseHTTPRequestHandler):
        timeout = 5

        def log_message(self, *args):
            pass

        def reply(self, status, result=None):
            # The app may have closed. Never turn a lost acknowledgement
            # into another response or a second submission.
            try:
                self.write_result(status, result)
            except (ConnectionError, TimeoutError):
                self.close_connection = True

        def write_result(self, status, result):
            data = json.dumps(result or {}, ensure_ascii=False).encode()
            self.send_response(status)
            self.send_header("Content-Type", "application/json")
            self.send_header("Cache-Control", "no-store")
            self.send_header("Content-Length", str(len(data)))
            self.end_headers()
            self.wfile.write(data)

        def direct(self):
            expected = host if private else "127.0.0.1"
            return (self.headers.get_all("Host") == [f"{expected}:{self.server.server_port}"]
                    and self.headers.get("Origin") is None
                    and self.headers.get("Transfer-Encoding") is None)

    return Listener, Request


def verifier(host, reservation, authorization):
    # Bind the high-entropy status key to its original computer, page, job and time.
    scope = json.dumps([host, reservation], sort_keys=True).encode()
    return hashlib.sha256(scope + b"\0" + authorization).hexdigest()


def saved_return(root, host, identifier):
    folder = root / str(UUID(identifier))
    record = json.loads((folder / "return.json").read_text())
    reservation = json.loads((folder / "confirmed.json").read_text())
    due = reservation.get("scheduledFor")
    if (type(due) is not int or not time.time() < due + 3600 <= time.time() + 90000
            or reservation.get("id") != identifier or not supported(reservation.get("url"))
            or reservation.get("independent") is not True or reservation.get("status") != "scheduled"
            or json.loads((folder / "schedule.json").read_text()) != reservation
            or record.get("host") != host or record.get("reservation") != reservation
            or not re.fullmatch("[a-f0-9]{64}", record.get("digest", ""))):
        raise ValueError("No matching unexpired read-only window")
    return record


@contextmanager
def restore_returns(root, identifiers, private):
    """Reopen only the original GET windows. No pairing, controls or dispatch."""
    host, address, context = private
    if len(identifiers) not in (1, 2) or len(set(identifiers)) != len(identifiers):
        raise ValueError("Choose one or two different jobs")
    records = {"/v1/snapshots/" + key: saved_return(root, host, key) for key in identifiers}
    locks = {path: Lock() for path in records}
    Listener, Request = transport(private)

    class Windows:
        deadline = max(item["reservation"]["scheduledFor"] + 3600 for item in records.values())

        @staticmethod
        def current(record):
            try:
                return saved_return(root, host, record["reservation"]["id"]) == record
            except (OSError, ValueError, KeyError, TypeError, AttributeError):
                return False

        @classmethod
        def active(cls):
            return any(cls.current(item) for item in records.values())

    class Status(Request):
        def end_headers(self):
            self.send_header("Blot-Browser-Access", "status-only")
            super().end_headers()

        def reject(self):
            self.reply(403)

        do_POST = do_PUT = do_DELETE = do_PATCH = reject

        def do_GET(self):
            record = records.get(self.path)
            headers = self.headers.get_all("Authorization", [])
            if not record or not self.direct() or len(headers) != 1:
                return self.reject()
            reservation = record["reservation"]
            expected = verifier(host, reservation, headers[0].encode())
            if not secrets.compare_digest(record["digest"], expected):
                return self.reject()
            with locks[self.path]:
                if self.server.closing or not Windows.current(record):
                    return self.reject()
                try:
                    result = reconcile(root, reservation["id"])
                    if not Windows.current(record):
                        return self.reject()
                    if result["id"] != reservation["id"] or result["url"] != reservation["url"]:
                        return self.reply(409)
                    return self.reply(200, result)
                except (OSError, ValueError, KeyError, subprocess.SubprocessError):
                    return self.reply(503)

    with Listener((address, 8443), Status) as listener:
        with serving(listener):
            yield Windows


@contextmanager
def serving(listener):
    thread = Thread(target=listener.serve_forever, daemon=True)
    thread.start()
    try:
        yield
    finally:
        listener.closing = True
        listener.shutdown()
        thread.join()


class PairingCodes:
    def __init__(self, codes, expires):
        self.codes = tuple(code.encode() for code in codes)
        self.expires = expires
        self.attempts = 5
        self.claimed = set()
        self.lock = Lock()

    def claim(self, provided):
        with self.lock:
            if self.attempts <= 0 or time.time() >= self.expires:
                return None
            match = next((i for i, code in enumerate(self.codes)
                          if secrets.compare_digest(provided, code)), None)
            if match is None or match in self.claimed:
                self.attempts -= 1
                return None
            self.claimed.add(match)
            return match


class ScheduledReturns:
    """Only a job accepted with both permissions extends its GET window."""

    def __init__(self):
        self._deadlines = {}
        self._lock = Lock()

    def reserve(self, root, identifier, url, due, expires, *, independent=False):
        # Serialize the last accepted reservation with the listener's expiry check.
        with self._lock:
            if time.time() >= expires:
                return None
            reservation = schedule(root, identifier, url, due, independent=independent)
            self._deadlines[identifier] = reservation["scheduledFor"] + 3600
            return reservation

    def deadline(self, identifier=None):
        with self._lock:
            if identifier is None:
                return max(self._deadlines.values(), default=0)
            return self._deadlines.get(identifier, 0)


@contextmanager
def session(root, identifier, url, *, private=None):
    with sessions(root, [(identifier, url)], private=private) as grants:
        yield grants[0]


@contextmanager
def sessions(root, jobs, *, private=None, on_schedule=None, allow_inspection=False, returns=None,
             independent=False):
    """Share a listener, never an authorization, between two private jobs."""
    if len(jobs) not in (1, 2) or len({key for key, _ in jobs}) != len(jobs):
        raise ValueError("Expected one or two distinct jobs")
    if independent and (not private or on_schedule is not None):
        raise ValueError("Independent reads require a separate private invitation")
    codes = []
    if private:
        host, address, context, *codes = private
        if (len(set(codes)) != len(jobs) or len(codes) != len(jobs)
                or any(len(code) != 8 or not code.isascii() or not code.isdigit() for code in codes)):
            raise ValueError("Each private job needs a separate invitation")
    elif len(jobs) != 1:
        raise ValueError("Use separate loopback sessions")
    expires = int(time.time()) + 600
    grants = []
    selections = {}
    for identifier, url in jobs:
        choose_article = private is not None and url == WIKIPEDIA
        if (not choose_article and not supported(url)) or identifier != str(UUID(identifier)):
            raise ValueError("Expected a reviewed page and job")
        can_start = not (root / identifier).exists()
        if choose_article and not can_start:
            raise ValueError("Resume the exact article instead")
        selections[identifier] = None if choose_article else url
        grants.append({"id": identifier, "url": url, "secret": secrets.token_urlsafe(32),
                       "expires": expires, "canStart": can_start})
        if allow_inspection and private:
            grants[-1]["allowInspection"] = True
        if (on_schedule or independent) and private and can_start:
            grants[-1]["allowLater"] = True
            if independent:
                grants[-1]["independent"] = True
            if returns is not None:
                grants[-1]["allowReturn"] = True
    pairing = PairingCodes(codes, expires)
    operations = {key: Lock() for key in selections}
    Listener, Request = transport(private)

    class Handler(Request):
        def do_POST(self):
            if (not private or not self.direct() or self.path != "/v1/pair"
                    or self.headers.get_all("Content-Length") != ["8"]
                    or time.time() >= expires):
                return self.reply(403)
            provided = self.rfile.read(8)
            match = None if self.server.closing else pairing.claim(provided)
            if match is None:
                return self.reply(403)
            self.reply(200, grants[match])

        def request_job(self):
            if not self.direct() or len(self.headers.get_all("Authorization", [])) != 1:
                return self.reply(403)
            authorization = self.headers["Authorization"].encode()
            grant = next((g for g in grants if secrets.compare_digest(
                authorization, ("Bearer " + g["secret"]).encode())), None)
            # The phone may retain only a GET capability for relaunch.
            # Only that capability can outlast the pairing window.
            deadline = expires
            if grant is None and private and self.command == "GET":
                grant = next((g for g in grants if secrets.compare_digest(
                    authorization, ("Bearer " + g["readSecret"]).encode())), None)
                if grant and returns is not None:
                    deadline = max(deadline, returns.deadline(grant["id"]))
            if grant is None or time.time() >= deadline or (self.command == "PUT" and not grant["canStart"]):
                return self.reply(403)
            identifier = grant["id"]
            path = "/v1/snapshots/" + identifier
            self.due = None
            self.recover = False
            self.inspecting = self.command == "PUT" and self.path == path + "/inspect"
            if self.inspecting or self.command == "PATCH":
                if not grant.get("allowInspection") or (not self.inspecting and self.path != path):
                    return self.reply(403)
            elif self.path != path:
                match = re.fullmatch(re.escape(path) + r"/at/([0-9]{10})(/independent)?(/return)?", self.path)
                if not match or self.command != "PUT" or not grant.get("allowLater"):
                    return self.reply(404)
                self.due = int(match[1])
                if (match[2] == "/independent") != independent:
                    return self.reply(403)
                self.recover = match[3] == "/return"
                if self.recover and not grant.get("allowReturn"):
                    return self.reply(403)
            with operations[identifier]:
                if self.server.closing or time.time() >= deadline:
                    return self.reply(403)
                return self.operate(identifier, grant)

        def operate(self, identifier, grant):
            selected = selections[identifier]
            try:
                if self.command == "PUT":
                    lengths = self.headers.get_all("Content-Length", [])
                    if (len(lengths) != 1 or not lengths[0].isascii() or not lengths[0].isdigit()
                            or len(lengths[0]) > 3 or not 1 <= int(lengths[0]) <= 256):
                        return self.reply(400)
                    raw = self.rfile.read(int(lengths[0]))
                    if not raw.isascii() or len(raw) != int(lengths[0]):
                        return self.reply(400)
                    requested = raw.decode("ascii")
                    if not (article(requested) if selected is None else requested == selected):
                        return self.reply(400)
                    if self.server.closing or time.time() >= expires:
                        return self.reply(403)
                    # Hold the job lock through reservation and launch, even
                    # when the client never sees our acknowledgement.
                    selections[identifier] = selected = requested
                    if self.due is not None:
                        if self.recover:
                            reservation = returns.reserve(root, identifier, selected, self.due, expires,
                                                          independent=independent)
                            if reservation is None:
                                return self.reply(403)
                        else:
                            reservation = schedule(root, identifier, selected, self.due, independent=independent)
                        if independent and self.recover:
                            key = ("Bearer " + grant["readSecret"]).encode()
                            try:
                                persist(root / identifier / "return.json", {
                                    "host": host, "reservation": reservation,
                                    "digest": verifier(host, reservation, key),
                                })
                            except OSError:
                                # The job is already committed. Preserve the acknowledgement.
                                print("Keep this listener open. Cannot restore status for", identifier)
                        if not independent:
                            on_schedule(reservation)
                        return self.reply(202, reservation)
                    if self.inspecting:
                        submit(root, identifier, selected, inspection=True)
                    else:
                        submit(root, identifier, selected)
                    return self.reply(202, {"id": identifier, "url": selected, "status": "accepted"})
                if selected is None or not (root / identifier).is_dir():
                    return self.reply(404)
                if self.command == "PATCH":
                    lengths = self.headers.get_all("Content-Length", [])
                    if len(lengths) != 1 or not re.fullmatch(r"[4-9]", lengths[0]):
                        return self.reply(400)
                    raw = self.rfile.read(int(lengths[0]))
                    if len(raw) != int(lengths[0]) or not raw.isascii():
                        return self.reply(400)
                    if self.server.closing or time.time() >= expires:
                        return self.reply(403)
                    try:
                        result = control(root, identifier, selected, raw.decode("ascii"))
                    except ValueError:
                        return self.reply(409)
                    return self.reply(200, result)
                if self.command == "DELETE":
                    try:
                        source = read_source(root / identifier)
                    except FileNotFoundError:
                        # Failed fetches have only a terminal receipt. Never stop
                        # a container without a matching source reservation.
                        source = json.loads((root / identifier / "evidence.json").read_text())
                        if source["url"] != selected or source["id"] != identifier:
                            return self.reply(409)
                        return self.reply(200, source)
                    if source["url"] != selected or source["id"] != identifier:
                        return self.reply(409)
                result = reconcile(root, identifier, "stop" if self.command == "DELETE" else "status")
                if result["id"] != identifier or result["url"] != selected:
                    return self.reply(409)
                return self.reply(200, result)
            except (OSError, ValueError, KeyError, subprocess.SubprocessError):
                return self.reply(503)

        do_GET = do_PUT = do_PATCH = do_DELETE = request_job

    with Listener((address, 8443) if private else ("127.0.0.1", 0), Handler) as listener:
        for grant in grants:
            grant["port"] = listener.server_port
            if private:
                grant["host"] = host
                grant["readSecret"] = secrets.token_urlsafe(32)
        with serving(listener):
            yield grants
