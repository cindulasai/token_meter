# Token Meter · native macOS

Version 1.2 opens **Codex and Claude together**. Each owns a separate floating window, status icon, preferences domain, source reader, manual budget, alerts and coach. The main README contains illustrated setup and usage examples.

## Claude data and connector

Claude reads main-conversation JSONL under `~/.claude/projects` (or `$CLAUDE_CONFIG_DIR/projects`). Subagent directories are excluded. Fresh input, cache-creation input and cache-read input are added once. Transcripts establish last-turn counts, not subscription percentage or context size; those stay unavailable until the official status-line feed supplies them.

Right-click the Claude widget → Connect Claude Code usage feed, or run `python3 integrations/claude_bridge.py --install`. The bridge saves the previous status-line object, keeps unrelated settings and formatting, chains the original command with its original input, and requests one-second status-line refresh. It atomically writes only allowlisted context/quota counters, report time and session identity to private local JSON files. Invalid numeric fields are rejected. Its code is bundled as an app resource.

The installed bridge is under `~/.claude/token-meter/bridge.py`; run it with `--uninstall` to restore the original status line. Existing settings are backed up locally with private permissions. No settings or real usage feed files belong in this repository. Configuration is reversible and neither credentials nor auth APIs are used to obtain quota.

For the same subscription account, Claude Code’s reported account allowance can reflect shared desktop/web usage; the local prompt coach reads Code transcripts only. It does not scrape Claude desktop or browser prompts. Account snapshots still depend on Code receiving fresh upstream information. API-key sessions may have no subscription quota window. Each missing window is explicitly unavailable. Context is matched to its session; it is not silently borrowed from another active Code session.

The Claude mascot is an original coral starburst, rendered natively with the same expression states and alert motion as Codex’s separate round mascot. Both honor reduced motion.

From this directory:

```sh
bash test.sh
bash build.sh
open "dist/Token Meter.app"
```

macOS 14+, Swift compiler from Xcode Command Line Tools. No downloaded dependencies. `build.sh` creates an ad-hoc-signed app for the current CPU architecture. A downloaded build may require macOS's normal first-open confirmation because it is not Developer ID notarized.

## Controls

Right-click the widget or click its menu-bar chart icon for all properties. Drag the widget to move; drag its lower-right corner to resize. Double-click changes compact / percentage-only mode. Option-scroll adjusts text size. Resizes down to a readable 48 × 24-point badge; there is no claim of the smallest possible window. Text scales with the badge. Detailed fields are hidden automatically when the window is too small.

Always-on-top and all-Spaces behavior use a native floating panel. macOS fullscreen/exclusive applications can impose their own policies. Lock disables dragging/resizing; click-through lets input reach underlying apps and is intentionally reset on relaunch. Use the menu-bar icon or reopen the app to recover. Right-click → Launch at login enables/disables a per-user LaunchAgent. On this machine it was enabled at the user's request. This starts after GUI login, not before login; no root daemon is installed.

## Measurements and data

- Account automatic: longest account quota window reported by Codex (usually weekly). Short and weekly can also be selected explicitly. Window duration, rather than the names `primary` and `secondary`, determines which is which.
- Context: last reported conversation turn's total tokens divided by its reported context window. This is an approximation of reported conversation context, not account quota or remaining billing credit. Latest activity is selected by token-report timestamp across recent sessions.
- Manual: your entered tokens used / your entered token limit. Add tokens and Set manual usage & budget switch the meter to this mode. Counts are rounded to whole tokens; positive limits must round above zero. Invalid values are rejected without changing prior values; totals above the limit are retained while percentage is capped at 100.

Reads `~/.codex/sessions/**/*.jsonl`, or `$CODEX_HOME/sessions`, or a folder selected from the menu. Starts with bounded tails (4 MiB) from the 24 most recently modified files, then reads appended bytes incrementally, preserving partial JSONL records. Checks existing files and discovers new files every second by default. Very long tool output or unusually many simultaneous sessions may delay discovery of a report; a previously cached report is retained. Archived `.zst` sessions are not read. No `auth.json`, API credentials, prompts or responses are displayed or uploaded. The reader uses raw JSONL I/O buffers; after classification it retains token metadata and prompt measurements, not prompt text. There are no on-disk coach records.

Account percentages expire at the reported reset time and then show unavailable; the app never assumes a reset means zero usage. Without a reported reset time, a quota is accepted for at most one hour. Hover for the metric, last reset detail, and controls; Usage details shows the last report timestamp. Missing logs or windows show unavailable, not fabricated numbers. No network polling or token-spending requests are made.

Presentation settings and manual budget persist in UserDefaults domain `com.cindulasai.TokenMeter`. Smoke tests use a separate domain. Data-source paths are local preferences, not repository files.

## Expressive face and alerts

The face represents **used** percentage, even when the number shows remaining: happy <20%, cool <40%, focused <60%, uneasy <75%, worried <90%, panic <100%, knocked-out at 100%. Missing data shows a waiting face. Right-click to hide the face or disable animation. Native vector drawing stays legible at badge size.

A drop in **remaining** quota (a rise in used quota) of 5 percentage points within 60 seconds triggers an 8-second shocked-face shake and pulsing orange border. A menu-bar warning persists for 60 seconds. Choose 3/5/10pp sensitivity, optional sound, preview, or dismissal from right-click. A 30-second cooldown and unchanged-reading checks prevent repeated alarms. First reports, metric/source/session switches, quota resets, missing data, context compaction and manual budget edits establish a new baseline; they do not generate false spending alerts. Add-tokens within an already-selected manual budget is eligible for alerts. No OS notification permissions are needed. Reduce Motion uses a static highlight.

## Live token-saving coach

Right-click → Live token-saving coach opens a window refreshed along with local reports. It measures the latest local prompt's character/line count, long repeated lines, pasted-code/log indicators and simple output-budget phrases. Advice includes referencing files instead of pasting dumps, deduplicating instructions, giving a concise output contract, and using a compact handoff for unrelated tasks when conversation context is large. Last-turn input/output/cache advice is matched to the same conversation as the profiled prompt and may precede that prompt's response. It never treats conversation totals as the prompt's own token count.

Prompt estimates use roughly four characters per token; they are approximate, particularly for code and non-English text. These are transparent local rules rather than semantic prompt review. The coach makes no API/model requests and spends no extra tokens. It cannot promise exact savings or infer Codex quota accounting from cache ratio. The detailed meter and hover text surface the current leading tip; the coach window shows the actionable suggestions.

## Login startup

The toggle writes/removes `~/Library/LaunchAgents/com.cindulasai.TokenMeter.login.plist`, which runs `/usr/bin/open -g` on this app's bundle at GUI login. Enable it from the final installed location so the saved path stays valid. Moving or deleting the app requires re-enabling startup from its new location. Quit remains respected until the next login; there is no keep-alive restart loop.

## Verification

```sh
bash test.sh
bash test.sh --live
bash build.sh
"dist/Token Meter.app/Contents/MacOS/TokenMeter" --probe
"dist/Token Meter.app/Contents/MacOS/TokenMeter" --probe-claude
"dist/Token Meter.app/Contents/MacOS/TokenMeter" --smoke
```

`--live` and native smoke require existing local Codex reports. Unit tests use synthetic fixtures and work without a Codex account. Native smoke requires a logged-in macOS GUI session, exercises the actual window/modes/menu/manual budget and separate preferences, then exits. It does not test visual interaction in every fullscreen application.
