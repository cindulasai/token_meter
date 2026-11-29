# Token Meter

A tiny native macOS Codex usage overlay, inspired by [p10 / PerfFloat](https://github.com/cindulasai/p10).

Floats above your windows, starts at bottom right, and resizes down to a **48 × 24-point percentage badge**. No API key, web runtime, package manager, or external dependency.

```sh
bash launch.sh
```

Requires macOS 14+ and Apple's Swift compiler (Xcode Command Line Tools). The built app is at `builds/token-meter/app/dist/Token Meter.app`; you can copy it to Applications and launch normally afterward.

- **Live Codex usage:** automatically reads account quota from local session logs. Choose weekly, short-window, or conversation-context percentage.
- **Your own budget:** set a token limit and used count, then add tokens manually. Accepts `250k` and `1.5m`.
- **Three views:** percentage only, compact progress bar, or detailed usage and reset time.
- **Every-second checks:** incremental log reads and one-second session discovery; Codex supplies new reports on its own schedule.
- **Expressive face:** happy, cool, focused, uneasy, worried, panic, exhausted, and waiting expressions follow used quota even in remaining mode.
- **Sudden-drop alarm:** a shocked, shaking face and orange border pulse for eight seconds when remaining budget drops ≥5 percentage points within a minute. The menu-bar warning stays for a minute. Sensitivity, motion, sound, and preview are on right-click; Reduce Motion is respected.
- **Live local coach:** right-click → Live token-saving coach for suggestions grounded in prompt size, pasted blocks, repetition, output limits, and reported context/output/cache usage. No model requests or additional tokens are spent.
- **Launch at login:** right-click to enable/disable; uses a per-user LaunchAgent.
- **Right-click properties:** measurement, used/remaining, size, theme, accent, opacity, font size, refresh rate, source folder, lock, always-on-top, hide, and click-through.
- **Recovery:** the menu-bar chart icon always exposes controls. Reopening the app restores a hidden or click-through meter.
- **Local:** settings and geometry persist; usage stays on your machine. No telemetry or network calls.

Drag the body to move, the lower-right corner to resize. Double-click switches compact / percentage-only. Option-scroll adjusts text size.

<img src="assets/expressions.png" width="390" alt="Eight usage expressions and the sudden-drop alarm face">

```sh
bash builds/token-meter/app/test.sh
bash builds/token-meter/app/build.sh
```

Account quota is the percentage reported by Codex, **not** a token-billing estimate. Context measures the most recently active conversation's last reported turn against its context window. Account and conversation reports update when Codex writes them; expired quota displays unavailable until a new report arrives. Manual budgets are separate from automatic reports. Missing short-window data is shown as unavailable.

The coach reads local user-message events to compute measurements, then discards prompt text. Suggestions use rules, not a model review, and token counts estimated from characters are approximate. Exact savings and account-quota impact cannot be inferred from prompt length. Full prompt text is neither displayed nor uploaded.

Native AppKit/Swift implements the p10-inspired minimal/compact/detailed interaction model and dark translucent palette; p10's Rust/Tauri system-monitor backend is not required for this Mac-only utility. Windows and Linux are outside this version's scope. Fullscreen and Spaces behavior can depend on the foreground application and macOS window policy.

Source and delivery notes: [`builds/token-meter`](builds/token-meter).
No credentials or personal usage records are included in this repository. See [app notes](builds/token-meter/app/README.md) for data-source details.
