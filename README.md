# Token Meter

**Codex and Claude usage, with a little personality.** Two tiny native macOS widgets keep reported usage visible while you work. Each has its own face, settings, alerts, manual budget, and local token-saving coach.

![Codex and Claude widgets with distinct faces. All illustrated percentages are demo values.](assets/overview.png)

## Why use it?

- **Notice usage before it surprises you.** Keep account quota or conversation context in view instead of digging through another window.
- **Read the mood at a glance.** Codex has a round mint companion; Claude has an original coral starburst companion. Both grow more concerned as the selected usage increases.
- **Catch rapid spending.** A shocked face and bright border draw attention to a sudden drop in remaining budget.
- **Improve the next request.** Local suggestions help you avoid long pasted dumps, repeated instructions, and unnecessary output. Generating advice spends no model tokens.

## Start in a minute

Requires **macOS 14+**, Xcode Command Line Tools with Swift, and Python 3 for the Claude connector and its tests. Builds for your Mac’s CPU architecture. No npm packages, Rust toolchain, web runtime, or API keys are required.

```sh
git clone https://github.com/cindulasai/token_meter.git
cd token_meter
bash launch.sh
```

Both meters open near the bottom-right corner. Drag them independently. The built app is at `builds/token-meter/app/dist/Token Meter.app`; copy it into Applications if you want a permanent location.

