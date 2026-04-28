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
CLAUDE_DIR="${CLAUDE_CONFIG_DIR:-$HOME/.claude}"
TARGET="$BIN_DIR/claude-statusline"
AUTO_WIRE="${CSL_AUTO_WIRE:-1}"

# Flags: --no-wire skips the settings.json edit; --wire forces it.
for arg in "$@"; do
  case "$arg" in
    --no-wire) AUTO_WIRE=0 ;;
    --wire)    AUTO_WIRE=1 ;;
    --help|-h)
      cat <<USAGE
claude-statusline installer

Usage: install.sh [--wire | --no-wire]

Env:
  CSL_BIN_DIR       Where to drop the binary (default: \$HOME/.local/bin)
  CSL_CONFIG_DIR    Where to write the config (default: \$XDG_CONFIG_HOME/claude-statusline)
  CLAUDE_CONFIG_DIR Where Claude Code's settings.json lives (default: \$HOME/.claude)
  CSL_AUTO_WIRE     1 (default) auto-edits settings.json; 0 prints snippet only
USAGE
      exit 0 ;;
  esac
done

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

# Drop the alias snippet next to the config so users can source it from shell rc
ALIAS_SRC="$(dirname "$0")/scripts/shell/aliases.sh"
ALIAS_DEST="$CONFIG_DIR/aliases.sh"
if [ -f "$ALIAS_SRC" ]; then
  install -m 0644 "$ALIAS_SRC" "$ALIAS_DEST"
elif command -v curl >/dev/null 2>&1; then
  curl -fsSL "$REPO_RAW/scripts/shell/aliases.sh" -o "$ALIAS_DEST" 2>/dev/null || true
fi
[ -f "$ALIAS_DEST" ] && say "aliases available: source $ALIAS_DEST"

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

# ── Wire up Claude Code's settings.json ─────────────────────────────────
SETTINGS="$CLAUDE_DIR/settings.json"

print_snippet() {
  cat <<EOF

────────────────────────────────────────────────────────────────────
 Add this to $SETTINGS (or your project .claude/settings.json):

  "statusLine": {
    "type": "command",
    "command": "$TARGET"
  }

 Then restart Claude Code.
────────────────────────────────────────────────────────────────────
EOF
}

if [ "$AUTO_WIRE" = "1" ]; then
  mkdir -p "$CLAUDE_DIR"
  # Treat empty / unparseable settings.json as if it doesn't exist.
  # (jq on a 0-byte file yields 0-byte output AND exit 0, which silently
  # produced empty-but-"wired" files in v0.1.1.)
  if [ -f "$SETTINGS" ] && [ -s "$SETTINGS" ] && jq empty "$SETTINGS" 2>/dev/null; then
    # Idempotent: if statusLine.command already points to TARGET, noop.
    current=$(jq -r '.statusLine.command // ""' "$SETTINGS" 2>/dev/null || echo "")
    if [ "$current" = "$TARGET" ]; then
      say "settings.json already wired → $TARGET"
    else
      backup="$SETTINGS.bak.$(date +%Y%m%d-%H%M%S)"
      cp "$SETTINGS" "$backup"
      tmp=$(mktemp)
      if jq --arg cmd "$TARGET" '.statusLine = {type:"command", command:$cmd}' "$SETTINGS" > "$tmp" \
         && [ -s "$tmp" ]; then
        mv "$tmp" "$SETTINGS"
        if [ -n "$current" ]; then
          say "wired statusLine → $TARGET (previous: $current; backup: $backup)"
        else
          say "wired statusLine → $TARGET (backup: $backup)"
        fi
      else
        rm -f "$tmp"
        warn "could not edit $SETTINGS — printing snippet to paste manually"
        print_snippet
      fi
    fi
  else
    # File missing, empty, or unparseable. Back up if non-empty, then create fresh.
    if [ -s "$SETTINGS" ]; then
      backup="$SETTINGS.bak.$(date +%Y%m%d-%H%M%S)"
      cp "$SETTINGS" "$backup"
      warn "existing $SETTINGS was unparseable — backed up to $backup"
    fi
    cat > "$SETTINGS" <<JSON
{
  "statusLine": {
    "type": "command",
    "command": "$TARGET"
  }
}
JSON
    if [ -f "$SETTINGS" ] && [ -s "$SETTINGS" ]; then
      say "wrote fresh $SETTINGS with statusLine wired"
    else
      bad_msg="failed to create $SETTINGS"
      warn "$bad_msg" || true
    fi
  fi
  say "restart Claude Code for the statusline to render"
else
  print_snippet
fi

cat <<EOF

 Tweak elements in: $CFG
 Re-run installer to update: $0 [--wire | --no-wire]
EOF

# ── PATH hint ───────────────────────────────────────────────────────────
case ":$PATH:" in
  *":$BIN_DIR:"*) ;;
  *) warn "$BIN_DIR is not on your PATH (the settings.json command uses an absolute path so this is fine, but FYI)";;
esac
