#!/bin/bash
# claude-status-bar — context + budget status line for Claude Code.
#
# Reads the AUTHORITATIVE JSON that Claude Code pipes to a statusLine command on
# stdin, instead of guessing the context window or fabricating costs.
# Schema (Claude Code v2.1.x, per official docs):
#   model.id / model.display_name
#   context_window.context_window_size            (real window per model + effort + 1M beta)
#   context_window.used_percentage
#   context_window.current_usage.{input_tokens,cache_creation_input_tokens,cache_read_input_tokens}
#   effort.level                                   (present only for models with the effort param)
#   cost.total_cost_usd                            (real session cost estimate)
#   rate_limits.five_hour.{used_percentage,resets_at}   (Pro/Max only)
#   rate_limits.seven_day.{used_percentage,resets_at}
#
# Output (two lines):
#   line 1 (context): ● 28K/200K [██░░░░░░░░░░░░░░░░░░] 14% · opus · high
#   line 2 (budget):  5h 24% · 7d 41% · 5h reset 24m · $0.34 sess · extra $172
#
# Optional extra-credit meter (opt-in via `claude-credit set <amount>`): see
# claude-credit.sh. Decrements ONLY while in overage, by the real cost delta, so
# it scales automatically with model + effort (extra usage bills at API rates).

# Capture the REAL stdin JSON before the python heredoc claims stdin.
CC_JSON="$(cat 2>/dev/null)"

CC_JSON="$CC_JSON" python3 - <<'PYEOF'
import json, os, sys, time

RESET="\033[0m"; GREEN="\033[32m"; YELLOW="\033[33m"; RED="\033[31m"; BRED="\033[91m"; DIM="\033[2m"

def num(x, default=0):
    try: return float(x)
    except (TypeError, ValueError): return default

try:
    d = json.loads(os.environ.get("CC_JSON","") or "{}")
except Exception:
    d = {}

# ── Context line ──
cw    = d.get("context_window") or {}
size  = int(num(cw.get("context_window_size"), 0))
usage = cw.get("current_usage") or {}
used  = int(num(usage.get("input_tokens"))
            + num(usage.get("cache_creation_input_tokens"))
            + num(usage.get("cache_read_input_tokens")))
if cw.get("used_percentage") is not None:
    pct = num(cw.get("used_percentage"))
elif size:
    pct = used / size * 100
else:
    pct = 0.0

model  = d.get("model") or {}
mname  = (model.get("display_name") or model.get("id") or "?").lower()
elevel = (d.get("effort") or {}).get("level")

if pct < 40:   cdot, dot = GREEN, "●"
elif pct < 60: cdot, dot = YELLOW, "◐"
elif pct < 75: cdot, dot = RED, "◑"
else:          cdot, dot = BRED, "⚠"

if size:
    filled = max(0, min(int(pct/5), 20))
    bar = "█"*filled + "░"*(20-filled)
    ctx = f"{cdot}{dot} {used/1000:.0f}K/{size//1000}K [{bar}] {pct:.0f}%{RESET}"
else:
    ctx = f"{DIM}● --K/?K (no context data){RESET}"
ctx += f" {DIM}·{RESET} {mname}"
if elevel:
    ctx += f" {DIM}·{RESET} {elevel}"

# ── Budget line ──
def fmt_reset(epoch):
    if not epoch: return None
    delta = int(num(epoch) - time.time())
    if delta <= 0: return "now"
    h, rem = divmod(delta, 3600); m, _ = divmod(rem, 60)
    if h >= 24:
        days, hh = divmod(h, 24); return f"{days}d{hh}h"
    if h: return f"{h}h{m:02d}m"
    if m: return f"{m}m"
    return f"{delta}s"

def color_pct(p):
    if p < 60: return GREEN
    if p < 85: return YELLOW
    return RED

rl   = d.get("rate_limits") or {}
five = rl.get("five_hour") or {}
sev  = rl.get("seven_day") or {}
cost = d.get("cost") or {}
sess = num(cost.get("total_cost_usd"))

OVERAGE_THRESHOLD = 99.0   # rate limit maxed → you are burning extra credit NOW
WARN_THRESHOLD    = 95.0   # heads-up: about to hit the wall
have_rl = bool(five) or bool(sev)
p5 = num(five.get("used_percentage")) if five.get("used_percentage") is not None else 0.0
p7 = num(sev.get("used_percentage")) if sev.get("used_percentage") is not None else 0.0
overage_now = have_rl and max(p5, p7) >= OVERAGE_THRESHOLD

