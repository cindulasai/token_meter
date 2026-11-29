# Implementation plan
1. US-1: write failing parser/budget tests; implement Foundation usage model, bounded log reader, validation; run tests and real local probe.
2. US-2: implement AppKit floating panel and drawing, native menus, preferences and manual entry; bundle and launch; replay three scenarios, independently review, publish.

Architecture: local Codex JSONL → bounded cached reader → usage snapshot → selected metric → AppKit drawing. UserDefaults owns presentation and manual budget. Menu bar restores hidden/locked overlay. No server.
Files: app/Sources/Usage.swift, app/Sources/main.swift, app/Tests/main.swift, app/build.sh, app/test.sh, app/README.md.
Contracts: malformed lines ignored; missing data remains nil; only Codex rate limits accepted; percentages clamp to 0...100; context uses last input + output / model context; cumulative tokens count cached/reasoning only once.
Verification: assert-based Swift tests for parser, expiry, manual validation; --probe on real logs; native UI smoke and screenshot where accessible; build artifact and clean-copy build.
