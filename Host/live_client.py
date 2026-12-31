"""Exercise Blot's Swift store across process exits with one real local job."""
from datetime import datetime, timezone
import json
import os
from pathlib import Path
import subprocess
import sys
import tempfile
import time
from uuid import uuid4

from jobs import PAGES, inspect
from loopback import session

ROOT = Path.home() / ".blot-jobs"
CHECK = Path(__file__).resolve().parents[1] / ".build/check"


def client(action, archive, grant):
    process = subprocess.run(
        [str(CHECK), "--loopback-check", action, archive],
        input=json.dumps(grant), capture_output=True, text=True, timeout=70,
        env={**os.environ, "NO_PROXY": "127.0.0.1", "no_proxy": "127.0.0.1"},
    )
    if process.returncode:
        raise RuntimeError(f"Swift client could not confirm {action}")
    return process.stdout.strip()


def run(stop=False):
    if not CHECK.exists():
        raise SystemExit("Build the Swift checks with scripts/test.sh first.")
    ROOT.mkdir(mode=0o700, exist_ok=True)
    key, url = str(uuid4()), PAGES[0]
    print("Job", key, url, flush=True)
    check(key, url, stop)
    cli = [sys.executable, str(Path(__file__).with_name("jobs.py"))]
    subprocess.run([*cli, "release", key], check=True)
    for action in ("status", "stop"):
        receipt = json.loads(subprocess.check_output([*cli, action, key]))
        assert receipt["id"] == key and receipt["url"] == url
        assert receipt["status"] in ("finished", "interrupted")
        if action == "status":
            saved = receipt
        else:
            assert receipt == saved
    print("Late stop preserved the receipt after release")


def check(key, url, stop):
    with tempfile.TemporaryDirectory() as archive:
        with session(ROOT, key, url) as grant:
            submitted = client("submit", archive, grant)
            assert submitted == "accepted"
            exited = datetime.now(timezone.utc)
            assert all(grant["secret"].encode() not in f.read_bytes()
                       for f in Path(archive).rglob("*") if f.is_file())
        print("Client and first listener closed", flush=True)
        with session(ROOT, key, url) as replacement:
            deadline = time.monotonic() + 65
            if stop:
                result = client("stop", archive, replacement)
                if result == "ended":
                    _, state = inspect(ROOT / key)
                    assert state["Status"] == "exited" and state["ExitCode"] != 0
                    print("Stop confirmed and draft preserved", flush=True)
                else:
                    assert result == "ready " + url
            else:
                result = "running"
            while result == "running":
                result = client("status", archive, replacement)
                if result == "ready " + url:
                    break
                assert result == "running" and time.monotonic() < deadline
                time.sleep(1)
            if result == "ended":
                return
            _, state = inspect(ROOT / key)
            finished = datetime.fromisoformat(state["FinishedAt"].replace("Z", "+00:00"))
            if not stop:
                assert finished > exited
                late = client("stop", archive, replacement)
                assert late == result
            print("Recovered same job with fresh session", flush=True)
        # There is no listener or grant at the point of acceptance.
        assert all(replacement["secret"].encode() not in f.read_bytes()
                   for f in Path(archive).rglob("*") if f.is_file())
        accepted = client("attach", archive, key)
        assert accepted == "attached " + url
        print("Offline attachment persisted with draft, no message sent", flush=True)


if __name__ == "__main__":
    if not __debug__:
        raise SystemExit("Run without Python optimization to enable checks.")
    run("--stop" in sys.argv)
