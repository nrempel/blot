"""Single-owner local browser jobs. No server, arbitrary destinations or login."""
import argparse
import fcntl
import time
import base64
from datetime import datetime, timezone
import json
import os
import re
from pathlib import Path
import subprocess
import sys
import select
from threading import Thread
import tempfile
import urllib.request
from uuid import UUID

PAGES = (
    "https://www.iana.org/help/example-domains",
    "https://www.python.org/",
    "https://www.swift.org/",
)
WIKIPEDIA = "https://en.wikipedia.org/wiki/"


def article(url):
    return (isinstance(url, str) and url.startswith(WIKIPEDIA)
            and re.fullmatch(r"[A-Za-z0-9][A-Za-z0-9_.,()'-]{0,159}", url[len(WIKIPEDIA):]) is not None)


def supported(url):
    return url in PAGES or article(url)


def page_arg(url):
    if not supported(url):
        raise argparse.ArgumentTypeError("Choose a supported exact HTTPS address")
    return url


IMAGE = "blot-browser:dev"
INSPECTION_IMAGE = "blot-browser:inspect"
LABEL = "com.nrempel.blot.snapshot"


class NoRedirect(urllib.request.HTTPRedirectHandler):
    def redirect_request(self, *args):
        return None


def fetch(url):
    if not supported(url):
        raise ValueError("Choose an approved public page")
    opener = urllib.request.build_opener(NoRedirect)
    request = urllib.request.Request(url, headers={
        "User-Agent": "Blot/0.1 (https://github.com/nrempel/blot)"
    })
    with opener.open(request, timeout=15) as response:
        if response.status != 200 or response.headers.get_content_type() != "text/html":
            raise ValueError("Expected a complete HTML page")
        data = response.read(2_000_001)
        if not 0 < len(data) <= 2_000_000:
            raise ValueError("Empty or oversized page")
        data.decode("utf-8")
        return data


def docker(*args):
    return subprocess.run(
        ["docker", *args], capture_output=True, check=True, timeout=90 if args[0] == "run" else 30, text=True
    ).stdout.strip()


def persist(path, record):
    with tempfile.NamedTemporaryFile(mode="w", dir=path.parent, encoding="utf-8", delete=False) as out:
        tmp = Path(out.name)
        json.dump(record, out, ensure_ascii=False)
        out.flush()
        os.fsync(out.fileno())
    tmp.replace(path)


def submit(root, identifier, url, *, inspection=False):
    if not supported(url):
        raise ValueError("Choose an approved public page")
    folder = root / str(UUID(identifier))
    try:
        folder.mkdir(mode=0o700)
    except FileExistsError:
        if ((folder / "source.json").exists() and read_source(folder)["url"] == url
                and bool(read_source(folder).get("inspection")) == inspection):
            # A saved page alone cannot confirm that Docker accepted the job.
            # Reconcile without fetching the page or starting another browser.
            receipt = reconcile(root, folder.name)
            if (receipt["id"] == folder.name and receipt["url"] == url
                    and receipt["status"] in ("running", "finished")):
                return folder.name
        raise ValueError("Job ID is occupied. Inspect the existing job.")
    # Reserve the ID before any external read. Never replay a partial submission.
    return launch(folder, url, inspection=inspection)


def cancel_missing(root, identifier, url):
    """Explicit local recovery only. Never infer cancellation from a missing HTTP reply."""
    identifier = str(UUID(identifier))
    folder = root / identifier
    if not supported(url) or folder.exists():
        raise ValueError("Check the existing job first")
    for selector in ("label=" + LABEL + "=" + identifier, "name=^/blot-" + identifier + "$"):
        if docker("container", "ls", "--all", "--quiet", "--filter", selector):
            raise ValueError("A browser still exists for this ID")
    # Compete with immediate and delayed submission for the same reservation.
    # If either won in the meantime, leave its state untouched.
    folder.mkdir(mode=0o700)
    persist(folder / "evidence.json", {"id": identifier, "url": url, "status": "interrupted"})


