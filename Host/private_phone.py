"""Single-use developer pairing on an existing private tailnet. No public bind."""
import argparse
from concurrent.futures import ThreadPoolExecutor
from threading import Event
import ipaddress
import json
import os
from pathlib import Path
import re
import secrets
import shutil
import ssl
import subprocess
import sys
import time
from uuid import UUID, uuid4

from jobs import WIKIPEDIA, page_arg, read_source, supported, scheduled, INSPECTION_IMAGE
from loopback import ScheduledReturns, restore_returns, sessions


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


def watch(root, reservation, cancel):
    """Only this invocation may dispatch newly approved work. Resume is status-only."""
    identifier = reservation["id"]
    try:
        while True:
            record = scheduled(root, identifier, "stop" if cancel.is_set() else "dispatch", reservation)
            if record is None or record["status"] != "scheduled":
                return
            cancel.wait(min(1, max(0.05, record["scheduledFor"] - time.time())))
    except (OSError, ValueError, KeyError, subprocess.SubprocessError):
        print("Could not confirm scheduled job", identifier, "Check the same ID.")


def pairing_text(host, identifier, code, expires):
    # Deliberately not a URL. No deep link, page address or bearer key.
    return f"blot-pair-v1 {host} {identifier} {code} {expires}"


def render_qr(payload, columns):
    import qrcode

    symbol = qrcode.QRCode(border=4)
    symbol.add_data(payload)
    grid = symbol.get_matrix()
    if len(grid) >= columns:
        return None
    # Two square modules per terminal cell, with explicit black on white.
    grid.append([False] * len(grid))
    return "\n".join(
        "\033[30;107m" + "".join(" ▀▄█"[int(a) + 2 * int(b)]
                                 for a, b in zip(top, bottom)) + "\033[0m"
        for top, bottom in zip(grid[::2], grid[1::2])
    )


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    mode = parser.add_mutually_exclusive_group(required=True)
    mode.add_argument("--page", type=page_arg, action="append", help="One page per job, up to two")
    mode.add_argument("--wikipedia", action="store_true",
                      help="Let the paired phone choose one English Wikipedia article")
    mode.add_argument("--resume", type=UUID, action="append", help="One job ID per option, up to two")
    mode.add_argument("--restore-return", type=UUID, action="append",
                      help="Reopen read-only access for one approved independent job per option, up to two")
    timing = parser.add_mutually_exclusive_group()
    timing.add_argument("--independent", action="store_true",
                        help="Allow one scheduled read to continue after this terminal closes")
    timing.add_argument("--allow-later", action="store_true",
                        help="Allow one phone-approved read per new job within 24 hours")
    parser.add_argument("--allow-return", action="store_true",
                        help="Offer read-only recovery until one hour after the chosen time")
    parser.add_argument("--allow-inspection", action="store_true",
                        help="Allow the paired phone to scroll an isolated public page before capture")
    parser.add_argument("--qr", action="store_true",
                        help="Show an optional scannable code in this private terminal (requires qrcode)")
    args = parser.parse_args()
    if args.restore_return and (args.allow_later or args.independent or args.allow_inspection
                                or args.allow_return or args.qr):
        parser.error("Restoring read-only access never offers pairing or controls.")
    if args.allow_return and not (args.allow_later or args.independent):
        parser.error("Use --allow-return with --allow-later or --independent.")
    if (args.allow_later or args.independent) and args.resume:
        parser.error("Resume only checks an existing job.")
    if len(args.page or args.resume or args.restore_return or []) > 2:
        parser.error("Use up to two jobs at a time.")
    if not sys.stdout.isatty() or os.getenv("CI"):
        raise SystemExit("Use a private terminal.")
    os.umask(0o077)
    host, address = device(json.loads(subprocess.check_output(["tailscale", "status", "--json"])))
    folder = Path.home() / ".blot-jobs"
    folder.mkdir(mode=0o700, exist_ok=True)
    context = tls(folder / (host + ".crt"), folder / (host + ".key"))
    if args.restore_return:
        identifiers = [str(key) for key in args.restore_return]
        try:
            with restore_returns(folder, identifiers, (host, address, context)) as deadline:
                print("Read-only access restored until the original expirations. Control-C ends access.")
                while time.time() < deadline:
                    time.sleep(1)
        except (OSError, ValueError, KeyError, TypeError, AttributeError) as error:
            raise SystemExit("Check the saved jobs, their deadlines and port 8443. Use --resume for a new invitation.") from error
        return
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
    if args.allow_inspection and not args.resume:
        subprocess.run(["docker", "image", "inspect", INSPECTION_IMAGE],
                       stdout=subprocess.DEVNULL, check=True)
    codes = []
    while len(codes) < len(jobs):
        code = f"{secrets.randbelow(100_000_000):08d}"
        if code not in codes:
            codes.append(code)
    cancel = Event()
    returns = ScheduledReturns() if args.allow_return else None
    with ThreadPoolExecutor(max_workers=2) as pool:
        watchers = []
        def queue(reservation):
            watchers.append(pool.submit(watch, folder, reservation, cancel))

        try:
            with sessions(folder, jobs, private=(host, address, context, *codes),
                          on_schedule=queue if args.allow_later else None,
                          allow_inspection=args.allow_inspection, returns=returns,
                          independent=args.independent) as grants:
                if any(grant["canStart"] == bool(args.resume) for grant in grants):
                    raise SystemExit("Job reservation changed.")
                print("Computer", host)
                for (identifier, url), code in zip(jobs, codes):
                    print("Job", identifier, "One English Wikipedia article chosen on the phone"
                          if args.wikipedia else url)
                    print("One-time code", code)
                    if args.qr:
                        try:
                            symbol = render_qr(pairing_text(host, identifier, code, grants[0]["expires"]),
                                               shutil.get_terminal_size().columns)
                            if symbol:
                                symbol.encode(sys.stdout.encoding or "ascii")
                            print(symbol or "Terminal too narrow. Enter the code manually.")
                        except (ImportError, UnicodeError):
                            print("QR unavailable. Use manual entry or install qrcode and use a UTF-8 terminal.")
                print("Pairing and browser control expire in ten minutes.")
                if returns:
                    print("Keep this listener open for phone recovery until one hour after an opted-in read.")
                if args.independent and returns:
                    print("Opted-in jobs save a status key verifier. Reopen with --restore-return JOB_ID.")
                if args.independent:
                    print("Scheduled reads continue after Control-C. Stop one with python3 Host/jobs.py stop JOB_ID.")
                if args.allow_later:
                    print("Keep this terminal open for scheduled reads. Control-C cancels waiting jobs.")
                while time.time() < grants[0]["expires"]:
                    time.sleep(1)
                if returns and time.time() < returns.deadline():
                    print("Pairing closed. Keeping read-only access open for approved jobs.")
                    while time.time() < returns.deadline():
                        time.sleep(1)
            if watchers:
                print("Access closed. Waiting for any scheduled reads. Use --resume to reconnect.")
            for watcher in watchers:
                while not watcher.done():
                    time.sleep(0.5)
                watcher.result()
        finally:
            cancel.set()


if __name__ == "__main__":
    try:
        main()
    except KeyboardInterrupt:
        pass
