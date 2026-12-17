#!/bin/bash
set -eu
cd "$(dirname "$0")"
mkdir -p .build
swiftc -swift-version 5 -module-cache-path "$PWD/.build/cache" -O -whole-module-optimization Sources/{Stitch,Demo,Capture,Editor}.swift Tests/main.swift -o .build/tests
.build/tests "$@"
