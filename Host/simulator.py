"""One approved public page in a private, dedicated iPhone Simulator."""
import argparse
import json
import os
from pathlib import Path
import runpy
import subprocess
import sys
import time
from uuid import UUID, uuid4

from jobs import PAGES, page_arg, read_source, supported
from loopback import session


def main():
    parser = argparse.ArgumentParser()
    mode = parser.add_mutually_exclusive_group(required=True)
    mode.add_argument("--page", type=page_arg)
    mode.add_argument("--resume", type=UUID)
    args = parser.parse_args()
    if sys.platform != "darwin" or os.getenv("CI"):
        raise SystemExit("Use a private Mac with Xcode and a local browser image.")
    root = Path.home() / ".blot-jobs"
    root.mkdir(mode=0o700, exist_ok=True)
    key = str(args.resume or uuid4())
    if args.resume:
        folder = root / key
        receipt = folder / "evidence.json"
        record = json.loads(receipt.read_text()) if receipt.exists() else read_source(folder)
        if record["id"] != key or not supported(record["url"]):
            raise SystemExit("Check this job locally.")
        url = record["url"]
    else:
        url = args.page
        subprocess.run(["docker", "image", "inspect", "blot-browser:dev"],
                       stdout=subprocess.DEVNULL, check=True)
    launcher = runpy.run_path(str(Path(__file__).resolve().parents[1] / "scripts/sign-in.py"))
    sim, phone, bundle = launcher["install"]("Blot Browser")
    data = subprocess.check_output(sim + ["get_app_container", phone, bundle, "data"], text=True)
    handoff = Path(data.strip()) / "tmp" / "browser-grant.json"
    print("Job", key, url, flush=True)
    with session(root, key, url) as grant:
        if grant["canStart"] == bool(args.resume):
            raise SystemExit("The reservation changed. Inspect the job locally.")
        try:
            with os.fdopen(os.open(handoff, os.O_WRONLY | os.O_CREAT | os.O_EXCL, 0o600), "w") as out:
                json.dump(grant, out)
        except FileExistsError:
            raise SystemExit("A browser grant is already pending. Check the dedicated simulator.")
        try:
            subprocess.run(sim + ["launch", phone, bundle, "--verify-local-browser"], check=True)
            print("Use Blot Browser in Simulator. Leave this terminal open for up to ten minutes.", flush=True)
            while time.time() < grant["expires"]:
                time.sleep(1)
        finally:
            if handoff.exists() and json.loads(handoff.read_text()) == grant:
                handoff.unlink(missing_ok=True)


if __name__ == "__main__":
    try:
        main()
    except KeyboardInterrupt:
        pass
