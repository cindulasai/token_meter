# Account quota reliability repair

User reports that stale/mismatched quota values are making the meters unreliable. Treat account quota correctness as the primary product requirement; preserve local coach/context views as separate secondary features.

## Reproduced root causes

- Claude status-line invocations replay cached account percentages from concurrent sessions and overwrite `recorded_at` with invocation time. New file time is not new provider usage.
- Codex log discovery mixes historical sessions/accounts, and its newest nonempty quota array can hide/drop individual windows.
- Future reset time was incorrectly treated as proof that an old observation is current.
- Default UI exposes only the longest quota window. Five-hour and weekly limits must both be visible.
- Earlier tests proved parsing/window behavior, not equality with a freshly authenticated provider response.

## Repair and verification

- [x] Write regression tests for authenticated live snapshots, identity, freshness, missing/expired windows, errors/backoff, and unchanged source observations.
- [x] Use Codex's `account/rateLimits/read` RPC for the signed-in CLI account, not historical JSONL quotas.
- [x] Query Claude's authenticated account usage endpoint using the existing CLI credential held locally. Never log/store tokens, forward credentials across redirects, or refresh/overwrite CLI credentials.
- [x] Independent quota worker: one-second presentation, nominal five-second Codex / fifteen-second Claude authenticated refresh, with adaptive backoff, and visible source time/backoff. No model inference calls. Honor provider rate limits.
- [x] Show weekly + five-hour values and reset times together; display identity, stale/offline/auth states; alert on either window with identity/reset guards.
- [x] Stop treating status-line replay timestamps as freshness; keep context/coach metadata separate.
- [x] Test exact parity from captured in-memory provider responses through the native state/parser; fake clocks/HTTP/RPC for failures; perform repeated live reads and independent review.
- [x] Replace the installed app, preserve startup, update honest README/screenshots and push the verified repair.

Accuracy boundary: the meter can faithfully show an authenticated provider response and its acquisition age. It cannot guarantee that a provider has accounted for every in-flight token instantly. Never describe stale local history as live quota or promise universal 100% real-time accuracy.

## Completed acceptance

Initial sustained five-second Claude polling hit a real HTTP 429. The first 65-second GUI observation therefore did not pass Claude's repeated-read criterion; this failed evidence is retained. After conservative cadence/backoff, a 95-second installed-GUI observation passed: Codex 20 authenticated reports, Claude 5, 95 native presentation ticks each, exact source-to-rendered-label parity, no degraded states during that final window. Offline/stale/rate-limit/freshness/identity/overage/AX regressions are covered separately. The computer-use native inspector was unavailable; this is not claimed as an independent physical GUI inspection.
