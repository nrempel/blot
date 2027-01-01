"""Short-lived GET-only listener for independently scheduled reads."""
import ipaddress
import json
import os
from pathlib import Path
import re
import sys
import time
from uuid import UUID


def run():
    # Isolated interpreter. Import trusted sibling modules, never the job directory.
    sys.path.insert(0, str(Path(__file__).resolve().parent))
    from loopback import restore_returns
    from private_phone import tls

    os.umask(0o077)
    root = Path.cwd()
    with sys.stdin.buffer as stream:
        host, address, identifiers = json.loads(stream.read(1024))
    if (not re.fullmatch(r"(?:[a-z0-9](?:[a-z0-9-]{0,61}[a-z0-9])?\.){2}ts\.net", host)
            or (address != "127.0.0.1" and ipaddress.ip_address(address) not in ipaddress.ip_network("100.64.0.0/10"))
            or any(str(UUID(key)) != key for key in identifiers)):
        raise ValueError("Invalid listener destination")
    context = tls(root / (host + ".crt"), root / (host + ".key"))
    with restore_returns(root, identifiers, (host, address, context)) as windows:
        print("ready", flush=True)
        sys.stdout.close()
        limit = time.monotonic() + 90000
        while windows.active() and time.monotonic() < limit:
            time.sleep(1)


if __name__ == "__main__":
    run()
