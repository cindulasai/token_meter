#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
mkdir -p .build
swiftc Sources/Usage.swift Sources/Coach.swift Sources/Claude.swift Tests/main.swift -o .build/usage-tests
.build/usage-tests "$@"
python3 Tests/bridge_test.py
