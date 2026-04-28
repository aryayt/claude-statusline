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
  [ -n "$transcript" ] && [ -f "$transcript" ] || return
  command -v jq >/dev/null 2>&1 || return

  local total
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
