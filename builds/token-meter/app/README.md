# Token Meter · native macOS

From this directory:

```sh
bash test.sh
bash build.sh
open "dist/Token Meter.app"
```

macOS 14+, Swift compiler from Xcode Command Line Tools. No downloaded dependencies. `build.sh` creates an ad-hoc-signed app for the current CPU architecture. A downloaded build may require macOS's normal first-open confirmation because it is not Developer ID notarized.

## Controls

Right-click the widget or click its menu-bar chart icon for all properties. Drag the widget to move; drag its lower-right corner to resize. Double-click changes compact / percentage-only mode. Option-scroll adjusts text size. Resizes down to a readable 48 × 24-point badge; there is no claim of the smallest possible window. Text scales with the badge. Detailed fields are hidden automatically when the window is too small.

Always-on-top and all-Spaces behavior use a native floating panel. macOS fullscreen/exclusive applications can impose their own policies. Lock disables dragging/resizing; click-through lets input reach underlying apps and is intentionally reset on relaunch. Use the menu-bar icon or reopen the app to recover. Startup at login is optional through macOS System Settings → General → Login Items; the app does not enable startup automatically.

## Measurements and data

- Account automatic: longest account quota window reported by Codex (usually weekly). Short and weekly can also be selected explicitly. Window duration, rather than the names `primary` and `secondary`, determines which is which.
- Context: last reported conversation turn's total tokens divided by its reported context window. This is an approximation of reported conversation context, not account quota or remaining billing credit. Latest activity is selected by token-report timestamp across recent sessions.
- Manual: your entered tokens used / your entered token limit. Add tokens and Set manual usage & budget switch the meter to this mode. Counts are rounded to whole tokens; positive limits must round above zero. Invalid values are rejected without changing prior values; totals above the limit are retained while percentage is capped at 100.

Reads `~/.codex/sessions/**/*.jsonl`, or `$CODEX_HOME/sessions`, or a folder selected from the menu. Reads bounded tails (4 MiB) from the 24 most recently modified files, caches them, and discovers new files every 20 seconds. Very long tool output or unusually many simultaneous sessions may delay discovery of a report; a previously cached report is retained. Archived `.zst` sessions are not read. No `auth.json`, API credentials, prompts or responses are displayed or uploaded. The reader encounters raw JSONL bytes while searching for token events; it retains only parsed token metadata in memory.

Account percentages expire at the reported reset time and then show unavailable; the app never assumes a reset means zero usage. Without a reported reset time, a quota is accepted for at most one hour. Hover for the metric, last reset detail, and controls; Usage details shows the last report timestamp. Missing logs or windows show unavailable, not fabricated numbers. No network polling or token-spending requests are made.

Presentation settings and manual budget persist in UserDefaults domain `com.cindulasai.TokenMeter`. Smoke tests use a separate domain. Data-source paths are local preferences, not repository files.

## Verification

```sh
bash test.sh
bash test.sh --live
bash build.sh
"dist/Token Meter.app/Contents/MacOS/TokenMeter" --probe
"dist/Token Meter.app/Contents/MacOS/TokenMeter" --smoke
```

`--live` and native smoke require existing local Codex reports. Unit tests use synthetic fixtures and work without a Codex account. Native smoke requires a logged-in macOS GUI session, exercises the actual window/modes/menu/manual budget and separate preferences, then exits. It does not test visual interaction in every fullscreen application.
