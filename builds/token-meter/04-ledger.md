# Ledger — token-meter
stack: Swift / AppKit | toolchain: available
SCOREBOARD: done=1 self=1 unverified=0 blocked=0 todo=0

| ID | Title | Deps | Status | Attempts | Evidence | Last result |
|---|---|---|---|---|---|---|
| US-1 | Accurate local usage | none | done | 2 | evidence/US-1 | 34 tests + independent adversary pass |
| US-2 | Floating meter | US-1 | done-self | 1 | evidence/US-2 | 20 native checks, clean GitHub clone, visual render; physical interaction/fullscreen not exhaustively tested |

## Journal
Inspected p10 Tauri source and real Codex token_count shape. Using native AppKit to avoid a web runtime. Root git repository keeps app, notes and evidence together.
US-1 independent review found malformed numeric coercion; regression tests reproduced it and strict NSNumber validation fixed it. Independent recheck passed.
US-2 native panel, menu and manual input built, ad-hoc signed and tested. Recovery and geometry/preferences replay passed. Clean public GitHub clone passed documented test/build and live probe commands.
Installed in ~/Applications/Token Meter.app and launched on the Mac mini. Source pushed publicly with configured cindulasai author/committer identity. No personal log records or credentials published.

## Impediments
No blocking impediments. Human judgment remains for feel/intuitiveness, physical dragging/right-clicks, and every macOS fullscreen application.
