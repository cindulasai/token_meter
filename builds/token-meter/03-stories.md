# Stories
| ID | Implements | Dependencies | Status |
|---|---|---|---|
| US-1 | F1, F4 validation | none | doing |
| US-2 | F2, F3, F4 entry, F5 | US-1 | todo |

## US-1 — Accurate local usage
Given Codex token-count JSONL, when parsed, then quota, context and total are correct without double-counting. Given malformed, missing, non-Codex or expired data, then show unavailable rather than invented usage. Given manual values, then only finite nonnegative totals and positive limits are accepted. Files: app/Sources/Usage.swift, app/Tests/main.swift, app/test.sh.
- [ ] Parser, context, quota and invalid-input oracles pass.
- [ ] Real local log probe returns a usage snapshot without reading credentials.

## US-2 — Floating meter
Given launch, then show a bottom-right floating panel with real usage. Given right click, then expose metric, mode, size, opacity, theme, refresh, manual entry and recovery controls. Given percentage mode, then resize to 48 × 24. Given drag/resize/relaunch, then retain geometry. Given absent logs or invalid input, then expose a useful status and preserve valid settings. Files: app/Sources/main.swift, app/build.sh, app/README.md.
- [ ] Native bundle builds and launches.
- [ ] Scenario replay and independent review recorded.
