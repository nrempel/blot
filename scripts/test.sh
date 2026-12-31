#!/bin/sh
set -eu
cd "$(dirname "$0")/.."
mkdir -p .build
swiftc -parse Blot/*.swift BlotUITests/*.swift
swiftc Blot/Workspace.swift Blot/Protocol.swift Blot/Storage.swift Tests/main.swift -o .build/check
.build/check
swiftc Blot/Workspace.swift Blot/Protocol.swift Blot/Storage.swift Tests/History.swift -o .build/history
.build/history
swiftc Blot/Workspace.swift Blot/Protocol.swift Blot/Storage.swift Tests/StorageChecks.swift -o .build/storage
.build/storage
swiftc Blot/Workspace.swift Blot/Protocol.swift Blot/Inference.swift Tests/InferenceChecks.swift -o .build/inference
.build/inference
python3 Tests/Project.py
if [ "${1:-}" = "--live" ]; then .build/history --live; fi
