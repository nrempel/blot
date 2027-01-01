#!/bin/sh
set -eu
cd "$(dirname "$0")/.."
mkdir -p .build
swiftc -whole-module-optimization -O \
    Blot/Identity.swift Blot/ShareInbox.swift Blot/Documentation.swift Blot/DocumentImport.swift \
    Blot/Results.swift Blot/Brief.swift Blot/Workspace.swift Blot/Protocol.swift Blot/Session.swift \
    Blot/Storage.swift Blot/Inference.swift Blot/Store.swift \
    scripts/benchmark.swift -o .build/benchmark
.build/benchmark "$@"
