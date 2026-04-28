#!/usr/bin/env bash
# claude-statusline — minimal tmux-aware statusline for Claude Code.
# https://github.com/aryayt/claude-statusline
#
# Reads JSON from stdin (Claude Code's statusLine contract) and prints a
# single-line status string. Intended to be wired up via settings.json:
#
#   "statusLine": {
#     "type": "command",
#     "command": "$HOME/.local/bin/claude-statusline"
#   }
#
# Dependencies: bash 4+, jq, git (optional), tmux (optional).

set -u

CSL_VERSION="0.1.3"

# ── Config (overridable via env or ~/.config/claude-statusline/config.env) ─
CSL_LABEL="${CSL_LABEL-claude}"
CSL_SHOW_CWD="${CSL_SHOW_CWD:-1}"
CSL_SHOW_BRANCH="${CSL_SHOW_BRANCH:-1}"
CSL_SHOW_CTX="${CSL_SHOW_CTX:-1}"
CSL_SHOW_TMUX="${CSL_SHOW_TMUX:-1}"
CSL_SHOW_MODEL="${CSL_SHOW_MODEL:-0}"
CSL_CTX_WIDTH="${CSL_CTX_WIDTH:-10}"
CSL_CTX_LIMIT="${CSL_CTX_LIMIT:-200000}"
CSL_CWD_DEPTH="${CSL_CWD_DEPTH:-2}"
CSL_SEPARATOR="${CSL_SEPARATOR- │ }"

CSL_CONFIG="${CSL_CONFIG:-${XDG_CONFIG_HOME:-$HOME/.config}/claude-statusline/config.env}"
# shellcheck disable=SC1090
[ -f "$CSL_CONFIG" ] && . "$CSL_CONFIG"

# ── Colors (skip via NO_COLOR or CSL_NO_COLOR) ──────────────────────────
if [ -n "${NO_COLOR-}" ] || [ -n "${CSL_NO_COLOR-}" ]; then
  c_reset='' c_dim='' c_bold='' c_cyan='' c_green='' c_yellow='' c_red=''
else
  c_reset=$'\033[0m'
  c_dim=$'\033[2m'
  c_bold=$'\033[1m'
  c_cyan=$'\033[36m'
  c_green=$'\033[32m'
  c_yellow=$'\033[33m'
  c_red=$'\033[31m'
fi

# ── Subcommand dispatch (handle before stdin reads) ─────────────────────
cmd_help() {
  cat <<HELP
claude-statusline $CSL_VERSION — minimal tmux-aware statusline for Claude Code

USAGE
  claude-statusline                  Read JSON from stdin and render the line.
                                     Wired into Claude Code's settings.json.
  claude-statusline --doctor         Diagnose why the statusline isn't showing.
  claude-statusline --preview        Render with a synthetic input. Useful to
                                     verify look-and-feel without restarting CC.
  claude-statusline --config         Open the config file in \$EDITOR.
  claude-statusline --path           Print the path to this binary.
  claude-statusline --version        Print version.
  claude-statusline --help           Show this help.

CONFIG
  \$XDG_CONFIG_HOME/claude-statusline/config.env  (default: \$HOME/.config/...)
  Toggleable elements: CSL_LABEL, CSL_SHOW_CWD, CSL_SHOW_BRANCH, CSL_SHOW_CTX,
  CSL_SHOW_TMUX, CSL_SHOW_MODEL, CSL_CTX_WIDTH, CSL_CTX_LIMIT, CSL_CWD_DEPTH,
  CSL_NO_COLOR, CSL_SEPARATOR.

DOCS
  https://github.com/aryayt/claude-statusline
HELP
}

