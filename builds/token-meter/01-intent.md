# Intent
[user] A small Codex usage meter that stays above windows, starts at bottom right, resizes, and exposes settings on right click.
[delegated] Native macOS, no dependencies, no credentials or network calls. Settings in UserDefaults; usage remains in Codex's local session files.

Scenarios:
1. Launch, see actual Codex account usage, inspect its source and reset time.
2. Right click, choose percentage only, resize to 48 × 24 points, drag, relaunch and retain settings.
3. Choose manual budget, set limit, add tokens, reject invalid input and retain valid totals.

Features: F1 read Codex quota/context/total usage; F2 tiny floating resizable window; F3 right-click modes, appearance, source and refresh controls; F4 manual token budget; F5 saved settings and recovery via menu bar.

[user, follow-up] F6 one-second local refresh with expressive faces; F7 noticeable sudden spending alerts; F8 live token-saving prompt advice; F9 launch at login, enabled on this machine. [delegated] Native vector expressions; 5pp/min remaining-budget drop threshold with reset guards; coach uses local rules and stores measurements rather than prompt text. Public source remains authorized.

[user, follow-up] F10 show Codex and Claude together with distinct Claude expressions and realistic reported values; F11 publish an intuitive illustrated README explaining why/what/how and practical user value. [delegated] Two independent widgets; Claude’s official local status-line feed for account/context, main-transcript profiling for Code prompts. Desktop/web shared account allowance may be represented by the Code feed, while desktop/web prompts are outside collection scope. Documentation images use explicitly labeled synthetic values rendered by production code.

## 2026-12-13 superseding reliability requirement

[user] Account quotas must be dependable, both five-hour and weekly limits visible and promptly updated, without misleading stale values. Earlier session/cache quota assumptions above are superseded: authenticated Codex account RPC and Claude account/profile usage reads now supply quotas. Existing CLI credentials are used locally for those first-party requests; no model inference is requested and the shared credentials are never rotated by this app. [delegated] One-second presentation, provider-safe polling/backoff (healthy baseline Codex5s / Claude15s), explicit source identity/acquisition age, freshness expiry15s/30s, and failure/partial/reset states that do not invent percentages. Universal instantaneous100% accounting is not promised; the measurable criterion is exact agreement with the same authenticated provider response and honest availability. Actual installed-GUI acceptance passed95s with20Codex and5Claude acquisitions,95ticks each, exact labels and no degraded states in that final interval.

Out of scope: other providers, cloud accounts, billing estimates, cross-platform packaging.
Narrowed superlative: “Resizes down to a readable 48 × 24-point badge”; no claim of smallest possible window.
Risks: Codex log format can change (show unavailable); stale quotas (show timestamp and expiry, never invent a reset); fullscreen apps (use native floating panel across Spaces; verify on this machine where possible).

Material assumptions: native Swift instead of Rust for a dependency-free Mac utility; usage percentage is reported account quota by default, with explicit context and manual-budget alternatives; no automatic startup unless enabled by user.
