# Token Meter 2.0.1 · Codex and Claude quota widgets

The root README contains illustrated setup, source/freshness rules and limitations. Account quotas now come **only from authenticated provider reads**. Historical logs/status-line caches remain separate context/coach sources.

![Codex and Claude five-hour and weekly meters](../../../assets/modes.png)

Each widget displays **5H** and **WEEK** together. An orange **STALE** badge counts seconds and minutes from the first failed check or freshness expiry, whichever comes first. The last verified percentages stay visible until their respective resets. Stale readings cannot trigger spending alerts. A new authenticated report replaces the previous snapshot.

## Run and verify

From this directory:

```sh
bash test.sh
bash build.sh
"dist/Token Meter.app/Contents/MacOS/TokenMeter" --smoke
```

From the repository root, `bash launch.sh` builds, quits older copies, installs to `~/Applications/Token Meter.app`, verifies signing, and launches that bundle. `--version` reports the installed version. Startup remains a per-user LaunchAgent pointing to the installed bundle.

Requires macOS 14+, Swift/Xcode Command Line Tools, Python 3, and existing provider sign-ins. Codex CLI must be installed or bundled in ChatGPT/Codex. Claude account reads use the default Claude Code OAuth credential in macOS Keychain; a custom `CLAUDE_CONFIG_DIR` is rejected rather than silently using another account. Credentials are never logged, stored by this app, rotated, or forwarded across redirects.

## Data paths

- `integrations/quota_monitor.py` owns authenticated account reads. Codex uses JSON-RPC `account/rateLimits/read`; Claude uses its first-party OAuth profile/usage endpoints. Claude is normally polled every 15 seconds and Codex every 5, with adaptive backoff and `Retry-After` handling. OAuth usage is not a stable public Claude API contract.
- `Sources/LiveQuota.swift` validates provider, source, account identity, timestamp, both independent window fields and expiry. Freshness expires after 15 seconds for Codex and 30 seconds for Claude. A future reset is not freshness.
- `Sources/AccountView.swift` renders both windows, separate bars/reset times, actual acquisition age and account label/fingerprint. Screen-reader values include both rows. Missing windows never become zero. Overage values are retained; only bars are clipped.
- The native presentation timer runs every second independently of quota network work or local transcript scanning. Each window has a separate alert detector keyed to account and reset period.
- `Usage.swift` / `Claude.swift` read local context/token records for context and coaching only. They cannot overwrite live account quotas.
- `claude_bridge.py` is optional for context. Its cache declares `unverified_session_cache`, with `written_at` separate from content observation time. Replayed snapshots never renew their observation time.

## Tests

`test.sh` runs synthetic native parsers/state, independent Python source normalization/security/backoff tests, and the context bridge's privacy/preservation/restore checks. It never accesses live sign-ins. `--smoke` uses isolated fixture preferences without live credentials.

Opt-in live comparisons (build the `.build/usage-tests` oracle with `test.sh` first):

```sh
python3 Tests/quota_live_check.py --provider codex --samples 3
python3 Tests/quota_live_check.py --provider claude --samples 3
```

The exact authenticated helper event is passed to native state and compared, not a later response whose quota may legitimately have changed. Output omits real account values. Avoid duplicate meter processes while doing live checks. Provider throttling is a real failure state, not a reason to bypass retry restrictions.

For temporary installed-GUI diagnostics, launch the built app with `TOKEN_METER_DIAGNOSTICS=/private/path`. Each provider writes a private 0600 JSON status file containing account fingerprint, source time, rendered row labels and errors; it contains no credential or prompt text. This feature is opt-in and off by default. `Tests/runtime_acceptance.py` observes these files without calling providers, checks one-second presentation ticks and source-to-label parity, and checks stale labels against the last report and rejects percentages without a source. Do not commit personal diagnostic files.

## Accuracy boundary

The meter can faithfully reproduce a provider response and show its age. It cannot force immediate server accounting or guarantee correct unseen values during an outage. A verified response describes the connected CLI account, which must match any desktop/web account you want to monitor. Claude's direct account endpoint can reflect shared subscription usage without reading desktop/browser prompt text. Display is rounded to at most two decimal places; raw values remain intact in native state.

Both quota rows need at least 144 × 88 points; shrinking account views to a 48 × 24 number would hide critical information. Context/manual modes retain the earlier small badge sizes. Native fullscreen policies vary by application.
