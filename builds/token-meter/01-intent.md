# Intent
[user] A small Codex usage meter that stays above windows, starts at bottom right, resizes, and exposes settings on right click.
[delegated] Native macOS, no dependencies, no credentials or network calls. Settings in UserDefaults; usage remains in Codex's local session files.

Scenarios:
1. Launch, see actual Codex account usage, inspect its source and reset time.
2. Right click, choose percentage only, resize to 48 × 24 points, drag, relaunch and retain settings.
3. Choose manual budget, set limit, add tokens, reject invalid input and retain valid totals.

Features: F1 read Codex quota/context/total usage; F2 tiny floating resizable window; F3 right-click modes, appearance, source and refresh controls; F4 manual token budget; F5 saved settings and recovery via menu bar.

Out of scope: other providers, cloud accounts, billing estimates, cross-platform packaging.
Narrowed superlative: “Resizes down to a readable 48 × 24-point badge”; no claim of smallest possible window.
Risks: Codex log format can change (show unavailable); stale quotas (show timestamp and expiry, never invent a reset); fullscreen apps (use native floating panel across Spaces; verify on this machine where possible).

Material assumptions: native Swift instead of Rust for a dependency-free Mac utility; usage percentage is reported account quota by default, with explicit context and manual-budget alternatives; no automatic startup unless enabled by user.
