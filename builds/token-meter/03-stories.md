# Stories
| ID | Implements | Dependencies | Status |
|---|---|---|---|
| US-1 | F1, F4 validation | none | done |
| US-2 | F2, F3, F4 entry, F5 | US-1 | done-self |
| US-3 | F6, F7, F8, F9 | US-2 | done-self |

## US-1 — Accurate local usage
Given Codex token-count JSONL, when parsed, then quota, context and total are correct without double-counting. Given malformed, missing, non-Codex or expired data, then show unavailable rather than invented usage. Given manual values, then only finite nonnegative totals and positive limits are accepted. Files: app/Sources/Usage.swift, app/Tests/main.swift, app/test.sh.
- [x] Parser, context, quota and invalid-input oracles pass: evidence/US-1/05-hardened.txt, independent adversary recheck.
- [x] Real local log probe returns a usage snapshot without reading credentials: evidence/US-1/03-live.txt and 05-hardened.txt.

## US-2 — Floating meter
Given launch, then show a bottom-right floating panel with real usage. Given right click, then expose metric, mode, size, opacity, theme, refresh, manual entry and recovery controls. Given percentage mode, then resize to 48 × 24. Given drag/resize/relaunch, then retain geometry. Given absent logs or invalid input, then expose a useful status and preserve valid settings. Files: app/Sources/main.swift, app/build.sh, app/README.md.
- [x] Native bundle builds and launches: evidence/US-2/05-recovery.txt and 06-clean-clone.txt; installed app process confirmed.
- [x] Native scenario replay: 20 checks in evidence/US-2/05-recovery.txt. Compact rendering visually inspected. Physical drag/context-menu interaction and every fullscreen application remain human checks, so this story is conservatively done-self.

## US-3 — Live expressive usage and savings coach
Given local records change, one-second incremental polling and discovery refresh usage and prompt measurements. Given valid usage, eight expressions map consistently to used percentage. Given remaining budget drops ≥5pp in 60 seconds, show an eight-second face/border alarm and minute-long menu-bar marker; reset/switch/missing/stale samples do not create false alarms. Given prompt measurements, provide actionable local suggestions without API calls, preserving user privacy. Given explicit startup authorization, install and bootstrap a valid per-user LaunchAgent for the installed bundle.
- [x] 65 logic checks including partial JSONL, new-session discovery, mood thresholds, alert cooldown/reset guards, and measured prompt advice: evidence/US-3/01-logic.txt.
- [x] 27 native checks including one-second timer/migration, manual drop → alarm, remaining-mode face semantics, alert preview/dismissal and live coach: evidence/US-3/02-native.txt.
- [x] Face grid, smallest badge and alarm rendering visually inspected; only synthetic face grid published.
- [x] Installed/relaunched v1.1.0, startup plist validated and LaunchAgent bootstrapped: evidence/US-3/03-startup.txt. Next-login behavior was configured and job launch observed; no logout/reboot performed.
Files: app/Sources/Usage.swift, Coach.swift, Face.swift, Startup.swift, main.swift, app/Tests/main.swift, app/build.sh, app/test.sh, app/README.md.