def schedule(root, identifier, url, due, *, independent=False):
    if not supported(url) or type(due) is not int or not time.time() < due <= time.time() + 86400:
        raise ValueError("Choose one public read within the next day")
    folder = root / str(UUID(identifier))
    folder.mkdir(mode=0o700)
    record = {"id": folder.name, "url": url, "scheduledFor": due, "status": "scheduled"}
    if independent:
        record["independent"] = True
    persist(folder / "schedule.json", record)
    if independent:
        try:
            start_waiter(root, record)
            # Only a confirmed independent schedule is eligible for recovery.
            persist(folder / "confirmed.json", record)
        except (OSError, ValueError, subprocess.SubprocessError):
            # A launch failure never authorizes a second attempt. Let the
            # normal job lock arbitrate if the child has already claimed it.
            scheduled(root, identifier, "stop")
            raise
    return record


def restore_waiter(root, identifier, url, due):
    """Explicit local recovery of an acknowledged, still-future reservation."""
    folder = root / str(UUID(identifier))
    expected = {"id": folder.name, "url": url, "scheduledFor": due,
                "status": "scheduled", "independent": True}
    confirmed = folder / "confirmed.json"
    if (type(due) is not int or not time.time() < due <= time.time() + 86400
            or not supported(url) or not confirmed.is_file()
            or json.loads(confirmed.read_text()) != expected
            or scheduled(root, identifier) != expected):
        raise ValueError("No matching pending independent read")
    # The child takes the lifetime lock and rechecks the schedule before
    # acknowledging. A failed restore must never cancel another waiter.
    return start_waiter(root, expected)


def start_waiter(root, record):
    """Pass one immutable approval over a pipe. No listener, token or terminal."""
    return start_detached(root, [str(Path(__file__).resolve()), "--wait-for-read"], record)


def start_detached(root, command, record, *, stop_if_unconfirmed=False):
    """A private startup pipe and a bounded acknowledgement, independent of the terminal."""
    allowed = {"PATH", "HOME", "TMPDIR", "LANG", "DOCKER_HOST", "DOCKER_CONTEXT",
               "DOCKER_CONFIG", "DOCKER_CERT_PATH", "DOCKER_TLS_VERIFY", "XDG_RUNTIME_DIR",
               "SSL_CERT_FILE", "SSL_CERT_DIR", "HTTPS_PROXY", "https_proxy", "NO_PROXY", "no_proxy"}
    child = subprocess.Popen(
        [sys.executable, "-I", *command],
        cwd=root, env={k: v for k, v in os.environ.items() if k in allowed},
        start_new_session=True, close_fds=True, stdin=subprocess.PIPE,
        stdout=subprocess.PIPE, stderr=subprocess.DEVNULL)
    # Reap completed jobs while the listener is open, without holding it
    # open after the phone and terminal disconnect.
    Thread(target=child.wait, daemon=True).start()
    try:
        with child.stdout:
            with child.stdin:
                child.stdin.write(json.dumps(record).encode())
            if not select.select([child.stdout], [], [], 5)[0] or child.stdout.readline(16) != b"ready\n":
                raise ValueError("Detached process did not confirm readiness")
    except BaseException:
        if stop_if_unconfirmed and child.poll() is None:
            child.terminate()
            child.wait(timeout=5)
        raise
    return child


def wait_for_read():
    os.umask(0o077)
    root = Path.cwd()
    approved = json.loads(sys.stdin.buffer.read(1024))
    identifier = str(UUID(approved["id"]))
    # The OS releases this lock even if the computer restarts. Never remove
    # the lock file. Replacing its inode would let a second process enter.
    with (root / identifier / "waiter.lock").open("a") as lock:
        fcntl.flock(lock, fcntl.LOCK_EX | fcntl.LOCK_NB)
        run_waiter(root, identifier, approved)


def run_waiter(root, identifier, approved):
    if (approved.get("independent") is not True or approved["status"] != "scheduled"
            or type(approved["scheduledFor"]) is not int
            or not time.time() < approved["scheduledFor"] <= time.time() + 86400
            or scheduled(root, identifier) != approved):
        raise ValueError("Check the original reservation")
    print("ready", flush=True)
    sys.stdout.close()
    while True:
        record = scheduled(root, identifier, "dispatch", approved)
        if record is None:
            receipt = collect_read(root, identifier)
            if receipt and receipt["status"] == "finished":
                release_completed(root / identifier, approved, receipt)
            return
        if record["status"] != "scheduled":
            return
        time.sleep(min(2, max(0.05, record["scheduledFor"] - time.time())))


