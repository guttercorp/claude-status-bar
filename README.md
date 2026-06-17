# claude-status-bar

> An accurate, two-line status bar for [Claude Code](https://code.claude.com) — real context window, real cost, and real rate-limit budget at a glance.

[![License: MIT](https://img.shields.io/badge/License-MIT-yellow.svg)](LICENSE)
![Shell](https://img.shields.io/badge/shell-bash%20%2B%20python3-1f425f.svg)
![Claude Code](https://img.shields.io/badge/for-Claude%20Code-d97757.svg)

Claude Code lets you replace its footer with a custom **status line** — a script that receives a JSON snapshot of the session on `stdin` and prints whatever you want. Most community status bars *re-derive* context usage by scraping `~/.claude/projects/*.jsonl` and *estimate* cost from a hard-coded price table. Both drift from reality.

`claude-status-bar` does the opposite: it reads the **authoritative** values Claude Code already hands you — the true context-window size for the active model, the real `used_percentage`, the real session cost, and (on Pro/Max) your live rate-limit windows.

```
● 28K/200K [██░░░░░░░░░░░░░░░░░░] 14% · opus · high
5h 24% · 7d 41% · 5h reset 24m · $0.34 sess
```

When you get close to a rate limit (where extra usage starts costing you), the budget line warns you:

```
⚡ LIMITE · 5h 96% · 7d 55% · 5h reset 24m · $0.88 sess      # 95%+  → about to hit the wall
⚡ CREDITO EXTRA · 5h 100% · 7d 67% · 5h reset 11m · $1.20 sess   # 99%+  → burning extra credit now
```

## Why

| Common status bars | claude-status-bar |
| --- | --- |
| Guess the context window from a static per-model table | Use `context_window.context_window_size` — correct for the model, effort, and 1M beta |
| Re-parse JSONL transcripts to count tokens | Use `context_window.used_percentage` / `current_usage` directly |
| Multiply tokens by a hard-coded price list | Use Claude Code's own `cost.total_cost_usd` |
| No notion of your plan's quota | Show real `rate_limits` (5h / 7d) with reset countdown and overage flag |

## Features

- **True context bar** — `used / window` for the *actual* model (200K, 1M, …), never a fixed guess.
- **Effort-aware** — shows the live `effort.level` when the model exposes it.
- **Real rate-limit budget** — 5-hour and 7-day window usage, color-coded, with a countdown to the binding window's reset.
- **Overage warning** — a two-stage flag (`⚡ LIMITE` at 95%, `⚡ CREDITO EXTRA` at 99%) tells you *before* and *when* you start spending pay-as-you-go credit.
- **Real session cost** — Claude Code's own estimate, not a fabricated one.
- **Graceful fallback** — works on pay-as-you-go API (no `rate_limits`) and degrades cleanly when fields are missing.
- **Zero dependencies** beyond `bash` + `python3` (both preinstalled on macOS/Linux).

## Requirements

- Claude Code v2.1+ (the `context_window` / `rate_limits` stdin fields).
- `python3` and `bash` on `PATH`.

## Install

### Quick (curl)

```bash
curl -fsSL https://raw.githubusercontent.com/guttercorp/claude-status-bar/main/install.sh | bash
```

The bar appears at the bottom of Claude Code within ~15s. No restart needed.

### Via Claude Code

Paste this into any Claude Code session:

```
Install the claude-status-bar status line from
https://github.com/guttercorp/claude-status-bar — run its installer:
`curl -fsSL https://raw.githubusercontent.com/guttercorp/claude-status-bar/main/install.sh | bash`
Then show me the bar by piping a sample session JSON through ~/.claude/claude-status-bar.sh.
```

### Manual (clone)

```bash
git clone https://github.com/guttercorp/claude-status-bar.git
cd claude-status-bar
./install.sh
```

The installer writes `~/.claude/claude-status-bar.sh` and adds a `statusLine` entry to `~/.claude/settings.json`, preserving every other key. If your `settings.json` is invalid JSON it aborts instead of overwriting it.

## Reading the bar

### Line 1 — context

```
● 28K/200K [██░░░░░░░░░░░░░░░░░░] 14% · opus · high
│   │   │        │              │      │
│   │   │        │              │      └ effort level
│   │   │        │              └ active model
│   │   │        └ % of the window filled
│   │   └ visual bar (20 cells, 1 cell = 5%)
│   └ true window size for this model
└ tokens currently in the window (input + cache read + cache create)
```

The dot color tracks how full the context is: `●` green `<40%`, `◐` yellow `40–60%`, `◑` red `60–75%`, `⚠` bright red `≥75%` (near auto-compact — consider clearing).

### Line 2 — budget

```
⚡ LIMITE · 5h 96% · 7d 55% · 5h reset 24m · $0.88 sess
   │          │        │        │              │
   │          │        │        │              └ this session's cost estimate
   │          │        │        └ countdown to the binding window's reset
   │          │        └ 7-day rolling window usage
   │          └ 5-hour rolling window usage
   └ credit flag (only shown near the limit)
```

- **5h / 7d** are Claude Code's rolling rate-limit windows (Pro/Max). Each is colored green `<60%`, yellow `60–85%`, red `≥85%`.
- **Flag:** none below 95% · `⚡ LIMITE` at ≥95% (heads-up) · `⚡ CREDITO EXTRA` at ≥99% (you're now using pay-as-you-go credit).
- **reset** shows the time until the *most constrained* window frees up (`24m`, `2h11m`, `3d22h`).
- **$ sess** is `cost.total_cost_usd` for the current session only. On a subscription it's notional (you don't pay it directly) but it's a useful spend-rate gauge.

> **Note:** your remaining pay-as-you-go credit *balance* (e.g. €/$ left) is **not** exposed to status lines — it lives in account billing. This bar tells you *when* you start spending extra, not *how much* is left.

## How it works

Claude Code pipes a JSON object to the `statusLine` command on every refresh. This script reads it via `stdin` and uses these fields:

| Field | Used for |
| --- | --- |
| `model.display_name` / `model.id` | model label |
| `effort.level` | effort label (when present) |
| `context_window.context_window_size` | the `/NNNK` denominator |
| `context_window.used_percentage` | bar fill + dot color |
| `context_window.current_usage.*` | tokens-in-window count |
| `cost.total_cost_usd` | session cost |
| `rate_limits.five_hour.{used_percentage,resets_at}` | 5h budget + reset |
| `rate_limits.seven_day.{used_percentage,resets_at}` | 7d budget + reset |

See [Claude Code's status line docs](https://code.claude.com/docs/en/statusline) for the full schema.

## Configuration

Open `~/.claude/claude-status-bar.sh` and tweak the constants near the budget section:

```python
OVERAGE_THRESHOLD = 99.0   # ⚡ CREDITO EXTRA flag
WARN_THRESHOLD    = 95.0   # ⚡ LIMITE flag
```

Color thresholds live in `color_pct()` (rate limits) and the `pct` ladder (context dot). The whole script is ~120 lines and self-contained.

## Uninstall

```bash
curl -fsSL https://raw.githubusercontent.com/guttercorp/claude-status-bar/main/uninstall.sh | bash
# or, from a clone:
./uninstall.sh
```

Removes `~/.claude/claude-status-bar.sh` and the `statusLine` key from `settings.json` (other keys untouched).

## Contributing

Issues and PRs welcome. Keep it dependency-free (`bash` + `python3` only) and test against a few sample JSON payloads — normal, overage, pay-as-you-go (no `rate_limits`), and empty `stdin`:

```bash
echo '{"model":{"display_name":"Opus"},"effort":{"level":"high"},"cost":{"total_cost_usd":0.34},"context_window":{"context_window_size":200000,"used_percentage":14,"current_usage":{"input_tokens":8500,"cache_read_input_tokens":20000}},"rate_limits":{"five_hour":{"used_percentage":24,"resets_at":9999999999},"seven_day":{"used_percentage":41,"resets_at":9999999999}}}' | ./statusline.sh
```

## License

[MIT](LICENSE) © 2026 Amerigo Benedettelli
