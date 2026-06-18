#!/usr/bin/env bash
# claude-status-bar uninstaller — removes the script and the statusLine key.
set -euo pipefail

CLAUDE_DIR="${CLAUDE_CONFIG_DIR:-$HOME/.claude}"
TARGET="$CLAUDE_DIR/claude-status-bar.sh"
SETTINGS="$CLAUDE_DIR/settings.json"

rm -f "$TARGET" && echo "✓ removed $TARGET"
rm -f "$CLAUDE_DIR/claude-credit.sh" && echo "✓ removed $CLAUDE_DIR/claude-credit.sh"
rm -f "$CLAUDE_DIR/credit-budget.json" 2>/dev/null && echo "✓ removed extra-credit ledger" || true

if [ -f "$SETTINGS" ]; then
  SETTINGS="$SETTINGS" python3 <<'PY'
import json, os
sp = os.environ["SETTINGS"]
try:
    with open(sp) as f:
        d = json.load(f)
except Exception:
    raise SystemExit("settings.json unreadable — leaving it untouched.")
if "statusLine" in d:
    del d["statusLine"]
    with open(sp, "w") as f:
        json.dump(d, f, indent=2)
        f.write("\n")
    print("✓ removed statusLine from settings.json")
else:
    print("no statusLine key found — nothing to do")
PY
fi

echo "Done."