def collect_read(root, identifier):
    """Save evidence while the phone is away. Only observe the claimed job."""
    deadline = time.monotonic() + 120
    while True:
        try:
            receipt = reconcile(root, identifier)
            if receipt["status"] not in ("created", "running"):
                return receipt
        except (OSError, subprocess.SubprocessError):
            # A temporary outage is safe to retry for status, never for launch.
            if time.monotonic() >= deadline:
                raise
        if time.monotonic() >= deadline:
            return
        time.sleep(2)


def release_completed(folder, approved, receipt):
    """Retire only this waiter's successfully archived browser, once."""
    with (folder / "schedule.json").open() as plan:
        fcntl.flock(plan, fcntl.LOCK_EX)
        if (json.load(plan) != approved or approved.get("independent") is not True
                or approved["id"] != folder.name or receipt["id"] != folder.name
                or receipt["url"] != approved["url"] or receipt["status"] != "finished"
                or json.loads((folder / "evidence.json").read_text()) != receipt):
            raise ValueError("Unconfirmed scheduled evidence")
        evidence(json.dumps(receipt["untrustedPage"]))
        expected = json.loads((folder / "browser.json").read_text())
        container, state = inspect(folder)
        if (not re.fullmatch(r"[0-9a-f]{64}", container) or expected != container
                or state["Status"] != "exited" or state["ExitCode"] != 0):
            raise ValueError("Check the original browser")
        # Flush the receipt rename before dropping the recoverable source.
        descriptor = os.open(folder, os.O_RDONLY)
        try:
            os.fsync(descriptor)
        finally:
            os.close(descriptor)
        docker("rm", container)
        (folder / "document.html").unlink(missing_ok=True)


def scheduled(root, identifier, action="status", approved=None):
    """Claim before network I/O. An uncertain launch never schedules a replacement."""
    folder = root / str(UUID(identifier))
    plan = folder / "schedule.json"
    if not plan.exists():
        return None
    with plan.open() as handle:
        fcntl.flock(handle, fcntl.LOCK_EX)
        record = json.load(handle)
        if action == "dispatch" and approved != record:
            raise ValueError("Changed reservation")
        due = record["scheduledFor"]
        if (record["id"] != folder.name or not supported(record["url"])
                or type(due) is not int or record["status"] != "scheduled"):
            raise ValueError("Invalid schedule")
        receipt = folder / "evidence.json"
        if receipt.exists():
            return json.loads(receipt.read_text())
        if (folder / "claimed.json").exists():
            return None
        now = time.time()
        if action == "stop" or now > due + 60:
            record["status"] = "interrupted" if action == "stop" else "missed"
            persist(receipt, record)
        elif action == "dispatch" and now >= due:
            persist(folder / "claimed.json", record)
            launch(folder, record["url"])
            return None
        return record


def launch(folder, url, *, inspection=False, before_container=None, create_only=False):
    document = folder / "document.html"
    try:
        document.write_bytes(fetch(url))
        document.chmod(0o444)
    except (OSError, ValueError):
        persist(folder / "evidence.json", {"id": folder.name, "url": url, "status": "source-unavailable"})
        raise
    persist(folder / "source.json", {
        "url": url, "id": folder.name, "fetched": datetime.now(timezone.utc).isoformat(timespec="microseconds"),
        **({"inspection": True} if inspection else {}),
    })
    if before_container is not None:
        before_container()
    container = docker(
        *(("create",) if create_only else ("run", "--detach")),
        "--pull=never", "--name", "blot-" + folder.name,
        "--label", LABEL + "=" + folder.name, "--network=none", "--read-only",
        "--cap-drop=ALL", "--security-opt=no-new-privileges", "--user", "10001:10001",
        "--memory=768m", "--cpus=1", "--pids-limit=180", "--shm-size=128m",
        "--tmpfs", "/tmp:rw,nosuid,nodev,size=256m", "--restart=no", "--init",
        "--log-driver=json-file", "--log-opt=max-size=256k", "--log-opt=max-file=1",
        "--mount", f"type=bind,source={document.resolve()},target=/document.html,readonly",
        *((INSPECTION_IMAGE, "inspect") if inspection else (IMAGE,)),
    )
    if create_only:
        return container
    if (folder / "claimed.json").exists() and isinstance(container, str):
        persist(folder / "browser.json", container)
    return folder.name


