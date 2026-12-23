# Token Meter

Free, open-source hobby project. No affiliation.

> **New in 2.0.1** · Both Codex and Claude keep your last verified **5H** and **WEEK** percentages on screen during retries. An orange **STALE 1m 15s** badge means the reading has been stale for one minute and fifteen seconds. Open **Usage details** for the last successful check and next retry.

**Codex and Claude usage, with a little personality.** Two tiny native macOS widgets keep reported usage visible while you work. Both show five-hour and weekly limits together, with a signed-in account label, source-check age, independent alerts, manual budgets, and a local prompt coach.

![Codex and Claude widgets with distinct faces. All illustrated percentages are demo values.](assets/overview.png)

## Why use it?

- **Notice usage before it surprises you.** Keep account quota or conversation context in view instead of digging through another window.
- **Read the mood at a glance.** Codex has a round mint companion; Claude has an original coral starburst companion. Both grow more concerned as either verified account limit increases. Partial or failed data does not get a calm summary face.
- **Catch rapid spending.** A shocked face and bright border draw attention to a sudden drop in remaining budget.
- **Improve the next request.** Local suggestions help you avoid long pasted dumps, repeated instructions, and unnecessary output. Generating advice spends no model tokens.

## Start in a minute

Requires **macOS 14+**, Xcode Command Line Tools with Swift, and Python 3 for the Claude connector and its tests. Builds for your Mac’s CPU architecture. The account readers require Python 3 and existing provider sign-ins: Codex CLI signed in with ChatGPT, and a Claude Code subscription sign-in stored in the macOS Keychain. No model API key, npm package, Rust toolchain, or web runtime is needed.

```sh
git clone https://github.com/cindulasai/token_meter.git
cd token_meter
bash launch.sh
```

The launcher builds, stops the older running copy, installs to `~/Applications/Token Meter.app`, verifies its signature, and starts that exact bundle. Both meters open near the bottom-right corner. Drag them independently. Run `git pull` and `bash launch.sh` to update; merely rebuilding a second copy is not enough.

**Sign in once:** use `codex login` for Codex and `claude auth login` for Claude Code if you have not already signed in. Quota checks use those existing accounts; no model inference requests are made. Confirm the account label/fingerprint in each meter. If desktop and CLI use different accounts, this meter represents the CLI sign-in, not an assumed shared account.

