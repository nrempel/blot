#!/bin/sh
set -eu
cd "$(dirname "$0")/.."
mkdir -p .build
# shellcheck disable=SC2046
swiftc -whole-module-optimization -O \
    $(scripts/portable-files.sh) \
    scripts/benchmark.swift -o .build/benchmark
.build/benchmark "$@"