cmd_doctor() {
  local self="${BASH_SOURCE[0]}"
  local pass=0 fail=0
  local claude_dir="${CLAUDE_CONFIG_DIR:-$HOME/.claude}"
  local settings="$claude_dir/settings.json"
  local local_settings="$claude_dir/settings.local.json"

  # ANSI even when piped here — doctor output is for humans
  local g=$'\033[32m' r=$'\033[31m' y=$'\033[33m' z=$'\033[0m' d=$'\033[2m'

  ok()   { printf '  %sok%s   %s\n' "$g" "$z" "$1"; pass=$((pass + 1)); }
  bad()  { printf '  %sFAIL%s %s\n' "$r" "$z" "$1"; [ -n "${2-}" ] && printf '       %s%s%s\n' "$d" "$2" "$z"; fail=$((fail + 1)); }
  warn_() { printf '  %sWARN%s %s\n' "$y" "$z" "$1"; [ -n "${2-}" ] && printf '       %s%s%s\n' "$d" "$2" "$z"; }

  echo "claude-statusline $CSL_VERSION doctor"
  echo

  echo "[1] tooling"
  if command -v jq >/dev/null 2>&1; then
    ok "jq present ($(jq --version))"
  else
    bad "jq not found" "install jq (apt: 'sudo apt install jq', brew: 'brew install jq')"
  fi
  if [ -n "${BASH_VERSION-}" ]; then
    local maj="${BASH_VERSINFO[0]:-0}"
    if [ "$maj" -ge 4 ]; then
      ok "bash $BASH_VERSION"
    else
      bad "bash $BASH_VERSION (need 4+)"
    fi
  fi
  command -v git >/dev/null 2>&1 && ok "git present" || warn_ "git not present (branch element will be skipped)"
  command -v tmux >/dev/null 2>&1 && ok "tmux present" || warn_ "tmux not present (tmux element will be skipped)"

  echo
  echo "[2] binary"
  if [ -x "$self" ]; then
    ok "binary executable: $self"
  else
    bad "binary not executable: $self" "run: chmod +x \"$self\""
  fi

  echo
  echo "[3] settings.json wiring"
  echo "    user-global: $settings"
  if [ -f "$settings" ]; then
    if [ ! -s "$settings" ]; then
      bad "settings.json is empty (0 bytes)" "re-run install.sh — v0.1.2+ handles this; older versions wrote 0-byte files silently"
    elif jq empty "$settings" 2>/dev/null; then
      ok "settings.json is valid JSON"
    else
      bad "settings.json is not valid JSON" "open it and fix syntax errors"
    fi
    local cmd
    cmd=$(jq -r '.statusLine.command // ""' "$settings" 2>/dev/null)
    if [ -z "$cmd" ]; then
      bad ".statusLine.command is missing" "re-run install.sh — it auto-wires"
    else
      printf '       %s.statusLine.command=%s%s\n' "$d" "$cmd" "$z"
      # Expand env vars (Claude Code does this at runtime)
      local expanded
      expanded=$(eval "printf '%s' \"$cmd\"")
      # First token = the executable; rest = arguments (e.g. "node script.mjs")
      local head tail
      head="${expanded%% *}"
      tail="${expanded#"$head"}"
      tail="${tail# }"
      if [ -x "$expanded" ]; then
        ok "command resolves to a single executable"
      elif command -v "$head" >/dev/null 2>&1; then
        ok "interpreter on PATH: $head"
        if [ -n "$tail" ]; then
          # Check if first arg looks like an existing file
          local script="${tail%% *}"
          if [ -f "$script" ] || [ -f "$expanded" ]; then
            ok "script file exists: $script"
          else
            bad "script file not found: $script" "the path Claude Code will run resolves to nothing on disk"
          fi
        fi
      else
        bad "neither '$expanded' nor '$head' is executable" "fix the path or re-run install.sh"
      fi
    fi
  else
    bad "settings.json does not exist at $settings" "re-run install.sh — it'll create one"
  fi

  if [ -f "$local_settings" ]; then
    echo "    local-override: $local_settings"
    local lcmd
    lcmd=$(jq -r '.statusLine.command // ""' "$local_settings" 2>/dev/null)
    if [ -n "$lcmd" ]; then
      warn_ "settings.local.json overrides statusLine: $lcmd" \
            "this takes precedence over user-global. remove .statusLine from it or accept the override."
    else
      ok "settings.local.json present but does not override statusLine"
    fi
  fi

  echo
  echo "[4] live render"
  local sample
  sample=$(printf '{"workspace":{"current_dir":"%s"},"transcript_path":"/dev/null","model":{"display_name":"Test"}}' "$PWD")
  local out
  out=$(echo "$sample" | "$self" 2>&1) || true
  if [ -n "$out" ]; then
    ok "produced output"
    printf '       %s%s%s\n' "$d" "$out" "$z"
  else
    bad "produced no output" "this is unexpected — please file an issue at github.com/aryayt/claude-statusline"
  fi

  echo
  echo "[5] Claude Code"
  if command -v claude >/dev/null 2>&1; then
    ok "claude binary on PATH ($(command -v claude))"
  else
    warn_ "claude binary not found on PATH" "Claude Code itself isn't installed/visible. Statusline only renders inside it."
  fi

  echo
  if [ "$fail" -eq 0 ]; then
    printf '%sall checks passed.%s if Claude Code still doesn'\''t show the line, fully quit it (not just /clear) and reopen.\n' "$g" "$z"
    return 0
  else
    printf '%s%d check(s) failed.%s fix the items above and re-run.\n' "$r" "$fail" "$z"
    return 1
  fi
}

