#!/usr/bin/env bash
# claude-statusline installer
# Usage:
#   curl -fsSL https://raw.githubusercontent.com/aryayt/claude-statusline/main/install.sh | bash
#
# Or, from a clone:
#   ./install.sh

set -euo pipefail

REPO_RAW="${CSL_REPO_RAW:-https://raw.githubusercontent.com/aryayt/claude-statusline/main}"
BIN_DIR="${CSL_BIN_DIR:-$HOME/.local/bin}"
CONFIG_DIR="${CSL_CONFIG_DIR:-${XDG_CONFIG_HOME:-$HOME/.config}/claude-statusline}"
TARGET="$BIN_DIR/claude-statusline"

say() { printf '\033[36m==>\033[0m %s\n' "$*"; }
warn() { printf '\033[33m!! \033[0m%s\n' "$*" >&2; }
die()  { printf '\033[31mxx \033[0m%s\n' "$*" >&2; exit 1; }

# ── Dependency check ────────────────────────────────────────────────────
need=()
command -v jq   >/dev/null 2>&1 || need+=(jq)
command -v bash >/dev/null 2>&1 || need+=(bash)
if [ "${#need[@]}" -gt 0 ]; then
  die "missing required tools: ${need[*]} — install them and re-run."
fi

# ── Install binary ──────────────────────────────────────────────────────
mkdir -p "$BIN_DIR" "$CONFIG_DIR"

if [ -f "$(dirname "$0")/bin/claude-statusline.sh" ]; then
  say "installing from local clone"
  install -m 0755 "$(dirname "$0")/bin/claude-statusline.sh" "$TARGET"
else
  say "downloading from $REPO_RAW"
  if command -v curl >/dev/null 2>&1; then
    curl -fsSL "$REPO_RAW/bin/claude-statusline.sh" -o "$TARGET"
  elif command -v wget >/dev/null 2>&1; then
    wget -qO "$TARGET" "$REPO_RAW/bin/claude-statusline.sh"
  else
    die "need curl or wget to download"
  fi
  chmod 0755 "$TARGET"
fi

say "installed: $TARGET"

# ── Drop config stub if absent ──────────────────────────────────────────
CFG="$CONFIG_DIR/config.env"
if [ ! -f "$CFG" ]; then
  cat > "$CFG" <<'EOF'
# claude-statusline config
# All values optional. Comment out a line to use defaults.

# CSL_LABEL=claude       # the [...] prefix; empty string hides it
# CSL_SHOW_CWD=1
# CSL_SHOW_BRANCH=1
# CSL_SHOW_CTX=1
# CSL_SHOW_TMUX=1
# CSL_SHOW_MODEL=0
# CSL_CTX_WIDTH=10       # bar width in chars
# CSL_CTX_LIMIT=200000   # token window (use 1000000 for 1M-context models)
# CSL_CWD_DEPTH=2        # number of trailing path segments to show
# CSL_NO_COLOR=          # set to any value to disable ANSI colors
# CSL_SEPARATOR=" │ "    # separator between elements
EOF
  say "wrote default config: $CFG"
else
  say "existing config preserved: $CFG"
fi

# ── Print settings.json snippet ─────────────────────────────────────────
cat <<EOF

────────────────────────────────────────────────────────────────────
 Add this to ~/.claude/settings.json (or your project .claude/settings.json):

  "statusLine": {
    "type": "command",
    "command": "$TARGET"
  }

 Then restart Claude Code.
────────────────────────────────────────────────────────────────────

 Tweak elements in: $CFG
 Run again to update: $0
EOF

# ── PATH hint ───────────────────────────────────────────────────────────
case ":$PATH:" in
  *":$BIN_DIR:"*) ;;
  *) warn "$BIN_DIR is not on your PATH (the settings.json command uses an absolute path so this is fine, but FYI)";;
esac