def read_source(folder):
    source = folder / "source.json"
    if not source.exists() and (folder / "schedule.json").exists():
        return json.loads((folder / "schedule.json").read_text())
    return json.loads(source.read_text())


def inspect(folder):
    # A failed daemon connection is not proof that a worker stopped.
    info = json.loads(docker("container", "inspect", "blot-" + folder.name))[0]
    if info["Config"]["Labels"].get(LABEL) != folder.name:
        raise ValueError("Worker identity changed")
    return info["Id"], info["State"]


def evidence(raw):
    data = json.loads(raw)
    if not isinstance(data, dict) or set(data) - {"viewport"} != {"title", "text", "truncated"}:
        raise ValueError("Unexpected artifact")
    if not (isinstance(data["title"], str) and len(data["title"]) <= 300
            and isinstance(data["text"], str) and 0 < len(data["text"]) <= 8000
            and type(data["truncated"]) is bool):
        raise ValueError("Invalid evidence")
    if "viewport" in data:
        validate_frame(data["viewport"])
    return data


def validate_frame(view):
    if (not isinstance(view, dict) or set(view) - {"offset"} != {"png", "captured"}
            or not isinstance(view["png"], str) or len(view["png"]) > 174764
            or not isinstance(view["captured"], str)
            or datetime.fromisoformat(view["captured"]).tzinfo is None):
        raise ValueError("Invalid viewport")
    image = base64.b64decode(view["png"], validate=True)
    if (len(image) > 131072 or not image.startswith(
            bytes.fromhex("89504e470d0a1a0a0000000d494844520000050000000384"))
            or not image.endswith(bytes.fromhex("0000000049454e44ae426082"))):
        raise ValueError("Unexpected browser image")
    if "offset" in view and (type(view["offset"]) is not int or not 0 <= view["offset"] <= 100000000):
        raise ValueError("Invalid viewport offset")


def inspection_command(container, command):
    if command != "status" and not re.fullmatch(r"(?:[0-9]|[1-5][0-9]|60):(up|down|finish)", command):
        raise ValueError("Unknown control")
    raw = docker("exec", container, "python", "-I", "/opt/inspection.py", command)
    if len(raw) > 200000:
        raise ValueError("Oversized inspection")
    return json.loads(raw)


def control(root, identifier, url, command):
    folder = root / str(UUID(identifier))
    source = read_source(folder)
    if (source.get("inspection") is not True or source["id"] != folder.name or source["url"] != url
            or not supported(url) or command == "status" or (folder / "evidence.json").exists()):
        raise ValueError("Check the original browser")
    container, state = inspect(folder)
    if not state["Running"]:
        raise ValueError("Browser no longer running")
    response = inspection_command(container, command)
    if response not in ({"resuming": True}, {"moved": True}):
        raise ValueError("Check the latest screen")
    return reconcile(root, identifier)


def paused_screen(container, source):
    receipt = inspection_command(container, "status")
    if receipt == {}:
        return None
    if (not isinstance(receipt, dict) or set(receipt) != {"viewport", "expires", "revision", "down", "excerpt"}
            or not isinstance(receipt["excerpt"], str) or len(receipt["excerpt"]) > 480
            or type(receipt["expires"]) is not int or type(receipt["revision"]) is not int
            or not 0 <= receipt["revision"] <= 60 or type(receipt["down"]) is not bool):
        raise ValueError("Invalid inspection")
    validate_frame(receipt["viewport"])
    if "offset" not in receipt["viewport"]:
        raise ValueError("Missing viewport offset")
    return {**source, "status": "inspecting", "screen": receipt}


