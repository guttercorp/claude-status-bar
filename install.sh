#!/usr/bin/env bash
# claude-status-bar installer.
# Usage:
#   curl -fsSL https://raw.githubusercontent.com/guttercorp/claude-status-bar/main/install.sh | bash
#   ./install.sh        (from a cloned repo)
set -euo pipefail

REPO_RAW="https://raw.githubusercontent.com/guttercorp/claude-status-bar/main"
CLAUDE_DIR="${CLAUDE_CONFIG_DIR:-$HOME/.claude}"
TARGET="$CLAUDE_DIR/claude-status-bar.sh"
SETTINGS="$CLAUDE_DIR/settings.json"

command -v python3 >/dev/null 2>&1 || { echo "❌ python3 is required but not found."; exit 1; }
mkdir -p "$CLAUDE_DIR"

# 1. Install the status line script — local copy when run from a clone, else download.
SRC_DIR=""
[ -n "${BASH_SOURCE[0]:-}" ] && SRC_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
if [ -n "$SRC_DIR" ] && [ -f "$SRC_DIR/statusline.sh" ]; then
  cp "$SRC_DIR/statusline.sh" "$TARGET"
else
  curl -fsSL "$REPO_RAW/statusline.sh" -o "$TARGET"
fi
chmod +x "$TARGET"
echo "✓ installed $TARGET"

# 1b. Install the claude-credit helper (extra-credit meter control).
CREDIT_TARGET="$CLAUDE_DIR/claude-credit.sh"
if [ -n "$SRC_DIR" ] && [ -f "$SRC_DIR/claude-credit.sh" ]; then
  cp "$SRC_DIR/claude-credit.sh" "$CREDIT_TARGET"
else
  curl -fsSL "$REPO_RAW/claude-credit.sh" -o "$CREDIT_TARGET"
fi
chmod +x "$CREDIT_TARGET"
echo "✓ installed $CREDIT_TARGET"

# 2. Wire statusLine into settings.json, preserving every other key.
TARGET="$TARGET" SETTINGS="$SETTINGS" python3 <<'PY'
import json, os
sp = os.environ["SETTINGS"]; target = os.environ["TARGET"]
d = {}
if os.path.exists(sp):
    with open(sp) as f:
        txt = f.read().strip()
    if txt:
        try:
            d = json.loads(txt)
        except Exception:
            raise SystemExit(f"❌ {sp} is not valid JSON — aborting so we don't clobber it. Fix it and re-run.")
d["statusLine"] = {"type": "command", "command": target, "refreshInterval": 15}
with open(sp, "w") as f:
    json.dump(d, f, indent=2)
    f.write("\n")
print(f"✓ statusLine wired into {sp}")
PY

echo
echo "Done. Open Claude Code — the bar appears at the bottom within ~15s (no restart needed)."
echo
echo "Optional — extra-credit meter. Add an alias to your shell rc:"
echo "    alias claude-credit='$CREDIT_TARGET'"
echo "Then anchor the balance you read in the Console once:"
echo "    claude-credit set <balance>"
