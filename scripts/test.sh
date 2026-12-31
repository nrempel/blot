#!/bin/sh
set -eu
cd "$(dirname "$0")/.."
mkdir -p .build
swiftc -parse Share/*.swift Blot/*.swift BlotUITests/*.swift
# Compile portable code once with assertions enabled. Apple UI and Keychain still need Xcode.
swiftc -whole-module-optimization -Onone \
    Blot/ShareInbox.swift Blot/Documentation.swift Blot/DocumentImport.swift Blot/Results.swift Blot/Brief.swift Blot/Workspace.swift Blot/Protocol.swift Blot/Session.swift Blot/Storage.swift Blot/Inference.swift Blot/Store.swift \
    Tests/*.swift -o .build/check
.build/check "$@"
python3 Tests/Project.py
python3 Host/test_jobs.py