**Optional Claude context/coach feed:** right-click the Claude meter → **Connect Claude Code usage feed…** to retain context metadata alongside the local prompt coach. That bridge preserves the previous status line, but it is **not an authority for account quota**. Refreshing its cached JSON does not refresh account usage. [Claude’s status-line documentation](https://code.claude.com/docs/en/statusline) describes the session-data feed.

**Start automatically:** from the installed app, right-click → **Launch at login**. Enable this after copying the app to its final location. It starts both widgets after you sign in, and remains easy to switch off. On the author’s Mac mini this is already enabled.

## What you can see

![Both providers shown as percentage badges, compact meters, and detailed widgets. All data in this image is illustrative.](assets/modes.png)

| View | Best when you want… |
|---|---|
| Percentage badge | Both quota rows and source health; minimum **144 × 88 points**. Context/manual views can still shrink to 48 × 24. |
| Compact | Five-hour + weekly values, reset countdowns, account identity and health, with separate bars. |
| Detailed | Both exact reset times and the authenticated source, alongside the two quota rows. |

Choose **used** or **remaining**. The face always follows the amount **used**, so “10% remaining” gets a worried face rather than a happy one. Missing reports get a waiting face, not a fabricated zero.

Right-click either widget for measurement, size, theme, accent, transparency, font size, local context-scan interval, position lock, click-through, manual input, coach, and login startup. Preferences and manual budgets are independent between providers.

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

The five-hour and weekly windows have independent alert detectors. A quota reset, missing report, account/workspace change, conversation change, source switch, or manual budget edit starts a new baseline. Unchanged readings and a cooldown prevent repeated alarms. A falling *used* percentage is a reset/recovery, not a spending alarm. These alerts describe reported usage; they are not token-billing or dollar-cost estimates.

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

## Know when the data is trustworthy

![Codex with a fresh reading and a failed check, alongside Claude showing its last known percentages after 1m 15s stale. All values are illustrative.](assets/reliability.png)

| State | Meaning |
|---|---|
| **VERIFIED · Ns ago** | A successful authenticated account read supplied both windows. The age is the real acquisition time, not a file-write/repaint time. |
| **PARTIAL** | The provider supplied only part of the requested information. A missing window is **NOT SUPPLIED**, never a guessed zero. |
| **STALE** | Last known percentages stay visible until each window resets. The timer starts at the first failed check or when the last reading expires (15 seconds for Codex, 30 seconds for Claude), whichever comes first. |
| **RATE LIMITED** | The provider rejected a quota check. The app honors its retry delay and increases its cadence; it does not silently serve cached numbers as live. |
| **OFFLINE / SIGN IN / CHECK FAILED** | A fresh value cannot be verified. See Usage details for the reason and next check. |
| **RESET · WAIT** | A reported window expired. The app waits for the provider; it does not assume the reset means zero usage. |

The interface updates **every second**. Healthy authenticated account reads normally run every **5 seconds for Codex** and **15 seconds for Claude**. Server throttling increases these intervals. Polling the screen faster cannot make upstream accounting instant. Values are point-in-time provider reports: use the state and acquisition age, not the face alone, for decisions. There is no honest guarantee of universally “100% accurate instantaneous” accounting across upstream delays or outages.

## Where the numbers come from

| Source | Account-quota authority | Context and coaching |
|---|---|---|
| **Codex** | `account/rateLimits/read` from the authenticated local Codex app-server. Account IDs are checked against selected login metadata; managed/keychain configurations use an additional identified read. | Local Codex token/session events, labeled separately from account quota. |
| **Claude** | Authenticated `https://api.anthropic.com/api/oauth/usage`, bound to its account/profile and organization. The existing CLI owns credential refresh; this app never rotates the shared token. | Main Claude Code transcripts; optional status-line context feed. Subagents are excluded from the main-conversation view. |
| **Desktop / web activity** | Shared subscription allowance is reflected only when it belongs to the same account as the connected CLI sign-in. No browser scraping or desktop-prompt collection. | Desktop/web prompt bodies are not collected or coached. |
| **Your manual budget** | A personal used-token total / chosen limit; explicitly separate from official allowances. | Supports entries such as `250k` and `1.5m`. |

Codex’s [app-server protocol](https://developers.openai.com/codex/app-server) documents authenticated account-limit reads. Anthropic documents [shared usage limits](https://support.claude.com/en/articles/11647753-how-do-usage-and-length-limits-work). Claude’s OAuth usage endpoint is not a stable public API contract; failures or schema changes are surfaced instead of being guessed around.

Provider percentages are preserved in native state, including reported overage above 100%. Bars are clipped visually. Display text uses at most two decimal places; it does not imply more precision than the provider reports. Hover or open **Usage details** for the account, source, actual check time, reset dates, errors and next retry.


## Privacy and control

- No telemetry or model inference calls. Provider usage requests do go over the network to the provider using existing local sign-ins. Claude credentials are read through macOS Keychain into process memory and sent only to the fixed Anthropic HTTPS origin; cross-origin redirects are refused. Codex authentication is handled by its CLI; selected-account metadata is checked locally.
- The coach discards prompt text after measuring it; it writes no prompt history.
- The optional Claude context bridge stores allowlisted session metadata privately under `~/.claude/token-meter/status`. Replay writes preserve the content-observation timestamp and explicitly mark quota data unverified; account meters never use that cache as authoritative.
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

Optional local transcript checks require existing records (these do not verify account quotas):

```sh
bash builds/token-meter/app/test.sh --live
bash builds/token-meter/app/test.sh --live-claude
"builds/token-meter/app/dist/Token Meter.app/Contents/MacOS/TokenMeter" --probe
"builds/token-meter/app/dist/Token Meter.app/Contents/MacOS/TokenMeter" --probe-claude
"builds/token-meter/app/dist/Token Meter.app/Contents/MacOS/TokenMeter" --smoke
```

Native smoke requires a logged-in macOS GUI session, but uses synthetic account/context fixtures and separate preferences: it does not access sign-ins or spend model tokens. It exercises both quota rows, freshness/error states, independent window alerts, accessibility, recovery, manual input and the coach.

For explicit repeated live parity checks, using your existing sign-ins:

```sh
python3 builds/token-meter/app/Tests/quota_live_check.py --provider codex --samples 3
python3 builds/token-meter/app/Tests/quota_live_check.py --provider claude --samples 3
```

These compare the same authenticated response with the native display state, with usage values omitted from output. Stop another copy of the meter first to avoid duplicate provider polling. Native physical inspection may depend on computer-use permissions; tests are not a claim that every fullscreen application was manually exercised.

To regenerate the documentation images from the production renderer:

```sh
TOKEN_METER_DEMO_DIR="$PWD/assets" \
  "builds/token-meter/app/dist/Token Meter.app/Contents/MacOS/TokenMeter" --smoke
```

**Every README screenshot uses explicitly labeled demo values.** No personal usage or prompts are published.

Native Swift/AppKit; inspired by [p10 / PerfFloat](https://github.com/cindulasai/p10)’s tiny overlay and interaction model. Claude’s starburst companion is an original illustration inspired by its warm visual identity. [MIT license](LICENSE). Implementation notes and evidence: [`builds/token-meter`](builds/token-meter).
