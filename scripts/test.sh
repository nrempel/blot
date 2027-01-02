#!/bin/sh
set -eu
cd "$(dirname "$0")/.."
# Foundation.Process monitors its local OpenSSL child with a socket pair.
# Swift can hang in waitUntilExit when a sandbox rejects that operation.
python3 - <<'PYTHON'
import os
import socket
import sys

if not os.access("/usr/bin/openssl", os.X_OK):
    sys.exit("The disposable sign-in test needs /usr/bin/openssl.")
if sys.platform.startswith("linux"):
    try:
        left, right = socket.socketpair(type=socket.SOCK_DGRAM)
        left.setsockopt(socket.SOL_SOCKET, socket.SO_RCVBUF, 4096)
    except OSError:
        sys.exit("Swift test processes need permission to configure local socket pairs. Run in an environment that allows them.")
    left.close()
    right.close()
PYTHON
mkdir -p .build
swiftc -parse Share/*.swift Blot/*.swift Blot/Ink/*.swift Widgets/*.swift BlotUITests/*.swift
# Compile portable code once with assertions enabled. Apple UI and Keychain still need Xcode.
# shellcheck disable=SC2046
swiftc -D DEBUG -whole-module-optimization -Onone \
    $(scripts/portable-files.sh) \
    Tests/*.swift -o .build/check
.build/check "$@"
python3 Tests/Project.py
python3 Tests/DeviceChecks.py
python3 Tests/Delegation.py
python3 Tests/FakeResponses.py
python3 Tests/AgentsTestServer.py
python3 Tests/ClaudeTestServer.py
python3 Host/test_jobs.py