parts = []
if five.get("used_percentage") is not None or sev.get("used_percentage") is not None:
    worst = max(p5, p7)
    if worst >= OVERAGE_THRESHOLD:   parts.append(f"{BRED}⚡ CREDITO EXTRA{RESET}")
    elif worst >= WARN_THRESHOLD:    parts.append(f"{BRED}⚡ LIMITE{RESET}")
    if five.get("used_percentage") is not None: parts.append(f"{color_pct(p5)}5h {p5:.0f}%{RESET}")
    if sev.get("used_percentage")  is not None: parts.append(f"{color_pct(p7)}7d {p7:.0f}%{RESET}")
    if p5 >= p7: r = fmt_reset(five.get("resets_at")); label = "5h reset"
    else:        r = fmt_reset(sev.get("resets_at"));  label = "7d reset"
    if r: parts.append(f"{DIM}{label} {r}{RESET}")

if cost.get("total_cost_usd") is not None:
    cc = RED if sess >= 5 else (YELLOW if sess >= 1 else DIM)
    parts.append(f"{cc}${sess:.2f} sess{RESET}")

# ── Extra-credit meter (opt-in: ~/.claude/credit-budget.json) ──
def credit_segment():
    import fcntl
    base_dir = os.environ.get("CLAUDE_CONFIG_DIR") or os.path.expanduser("~/.claude")
    path = os.path.join(base_dir, "credit-budget.json")
    if not os.path.exists(path):
        return None
    sid = d.get("session_id") or "default"
    now = time.time()
    try:
        f = open(path, "r+")
    except Exception:
        return None
    try:
        fcntl.flock(f, fcntl.LOCK_EX)
        try:
            led = json.load(f)
        except Exception:
            return None
        if "anchor" not in led:
            return None
        sessions = led.setdefault("sessions", {})
        samples  = led.setdefault("samples", [])
        spent    = num(led.get("spent"))
        if cost.get("total_cost_usd") is not None:
            base = sessions.get(sid)
            if base is None:
                sessions[sid] = sess                 # first sight: no retroactive charge
            else:
                delta = sess - num(base)
                if delta > 0:
                    sessions[sid] = sess
                    if overage_now:                  # only overage spend burns extra credit
                        spent += delta
                        samples.append([now, spent])
            led["spent"] = spent
            led["samples"] = [s for s in samples if now - s[0] <= 3600][-200:]
            f.seek(0); json.dump(led, f); f.truncate()
        anchor = num(led.get("anchor"))
        cur_samples = led.get("samples", [])
    finally:
        try: fcntl.flock(f, fcntl.LOCK_UN)
        except Exception: pass
        f.close()

    remaining = anchor - num(led.get("spent"))
    sw = [s for s in cur_samples if now - s[0] <= 1800]
    burn = None
    if len(sw) >= 2 and (now - sw[-1][0]) <= 300:
        dt = sw[-1][0] - sw[0][0]
        if dt >= 120:   # need a ≥2min time base, else the rate is too noisy
            burn = (sw[-1][1] - sw[0][1]) / dt * 3600.0
    if remaining <= 0:
        return f"{BRED}⚡ EXTRA ESAURITO → claude-credit topup{RESET}"
    seg = f"extra ${remaining:.2f}"
    if burn and burn > 0:
        eta = remaining / burn
        if eta < 1:    e = f"{int(eta*60)}m"
        elif eta < 48: e = f"{eta:.0f}h"
        else:          e = f"{eta/24:.0f}d"
        seg += f" ↓${burn:.1f}/h ~{e}"
    col = RED if remaining < 10 else (YELLOW if remaining < 25 else DIM)
    return f"{col}{seg}{RESET}"

try:
    _cseg = credit_segment()
except Exception:
    _cseg = None
if _cseg:
    parts.append(_cseg)

if not parts:
    parts.append(f"{DIM}no budget data{RESET}")

budget = f" {DIM}·{RESET} ".join(parts)
sys.stdout.write(ctx + "\n" + budget)
PYEOF

# Terminate line 2 (python wrote it without a trailing newline).
printf '\n'