cmd_preview() {
  local sample
  sample=$(printf '{"workspace":{"current_dir":"%s"},"transcript_path":"/dev/null","model":{"display_name":"Opus 4.7"}}' "$PWD")
  echo "$sample" | "${BASH_SOURCE[0]}"
  echo
}

cmd_config() {
  local cfg="${CSL_CONFIG:-${XDG_CONFIG_HOME:-$HOME/.config}/claude-statusline/config.env}"
  mkdir -p "$(dirname "$cfg")"
  [ -f "$cfg" ] || cat > "$cfg" <<'EOF'
# claude-statusline config
# CSL_LABEL=claude
# CSL_SHOW_MODEL=1
# CSL_CTX_LIMIT=1000000
EOF
  "${EDITOR:-${VISUAL:-vi}}" "$cfg"
}

case "${1:-}" in
  --help|-h)    cmd_help; exit 0 ;;
  --version|-v) echo "claude-statusline $CSL_VERSION"; exit 0 ;;
  --doctor)     cmd_doctor; exit $? ;;
  --preview)    cmd_preview; exit 0 ;;
  --config)     cmd_config; exit 0 ;;
  --path)       readlink -f "${BASH_SOURCE[0]}" 2>/dev/null || echo "${BASH_SOURCE[0]}"; exit 0 ;;
  "")           ;;
  -*)           echo "claude-statusline: unknown flag '$1' (try --help)" >&2; exit 2 ;;
esac

# ── Read stdin ──────────────────────────────────────────────────────────
input=""
if [ ! -t 0 ]; then
  input=$(cat)
fi

cwd=""; transcript=""; model_id=""; model_name=""
if [ -n "$input" ] && command -v jq >/dev/null 2>&1; then
  # One value per line, then read by index. (read with IFS=$'\t' collapses
  # consecutive tabs because tab is whitespace IFS, so @tsv with empty
  # middle fields silently shifts later values into earlier vars.)
  fields=()
  while IFS= read -r line; do
    fields+=("$line")
  done < <(
    printf '%s' "$input" | jq -r '
      .workspace.current_dir // .cwd // "",
      .transcript_path // "",
      .model.id // "",
      .model.display_name // .model.id // ""
    ' 2>/dev/null
  )
  cwd="${fields[0]-}"
  transcript="${fields[1]-}"
  model_id="${fields[2]-}"
  model_name="${fields[3]-}"
fi
[ -z "$cwd" ] && cwd="$PWD"

# ── Element renderers ───────────────────────────────────────────────────

render_label() {
  [ -z "$CSL_LABEL" ] && return
  printf '%s[%s]%s' "$c_dim" "$CSL_LABEL" "$c_reset"
}

render_cwd() {
  [ "$CSL_SHOW_CWD" = "1" ] || return
  local p="$cwd"
  case "$p" in
    "$HOME"|"$HOME/"*) p="~${p#"$HOME"}" ;;
  esac
  # Trim to last N segments + leading ellipsis
  local IFS=/
  # shellcheck disable=SC2206
  local segs=($p)
  local n=${#segs[@]}
  local short
  if [ "$n" -gt $((CSL_CWD_DEPTH + 1)) ]; then
    local tail=""
    local i
    for ((i = n - CSL_CWD_DEPTH; i < n; i++)); do
      tail="${tail}/${segs[$i]}"
    done
    short="…${tail}"
  else
    short="$p"
  fi
  printf '%s%s%s' "$c_cyan" "$short" "$c_reset"
}