def reconcile(root, identifier, action="status"):
    folder = root / str(UUID(identifier))
    pending = scheduled(root, identifier, action)
    if pending is not None:
        if (pending["status"] == "scheduled" and pending.get("independent") is True
                and (folder / "confirmed.json").exists()):
            with (folder / "waiter.lock").open("a") as lock:
                try:
                    fcntl.flock(lock, fcntl.LOCK_SH | fcntl.LOCK_NB)
                except BlockingIOError:
                    return pending
                # A worker could have completed between the first check and
                # the lock probe. Only report a still-unclaimed reservation.
                if scheduled(root, identifier) == pending:
                    return {**pending, "status": "waiter-stopped"}
        else:
            return pending
    # A status request may have passed the schedule check just before
    # collection finished. Recheck the receipt under the cleanup lock.
    plan = folder / "schedule.json"
    if plan.exists():
        with plan.open() as handle:
            fcntl.flock(handle, fcntl.LOCK_SH)
            return browser_status(folder, action)
    return browser_status(folder, action)


def browser_status(folder, action):
    artifact = folder / "evidence.json"
    if artifact.exists():
        return json.loads(artifact.read_text())
    source = read_source(folder)
    container, state = inspect(folder)
    if action == "stop" and state["Running"]:
        docker("stop", "--time=3", container)
        container, state = inspect(folder)
    if state["Running"] and source.get("inspection") and action == "status":
        try:
            screen = paused_screen(container, source)
            if screen:
                return screen
        except (subprocess.CalledProcessError, json.JSONDecodeError):
            # Container exit may truncate the status pipe before Docker reports
            # the transition. Only recheck the same container, never replay input.
            for delay in (0, 0.1, 0.4):
                if delay:
                    time.sleep(delay)
                current, state = inspect(folder)
                if current != container:
                    raise ValueError("Browser changed during inspection")
                if state["Status"] == "exited":
                    break
            else:
                raise
    if state["Status"] != "exited":
        return {**source, "status": state["Status"]}
    if state["ExitCode"] != 0:
        interrupted = {**source, "status": "interrupted", "exit": state["ExitCode"]}
        persist(artifact, interrupted)
        return interrupted
    if not artifact.exists():
        result = evidence(docker("logs", container))
        persist(artifact, {**source, "status": "finished", "finished": state["FinishedAt"],
                           "untrustedPage": result})
    return json.loads(artifact.read_text())


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("action", choices=["submit", "status", "stop", "release", "cancel-missing", "restore-wait"])
    parser.add_argument("identifier", type=UUID)
    parser.add_argument("url", nargs="?", type=page_arg)
    parser.add_argument("--at", type=int, help="Original scheduledFor timestamp for restore-wait")
    args = parser.parse_args()
    if args.action != "restore-wait" and args.at is not None:
        parser.error("--at only applies to restore-wait")
    os.umask(0o077)
    root = Path.home() / ".blot-jobs"
    root.mkdir(mode=0o700, exist_ok=True)
    identifier = str(args.identifier)
    if args.action == "restore-wait":
        if not args.url or args.at is None:
            parser.error("Supply the original page and --at scheduledFor from status")
        try:
            restore_waiter(root, identifier, args.url, args.at)
        except (OSError, ValueError, subprocess.SubprocessError):
            parser.error("Could not restore. A waiter may already be active. Check status with the same ID.")
        print("Waiting for the original read. Keep the computer awake and Docker running.")
    elif args.action == "cancel-missing":
        if not args.url:
            parser.error("Name the exact public page shown with the missing job ID")
        cancel_missing(root, identifier, args.url)
        print("Reserved the missing ID as cancelled. Reconnect with this same ID.")
    elif args.action == "submit":
        if not args.url:
            parser.error("Name the exact public page to read")
        print(submit(root, identifier, args.url))
    elif args.action == "release":
        # Keep the receipt and artifact for later reconciliation. No forced removal.
        folder = root / identifier
        container, state = inspect(folder)
        if state["Status"] != "exited":
            parser.error("Stop the running job first")
        reconcile(root, identifier)
        docker("rm", container)
        (folder / "document.html").unlink(missing_ok=True)
        print("Released browser and source snapshot")
    else:
        print(json.dumps(reconcile(root, identifier, args.action)))


if __name__ == "__main__":
    try:
        if sys.argv[1:] == ["--wait-for-read"]:
            wait_for_read()
        else:
            main()
    except (OSError, ValueError, subprocess.SubprocessError) as error:
        raise SystemExit(f"Job could not be confirmed ({type(error).__name__}). Check the same ID before retrying.")
