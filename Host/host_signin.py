"""Local trust boundary for a user-controlled runtime's own SIWC registration."""
from contextlib import contextmanager
import fcntl
import json
import os
from pathlib import Path
import re
import socket
import stat
import time
from uuid import uuid4

from jobs import persist


PLAN_SCOPES = {"resource.invoke", "chatgpt.tokens.use.direct"}


class SignInRejected(Exception):
    """The local provider adapter confirmed an invalid or revoked host grant."""


@contextmanager
def locked_registration(root):
    root = Path(root)
    info = root.stat()
    if info.st_uid != os.getuid() or stat.S_IMODE(info.st_mode) & 0o077:
        raise PermissionError("Host registration needs a private owner-only directory")
    flags = os.O_NOFOLLOW | os.O_CREAT | os.O_WRONLY
    with os.fdopen(os.open(root / "host_auth.lock", flags, 0o600), "a") as lock:
        fcntl.flock(lock, fcntl.LOCK_EX)
        yield root / "host_auth.json"


def load(path):
    try:
        fd = os.open(path, os.O_RDONLY | os.O_NOFOLLOW | os.O_NONBLOCK)
    except FileNotFoundError:
        return None
    with os.fdopen(fd, encoding="utf-8") as handle:
        info = os.fstat(handle.fileno())
        if (not stat.S_ISREG(info.st_mode) or info.st_uid != os.getuid()
                or stat.S_IMODE(info.st_mode) != 0o600):
            raise PermissionError("Host registration must be an owner-only file")
        return json.load(handle)


def save(path, record):
    persist(path, record)
    directory = os.open(path.parent, os.O_RDONLY)
    try:
        os.fsync(directory)
    finally:
        os.close(directory)


def prepare_host(root):
    """Return only public registration metadata for a same-host OAuth attempt."""
    with locked_registration(root) as path:
        record = load(path)
        if record is None:
            record = {"hostName": socket.gethostname(), "extAgentHostId": str(uuid4())}
            save(path, record)
        if record["hostName"] != socket.gethostname():
            raise ValueError("Registration belongs to a differently named host")
        return {k: record[k] for k in ("hostName", "extAgentHostId")}


def record_host_signin(root, *, ext_agent_host_id, client_id, account_id, access_token,
                       expires_at, granted_scopes):
    """Trusted local OAuth integration only, after provider identity and plan validation."""
    if (not isinstance(client_id, str) or not re.fullmatch(r"oaiapp_[A-Za-z0-9_-]+", client_id)
            or not isinstance(account_id, str) or not account_id
            or not isinstance(access_token, str) or not 0 < len(access_token) <= 32_768
            or type(expires_at) is not int or time.time() >= expires_at
            or not PLAN_SCOPES <= set(granted_scopes)):
        raise ValueError("A validated, eligible host sign-in is required")
    with locked_registration(root) as path:
        record = load(path)
        if (record is None or record["hostName"] != socket.gethostname()
                or record["extAgentHostId"] != ext_agent_host_id):
            raise ValueError("Sign-in must use this host's own registration")
        previous = record.get("signin", {})
        if (record.get("revoked") or previous.get("accountId") != account_id
                or previous.get("clientId") != client_id):
            record.pop("consent", None)
        record["signin"] = {"clientId": client_id, "accountId": account_id, "accessToken": access_token,
                            "expiresAt": expires_at}
        record.pop("revoked", None)
        save(path, record)


def consent_background(root, host_name):
    with locked_registration(root) as path:
        record = load(path)
        if (record is None or not record.get("signin") or record.get("revoked")
                or record["signin"]["expiresAt"] <= time.time()
                or host_name != record["hostName"] or host_name != socket.gethostname()):
            raise ValueError("Confirm this host's name after an eligible host sign-in")
        record["consent"] = {"hostName": host_name, "extAgentHostId": record["extAgentHostId"],
                             "backgroundUseConsented": True, "consentedAt": int(time.time())}
        save(path, record)


def disable_background(root):
    with locked_registration(root) as path:
        record = load(path)
        if record and record.pop("consent", None) is not None:
            save(path, record)


def forget_host_signin(root):
    with locked_registration(root) as path:
        record = load(path)
        if record:
            save(path, {k: record[k] for k in ("hostName", "extAgentHostId")})


@contextmanager
def background_grant(root):
    with locked_registration(root) as path:
        record = load(path)
        if record and record.get("revoked"):
            yield None, "host_signin_revoked"
            return
        if not record or record["hostName"] != socket.gethostname() or not record.get("signin"):
            yield None, "host_signin_missing"
            return
        if record["signin"]["expiresAt"] <= time.time():
            yield None, "host_signin_expired"
            return
        consent = record.get("consent", {})
        if (consent.get("backgroundUseConsented") is not True or type(consent.get("consentedAt")) is not int
                or consent.get("hostName") != record["hostName"]
                or consent.get("extAgentHostId") != record["extAgentHostId"]):
            yield None, "background_consent_required"
            return
        try:
            yield {**record["signin"], "extAgentHostId": record["extAgentHostId"]}, None
        except SignInRejected:
            record.pop("signin")
            record.pop("consent")
            record["revoked"] = True
            save(path, record)
            raise
