# Ledger — token-meter
stack: Swift / AppKit | toolchain: available
SCOREBOARD: done=1 self=3 unverified=0 blocked=0 todo=0

| ID | Title | Deps | Status | Attempts | Evidence | Last result |
|---|---|---|---|---|---|---|
| US-1 | Accurate local usage | none | done | 2 | evidence/US-1 | 34 tests + independent adversary pass |
| US-2 | Floating meter | US-1 | done-self | 1 | evidence/US-2 | 20 native checks, clean GitHub clone, visual render; physical interaction/fullscreen not exhaustively tested |
| US-3 | Live face, alerts, local coach, login startup | US-2 | done-self | 2 | evidence/US-3 | 65 logic + 27 native checks; installed v1.1.0 and startup job observed |
| US-4 | Dual providers and illustrated README | US-3 | done-self | 2 | evidence/US-4 | 78 logic + 16 bridge + 30 native checks, both live data feeds verified |

## Journal
Inspected p10 Tauri source and real Codex token_count shape. Using native AppKit to avoid a web runtime. Root git repository keeps app, notes and evidence together.
US-1 independent review found malformed numeric coercion; regression tests reproduced it and strict NSNumber validation fixed it. Independent recheck passed.
US-2 native panel, menu and manual input built, ad-hoc signed and tested. Recovery and geometry/preferences replay passed. Clean public GitHub clone passed documented test/build and live probe commands.
Installed in ~/Applications/Token Meter.app and launched on the Mac mini. Source pushed publicly with configured cindulasai author/committer identity. No personal log records or credentials published.
US-3: one-second default/migration and discovery, incremental reads with partial-line handling; fresh stat fixes cached URL metadata delays. Added eight native faces and a shocked alarm with cooldown, reduce-motion and reset guards.
Local coach derives prompt measurements and last-turn context/output/cache tips without model calls or persistent prompt text. Installed v1.1.0, enabled user-requested LaunchAgent, validated plist, observed startup job and running app. Native smoke now waits for reader readiness instead of assuming a two-second cold load.
US-4 added separate Claude controller/preferences/reader and coral starburst mascot; official status-line bridge preserves existing commands and settings. Live Code reports supplied context and account quotas. No credentials or real prompt/usage records committed.
Four documentation images use production rendering and labeled synthetic values. Rewrote README around purpose, setup, views, alert meaning, actionable prompt examples and source/privacy limits. Installed 1.2.0; login registration retains both widgets. Work was performed locally on the Mac mini without another model-driven review.
Clean archived source passed 78 logic and 16 bridge checks and built successfully outside the workspace. CoreGraphics confirmed two visible installed floating overlays; installed live probes confirmed both providers’ account data and valid signing/startup configuration.

## Impediments
No blocking impediments. Human judgment remains for feel/intuitiveness, physical dragging/right-clicks, and every macOS fullscreen application.
