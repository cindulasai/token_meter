# Stories
| ID | Implements | Dependencies | Status |
|---|---|---|---|
| US-1 | F1, F4 validation | none | done |
| US-2 | F2, F3, F4 entry, F5 | US-1 | done-self |

## US-1 — Accurate local usage
Given Codex token-count JSONL, when parsed, then quota, context and total are correct without double-counting. Given malformed, missing, non-Codex or expired data, then show unavailable rather than invented usage. Given manual values, then only finite nonnegative totals and positive limits are accepted. Files: app/Sources/Usage.swift, app/Tests/main.swift, app/test.sh.
- [x] Parser, context, quota and invalid-input oracles pass: evidence/US-1/05-hardened.txt, independent adversary recheck.
- [x] Real local log probe returns a usage snapshot without reading credentials: evidence/US-1/03-live.txt and 05-hardened.txt.

## US-2 — Floating meter
Given launch, then show a bottom-right floating panel with real usage. Given right click, then expose metric, mode, size, opacity, theme, refresh, manual entry and recovery controls. Given percentage mode, then resize to 48 × 24. Given drag/resize/relaunch, then retain geometry. Given absent logs or invalid input, then expose a useful status and preserve valid settings. Files: app/Sources/main.swift, app/build.sh, app/README.md.
- [x] Native bundle builds and launches: evidence/US-2/05-recovery.txt and 06-clean-clone.txt; installed app process confirmed.
- [x] Native scenario replay: 20 checks in evidence/US-2/05-recovery.txt. Compact rendering visually inspected. Physical drag/context-menu interaction and every fullscreen application remain human checks, so this story is conservatively done-self.