**Connect Claude Code once:** right-click the Claude meter → **Connect Claude Code usage feed…**. This adds a local status-line bridge, keeps existing status-line output, and backs up its previous configuration. Claude Code reloads settings automatically. Context and eligible account limits arrive after a Claude Code response; absent data stays unavailable. [Claude’s official status-line documentation](https://code.claude.com/docs/en/statusline) explains which accounts and fields are supported.

**Start automatically:** from the installed app, right-click → **Launch at login**. Enable this after copying the app to its final location. It starts both widgets after you sign in, and remains easy to switch off. On the author’s Mac mini this is already enabled.

## What you can see

![Both providers shown as percentage badges, compact meters, and detailed widgets. All data in this image is illustrative.](assets/modes.png)

| View | Best when you want… |
|---|---|
| Percentage badge | The smallest useful glance; freely resizes down to **48 × 24 points**. |
| Compact | Usage, provider identity, expression, and a progress bar. |
| Detailed | Reset information, clearly named token counts, and the current leading tip. |

Choose **used** or **remaining**. The face always follows the amount **used**, so “10% remaining” gets a worried face rather than a happy one. Missing reports get a waiting face, not a fabricated zero.

Right-click either widget for measurement, size, theme, accent, transparency, font size, refresh interval, position lock, click-through, manual input, coach, and login startup. Preferences and manual budgets are independent between providers.

| Gesture | Action |
|---|---|
| Drag the body | Move the widget. |
| Drag its lower-right corner | Resize. |
| Double-click | Switch compact / badge. |
| Option-scroll | Adjust text size. |
| Menu-bar chart / sun icon | Recover a hidden or click-through Codex / Claude widget. |
| Right-click → Show both meters | Restore both widgets. |

## Alerts that mean something

![Preview of the shocked Codex and Claude faces with bright alert borders. Demo values.](assets/alerts.png)

By default, spending **5 percentage points of the selected budget within 60 seconds** triggers eight seconds of face shaking and a pulsing orange border. A menu-bar warning stays for a minute. Choose 3/5/10-point sensitivity, optional sound, preview, or dismissal from right-click. Reduce Motion uses a static highlight.

A quota reset, missing report, conversation change, source switch, or manual budget edit starts a new baseline. Unchanged readings and a cooldown prevent repeated alarms. A falling *used* percentage is a reset/recovery, not a spending alarm. These alerts describe reported usage; they are not token-billing or dollar-cost estimates.

## Make the next prompt more efficient

![Local coach suggestions for a large conversation context and pasted content. Synthetic prompt measurements.](assets/coach.png)

Right-click → **Live token-saving coach…**. The window updates with local reports and explains the measurement behind each suggestion. It checks prompt size, pasted-block indicators, repeated long lines, output constraints, and the same conversation’s last reported input/output/cache usage.

Try these compact contracts:

| Instead of… | Try… |
|---|---|
| Pasting an entire file and a long build log | “Read `src/foo.swift`. Fix the failure in `test_bar`; inspect only the relevant log lines. Return a patch and a 3-line check summary.” |
| Repeating the project rules every turn | Put stable rules in `AGENTS.md` for Codex or `CLAUDE.md` for Claude; add only what changed in the next request. |
| Asking “explain everything” after every edit | “Show changed code, failing checks, and one remaining risk. Expand only if I ask.” |
| Continuing an unrelated task in a large thread | Start a new conversation with a short handoff: goal, relevant paths, decisions, and next check. Keep the thread when its context is still needed. |

The coach uses transparent local rules, **not semantic model review**. Character-based token estimates are approximate, especially for code and non-English text. Cached input has different accounting; the coach does not promise exact savings or infer subscription quota from token counts.

## Where the numbers come from

| Source | What the meter uses | What it does not assume |
|---|---|---|
| **Codex** | Local `~/.codex/sessions` token events: reported quota windows, latest context report, and cumulative session tokens. | No quota or reset is inferred from raw token totals. |
| **Claude Code** | Local `~/.claude/projects` main-conversation token records; the official status-line feed provides context size/percentage and account windows when available. | Raw transcripts do not establish context size or subscription quota. Last-turn counts are labeled separately from cumulative totals. |
| **Claude desktop / claude.ai** | For the same subscription account, these surfaces share usage limits with Claude Code. The connected Code feed supplies the reported account window. | Desktop/browser prompts are not collected or coached; account reporting refreshes when Claude Code supplies an update. |
| **Your budget** | A manually entered token total and limit for each provider; supports `250k` / `1.5m`. | A personal budget is not an official account allowance. |

Local files and new sessions are checked **every second** using incremental reads. Providers write their own reports on their own schedules; polling does not create fresh upstream usage. Account values expire at the reported reset. Hover or open **Usage details** for timestamps and source information. API-key Claude accounts may not supply subscription-limit windows; context and manual views remain available when their data exists.

For Claude, fresh input, cache creation, and cache reads are combined once; context uses the provider-reported percentage where present. Claude subagent transcripts are excluded from the main-conversation view. Account quota may cover more activity than the currently displayed conversation.

Anthropic documents the [shared usage limits across Claude products](https://support.claude.com/en/articles/11647753-how-do-usage-and-length-limits-work). Use the same subscription account in Claude Code to observe that shared allowance. This does not provide a separate breakdown of desktop versus Code consumption, and an idle Code session may not receive fresh account information after desktop activity.

## Privacy and control

- All analysis runs locally. No telemetry, model requests, or credential reads.
- The coach discards prompt text after measuring it; it writes no prompt history.
- The Claude bridge stores only allowlisted usage metadata and session identity in private local files under `~/.claude/token-meter/status`.
- Existing Claude settings and status-line output are preserved. To disconnect and restore the original status line:

```sh
python3 ~/.claude/token-meter/bridge.py --uninstall
```

The app uses a per-user LaunchAgent for optional login startup. Quit stays respected; there is no keep-alive restart loop. Fullscreen and Spaces behavior can vary with the foreground application and macOS window policy.

## Verify or develop

```sh
bash builds/token-meter/app/test.sh
bash builds/token-meter/app/build.sh
```

Optional live checks require existing local records:

```sh
bash builds/token-meter/app/test.sh --live
bash builds/token-meter/app/test.sh --live-claude
"builds/token-meter/app/dist/Token Meter.app/Contents/MacOS/TokenMeter" --probe
"builds/token-meter/app/dist/Token Meter.app/Contents/MacOS/TokenMeter" --probe-claude
"builds/token-meter/app/dist/Token Meter.app/Contents/MacOS/TokenMeter" --smoke
```

Native smoke requires a logged-in macOS GUI session. It uses separate preferences and exercises both widgets, resizing, recovery, manual entry, alerts, and the coach. Synthetic fixtures test the Claude bridge’s preservation and privacy behavior. Physical dragging and every fullscreen application still benefit from a human check.

To regenerate the documentation images from the production renderer:

```sh
TOKEN_METER_DEMO_DIR="$PWD/assets" \
  "builds/token-meter/app/dist/Token Meter.app/Contents/MacOS/TokenMeter" --smoke
```

**Every README screenshot uses explicitly labeled demo values.** No personal usage or prompts are published.

Native Swift/AppKit; inspired by [p10 / PerfFloat](https://github.com/cindulasai/p10)’s tiny overlay and interaction model. Claude’s starburst companion is an original illustration inspired by its warm visual identity. [MIT license](LICENSE). Implementation notes and evidence: [`builds/token-meter`](builds/token-meter).
