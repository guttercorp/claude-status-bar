#!/usr/bin/env bash
# claude-credit — manage the opt-in extra-credit meter for claude-status-bar.
#
# Extra (pay-as-you-go) credit is consumed only after you exhaust your plan's
# rate limit, and is billed at standard API rates. Your real balance is only
# visible in the Console web UI — there is no API for it. This tool anchors the
# value you read there once, then the status line counts it down in real time as
# you spend during overage (using Claude Code's own cost figure, so it scales
# with model + effort automatically).
#
# Usage:
#   claude-credit set <amount>     # anchor remaining balance (read from Console)
#   claude-credit topup <amount>   # add credit after recharging in the Console
#   claude-credit status           # show remaining / spent / burn rate
#   claude-credit off              # disable the meter (remove ledger)
set -euo pipefail

CLAUDE_DIR="${CLAUDE_CONFIG_DIR:-$HOME/.claude}"
LEDGER="$CLAUDE_DIR/credit-budget.json"
cmd="${1:-status}"; arg="${2:-}"

LEDGER="$LEDGER" CMD="$cmd" ARG="$arg" python3 <<'PY'
import json, os, sys, time

path = os.environ["LEDGER"]; cmd = os.environ["CMD"]; arg = os.environ["ARG"]

def load():
    try:
        with open(path) as f: return json.load(f)
    except Exception:
        return {}

def save(d):
    import fcntl
    with open(path, "w") as f:
        fcntl.flock(f, fcntl.LOCK_EX)
        json.dump(d, f); f.write("\n")
        fcntl.flock(f, fcntl.LOCK_UN)

def remaining(d):
    return float(d.get("anchor", 0)) - float(d.get("spent", 0))

def amount():
    try: return float(arg)
    except (TypeError, ValueError):
        sys.exit(f"❌ '{arg}' is not a number")

if cmd == "set":
    if not arg: sys.exit("usage: claude-credit set <amount>")
    save({"anchor": amount(), "spent": 0.0, "sessions": {}, "samples": []})
    print(f"✓ extra credit anchored to ${amount():.2f}")

elif cmd == "topup":
    if not arg: sys.exit("usage: claude-credit topup <amount>")
    d = load()
    base = max(0.0, remaining(d)) if d.get("anchor") is not None else 0.0
    new = base + amount()
    save({"anchor": new, "spent": 0.0, "sessions": {}, "samples": []})
    print(f"✓ topped up +${amount():.2f} → ${new:.2f} remaining")

elif cmd == "off":
    try:
        os.remove(path); print("✓ meter disabled (ledger removed)")
    except FileNotFoundError:
        print("meter already off")

elif cmd == "status":
    d = load()
    if not d or "anchor" not in d:
        print("extra-credit meter: OFF   (enable: claude-credit set <amount>)")
        sys.exit(0)
    now = time.time()
    sw = [s for s in d.get("samples", []) if now - s[0] <= 1800]
    burn = None
    if len(sw) >= 2 and now - sw[-1][0] <= 300:
        dt = sw[-1][0] - sw[0][0]
        if dt >= 120: burn = (sw[-1][1] - sw[0][1]) / dt * 3600
    rem = remaining(d)
    line = (f"extra credit: ${rem:.2f} remaining   "
            f"(anchor ${float(d['anchor']):.2f}, spent ${float(d.get('spent',0)):.2f})")
    if burn: line += f"   ·   burn ${burn:.2f}/h"
    print(line)

else:
    sys.exit("usage: claude-credit set|topup|status|off  [<amount>]")
PY
