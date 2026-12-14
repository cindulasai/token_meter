# Ledger — token-meter
stack: Swift / AppKit | toolchain: available
SCOREBOARD: done=1 self=4 unverified=0 blocked=0 todo=0

| ID | Title | Deps | Status | Attempts | Evidence | Last result |
|---|---|---|---|---|---|---|
| US-1 | Accurate local usage | none | done | 2 | evidence/US-1 | 34 tests + independent adversary pass |
| US-2 | Floating meter | US-1 | done-self | 1 | evidence/US-2 | 20 native checks, clean GitHub clone, visual render; physical interaction/fullscreen not exhaustively tested |
| US-3 | Live face, alerts, local coach, login startup | US-2 | done-self | 2 | evidence/US-3 | 65 logic + 27 native checks; installed v1.1.0 and startup job observed |
| US-4 | Dual providers and illustrated README | US-3 | done-self | 2 | evidence/US-4 | Historical 1.2 verification; its quota reliability assumptions were invalidated by US-5 audit |
| US-5 | Authenticated quota reliability repair | US-4 | done-self | 3 | evidence/US-5 | Real provider API/RPC values; both windows; live parity; 95s installed-GUI acceptance; independent read-only review |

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

## 2026-12-13 reliability audit

The user correctly reported that 1.x quota values were unreliable. Old tests proved parsers/UI methods, not current authenticated source parity. Claude status replay timestamps could look fresh despite stale/mismatched quotas; Codex logs mixed historical accounts/windows; default display hid one limit. Those claims are superseded by 2.0.

US-5 uses authenticated Codex account RPC and Claude account/profile usage requests, existing local sign-ins, explicit identity/freshness/expiry, both windows, failure hiding, one-second UI updates, independent alerts, retry/backoff and source acquisition times. Session/context caches are no longer account authorities. The update launcher now replaces older running copies instead of reactivating them.

Initial Claude polling hit real429 throttling. Final healthy baseline is Codex5s/Claude15s with adaptive server-safe backoff; freshness expires at15s/30s. A first65s check failed Claude repeated reads, then a95s installed-GUI run passed Codex20 and Claude5 distinct authenticated reports plus95ticks each and exact rendered-label parity. Read-only independent review found no remaining reproducible blocker after fixes. Native physical computer-use inspection was unavailable. No universal instantaneous100% claim is made; data is point-in-time provider reporting.
