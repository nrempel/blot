"""Explicit integration test. Creates two local containers and reads two public pages."""
from datetime import datetime, timezone
import json
from pathlib import Path
import subprocess
import sys
import time
from uuid import uuid4

from jobs import docker, inspect

CLI = str(Path(__file__).with_name("jobs.py"))
ROOT = Path.home() / ".blot-jobs"


def client(*args):
    return subprocess.check_output([sys.executable, CLI, *args], text=True, timeout=65).strip()


def run():
    cases = [
        (str(uuid4()), "https://www.iana.org/help/example-domains", "Example Domains"),
        (str(uuid4()), "https://www.python.org/", "Python"),
    ]
    # Each command is a distinct process. None of them waits for Chromium.
    for key, url, _ in cases:
        print("Local check", key, url, flush=True)
    processes = [
        subprocess.Popen([sys.executable, CLI, "submit", key, url], stdout=subprocess.PIPE, text=True)
        for key, url, _ in cases
    ]
    for proc, (key, _, _) in zip(processes, cases):
        output, _ = proc.communicate(timeout=125)
        assert proc.returncode == 0 and output.strip() == key
    clients_exited = datetime.now(timezone.utc)
    owners = set()
    continued = []
    for key, url, title in cases:
        folder = ROOT / key
        owner, state = inspect(folder)
        owners.add(owner)
        config = json.loads(docker("container", "inspect", owner))[0]
        assert config["HostConfig"]["NetworkMode"] == "none"
        assert config["HostConfig"]["ReadonlyRootfs"] and config["Config"]["User"] == "10001:10001"
        mounts = [m for m in config["Mounts"] if m["Type"] == "bind"]
        assert len(mounts) == 1 and not mounts[0]["RW"]
        assert mounts[0]["Source"] == str((folder / "document.html").resolve())
        assert client("submit", key, url) == key and inspect(folder)[0] == owner
        deadline = time.monotonic() + 60
        while True:
            result = json.loads(client("status", key))
            if result["status"] not in {"running", "created"}:
                break
            assert time.monotonic() < deadline
            time.sleep(0.5)
        assert result["status"] == "finished", result["status"]
        assert result["id"] == key and result["url"] == url
        finished = datetime.fromisoformat(result["finished"].replace("Z", "+00:00"))
        continued.append(finished > clients_exited)
        assert title in result["untrustedPage"]["title"]
        assert result["untrustedPage"]["text"]
        viewport = result["untrustedPage"]["viewport"]
        assert datetime.fromisoformat(result["fetched"]) <= datetime.fromisoformat(viewport["captured"]) <= finished
        client("release", key)
        assert not (folder / "document.html").exists()
        assert json.loads(client("status", key)) == result
        print("Verified evidence and released", key)
    assert len(owners) == 2
    # Check timing after releasing both workers, including on a fast host.
    assert all(continued), f"Only {sum(continued)} jobs finished after both clients exited"


if __name__ == "__main__":
    run()
