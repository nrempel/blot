"""Single-use developer pairing on an existing private tailnet. No public bind."""
import argparse
import ipaddress
import json
import os
from pathlib import Path
import re
import secrets
import ssl
import subprocess
import sys
import time
from uuid import UUID, uuid4

from jobs import WIKIPEDIA, page_arg, read_source, supported
from loopback import sessions


def device(status):
    node = status["Self"]
    host = node["DNSName"].removesuffix(".")
    if status["BackendState"] != "Running" or not re.fullmatch(
            r"(?:[a-z0-9](?:[a-z0-9-]{0,61}[a-z0-9])?\.){2}ts\.net", host):
        raise ValueError("Expected a running tailnet and MagicDNS name")
    for addr in node["TailscaleIPs"]:
        if ipaddress.ip_address(addr) in ipaddress.ip_network("100.64.0.0/10"):
            return host, addr
    raise ValueError("A private Tailscale IPv4 address is required")


def tls(cert, key):
    context = ssl.SSLContext(ssl.PROTOCOL_TLS_SERVER)
    context.minimum_version = ssl.TLSVersion.TLSv1_2
    context.load_cert_chain(cert, key)
    return context


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    mode = parser.add_mutually_exclusive_group(required=True)
    mode.add_argument("--page", type=page_arg, action="append", help="One page per job, up to two")
    mode.add_argument("--wikipedia", action="store_true",
                      help="Let the paired phone choose one English Wikipedia article")
    mode.add_argument("--resume", type=UUID, action="append", help="One job ID per option, up to two")
    args = parser.parse_args()
    if len(args.page or args.resume or []) > 2:
        parser.error("Use up to two jobs at a time.")
    if not sys.stdout.isatty() or os.getenv("CI"):
        raise SystemExit("Use a private terminal.")
    os.umask(0o077)
    host, address = device(json.loads(subprocess.check_output(["tailscale", "status", "--json"])))
    folder = Path.home() / ".blot-jobs"
    folder.mkdir(mode=0o700, exist_ok=True)
    context = tls(folder / (host + ".crt"), folder / (host + ".key"))
    jobs = []
    if args.resume:
        for key in args.resume:
            identifier = str(key)
            job = folder / identifier
            receipt = job / "evidence.json"
            record = json.loads(receipt.read_text()) if receipt.exists() else read_source(job)
            if record["id"] != identifier or not supported(record["url"]):
                raise SystemExit("Inspect this job locally.")
            jobs.append((identifier, record["url"]))
        if len(set(args.resume)) != len(args.resume):
            raise SystemExit("Use two different jobs.")
    else:
        jobs = [(str(uuid4()), url) for url in (args.page or [WIKIPEDIA])]
        subprocess.run(["docker", "image", "inspect", "blot-browser:dev"],
                       stdout=subprocess.DEVNULL, check=True)
    codes = []
    while len(codes) < len(jobs):
        code = f"{secrets.randbelow(100_000_000):08d}"
        if code not in codes:
            codes.append(code)
    with sessions(folder, jobs, private=(host, address, context, *codes)) as grants:
        if any(grant["canStart"] == bool(args.resume) for grant in grants):
            raise SystemExit("Job reservation changed.")
        print("Computer", host)
        for (identifier, url), code in zip(jobs, codes):
            print("Job", identifier, "One English Wikipedia article chosen on the phone" if args.wikipedia else url)
            print("One-time code", code)
        print("Keep this terminal open for up to ten minutes. Control-C ends access.")
        while time.time() < grants[0]["expires"]:
            time.sleep(1)


if __name__ == "__main__":
    try:
        main()
    except KeyboardInterrupt:
        pass