render_branch() {
  [ "$CSL_SHOW_BRANCH" = "1" ] || return
  command -v git >/dev/null 2>&1 || return
  [ -d "$cwd" ] || return
  local branch
  branch=$(git -C "$cwd" rev-parse --abbrev-ref HEAD 2>/dev/null) || return
  [ -z "$branch" ] || [ "$branch" = "HEAD" ] && return
  local dirty=""
  if ! git -C "$cwd" diff --quiet --ignore-submodules HEAD 2>/dev/null \
       || [ -n "$(git -C "$cwd" ls-files --others --exclude-standard 2>/dev/null)" ]; then
    dirty="${c_yellow}±${c_reset}"
  fi
  printf '%s%s%s%s' "$c_green" "$branch" "$c_reset" "$dirty"
}

render_ctx() {
  [ "$CSL_SHOW_CTX" = "1" ] || return

  # Always render — at 0% when no transcript yet (fresh session), at the
  # actual % once Claude Code has written usage to it. Hiding the bar
  # for fresh sessions made people think the install was broken.
  local total=0
  if [ -n "$transcript" ] && [ -f "$transcript" ] && command -v jq >/dev/null 2>&1; then
    total=$(tail -n 200 "$transcript" 2>/dev/null | jq -rs '
    map(select((.message.usage // .usage) != null))
    | if length == 0 then 0
      else (last | (.message.usage // .usage)
        | (.input_tokens // 0)
          + (.cache_read_input_tokens // 0)
          + (.cache_creation_input_tokens // 0)
          + (.output_tokens // 0))
      end
  ' 2>/dev/null)
    [[ "$total" =~ ^[0-9]+$ ]] || total=0
  fi

  local limit=$CSL_CTX_LIMIT
  [ "$limit" -lt 1 ] && limit=200000

  local pct=$(( total * 100 / limit ))
  [ "$pct" -gt 100 ] && pct=100

  local width=$CSL_CTX_WIDTH
  [ "$width" -lt 1 ] && width=10

  local fill=$(( pct * width / 100 ))
  [ "$fill" -gt "$width" ] && fill=$width

  local color="$c_green"
  if   [ "$pct" -ge 85 ]; then color="$c_red"
  elif [ "$pct" -ge 70 ]; then color="$c_yellow"
  fi

  local bar="" i=0
  while [ "$i" -lt "$fill"  ]; do bar+="█"; i=$((i + 1)); done
  while [ "$i" -lt "$width" ]; do bar+="░"; i=$((i + 1)); done

  printf 'ctx:%s[%s]%d%%%s' "$color" "$bar" "$pct" "$c_reset"
}

render_tmux() {
  [ "$CSL_SHOW_TMUX" = "1" ] || return
  [ -n "${TMUX-}" ] || return
  command -v tmux >/dev/null 2>&1 || return
  local info
  info=$(tmux display-message -p '#S:#I.#P' 2>/dev/null) || return
  [ -z "$info" ] && return
  printf '%s%s%s' "$c_dim" "$info" "$c_reset"
}

render_model() {
  [ "$CSL_SHOW_MODEL" = "1" ] || return
  [ -z "$model_name" ] && return
  printf '%s%s%s' "$c_dim" "$model_name" "$c_reset"
}

# ── Compose ─────────────────────────────────────────────────────────────
parts=()
add() { local v; v=$("$1") && [ -n "$v" ] && parts+=("$v"); return 0; }
add render_label
add render_cwd
add render_branch
add render_ctx
add render_tmux
add render_model

[ "${#parts[@]}" -eq 0 ] && exit 0

output="${parts[0]}"
for ((i = 1; i < ${#parts[@]}; i++)); do
  output+="${CSL_SEPARATOR}${parts[$i]}"
done

printf '%s' "$output"
