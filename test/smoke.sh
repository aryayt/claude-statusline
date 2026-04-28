#!/usr/bin/env bash
# claude-statusline smoke tests
# Runs the script with synthetic input and checks expected output.
# Usage: ./test/smoke.sh

set -u

cd "$(dirname "$0")/.."
SCRIPT="bin/claude-statusline.sh"

pass=0
fail=0
fail_msgs=()

assert_contains() {
  local name="$1" haystack="$2" needle="$3"
  if [[ "$haystack" == *"$needle"* ]]; then
    pass=$((pass + 1))
    printf '  \033[32mok\033[0m  %s\n' "$name"
  else
    fail=$((fail + 1))
    fail_msgs+=("$name: expected to contain '$needle', got '$haystack'")
    printf '  \033[31mFAIL\033[0m %s — wanted '%s' in '%s'\n' "$name" "$needle" "$haystack"
  fi
}

assert_not_contains() {
  local name="$1" haystack="$2" needle="$3"
  if [[ "$haystack" != *"$needle"* ]]; then
    pass=$((pass + 1))
    printf '  \033[32mok\033[0m  %s\n' "$name"
  else
    fail=$((fail + 1))
    fail_msgs+=("$name: should NOT contain '$needle', got '$haystack'")
    printf '  \033[31mFAIL\033[0m %s — '%s' should not be in '%s'\n' "$name" "$needle" "$haystack"
  fi
}

# Common no-color invocation
run() {
  CSL_NO_COLOR=1 "$SCRIPT" "$@"
}

# Make a fresh ephemeral git repo for branch tests
TMP_REPO=$(mktemp -d)
( cd "$TMP_REPO" && git init -q -b main && git -c user.email=t@t -c user.name=t commit -q --allow-empty -m init )

# Make a synthetic transcript with a known usage
TR=$(mktemp /tmp/csl-test-tr.XXXXXX.jsonl)
cat > "$TR" <<'EOF'
{"type":"user","message":{"role":"user","content":"hi"}}
{"type":"assistant","message":{"role":"assistant","content":"x","usage":{"input_tokens":100,"cache_read_input_tokens":40000,"cache_creation_input_tokens":10000,"output_tokens":200}}}
EOF

cleanup() {
  rm -rf "$TMP_REPO" "$TR"
}
trap cleanup EXIT

echo "running smoke tests"

# 1. cwd renders
out=$(echo "{\"workspace\":{\"current_dir\":\"$TMP_REPO\"},\"transcript_path\":\"/dev/null\"}" | run)
assert_contains "cwd shown" "$out" "$(basename "$TMP_REPO")"

# 2. label shown
assert_contains "default label shown" "$out" "[claude]"

# 3. branch shows in a git repo
assert_contains "branch shows in git repo" "$out" "main"

# 4. non-git dir → no branch
out=$(echo '{"workspace":{"current_dir":"/tmp"},"transcript_path":"/dev/null"}' | run)
assert_not_contains "branch absent in non-git" "$out" "main"
assert_contains "cwd shown in non-git" "$out" "/tmp"

# 5. ctx bar from real transcript (50300 tokens / 200000 = 25%)
out=$(echo "{\"workspace\":{\"current_dir\":\"/tmp\"},\"transcript_path\":\"$TR\"}" | run)
assert_contains "ctx bar present" "$out" "ctx:"
assert_contains "ctx percent visible" "$out" "25%"

# 6. ctx limit override (50300 / 1000000 = 5%)
out=$(echo "{\"workspace\":{\"current_dir\":\"/tmp\"},\"transcript_path\":\"$TR\"}" | CSL_CTX_LIMIT=1000000 CSL_NO_COLOR=1 "$SCRIPT")
assert_contains "ctx limit override" "$out" "5%"

# 7. all elements off → just label
out=$(echo '{"workspace":{"current_dir":"/tmp"},"transcript_path":"/dev/null"}' \
  | CSL_NO_COLOR=1 CSL_SHOW_CWD=0 CSL_SHOW_BRANCH=0 CSL_SHOW_CTX=0 CSL_SHOW_TMUX=0 "$SCRIPT")
assert_contains "label remains when all off" "$out" "[claude]"
assert_not_contains "no cwd when off" "$out" "/tmp"

# 8. empty label → no [...] prefix
out=$(echo '{"workspace":{"current_dir":"/tmp"},"transcript_path":"/dev/null"}' \
  | CSL_NO_COLOR=1 CSL_LABEL="" "$SCRIPT")
assert_not_contains "no label" "$out" "[claude]"
assert_contains "cwd still shown" "$out" "/tmp"

# 9. model toggle on with display_name only (no .model.id) — regression for the TSV-collapse bug
out=$(echo '{"workspace":{"current_dir":"/tmp"},"transcript_path":"/dev/null","model":{"display_name":"Opus 4.7"}}' \
  | CSL_NO_COLOR=1 CSL_SHOW_MODEL=1 "$SCRIPT")
assert_contains "model name with no .model.id (regression)" "$out" "Opus 4.7"

# 10. empty stdin doesn't crash, falls back to PWD
out=$(echo "" | run)
assert_contains "empty stdin → label still rendered" "$out" "[claude]"

# 11. broken/non-JSON stdin doesn't crash
out=$(echo "not json at all" | run 2>&1) || true
assert_contains "non-json stdin → still renders something" "$out" "[claude]"

# 12. --version
out=$("$SCRIPT" --version)
assert_contains "--version prints name + version" "$out" "claude-statusline"

# 13. --help
out=$("$SCRIPT" --help)
assert_contains "--help mentions --doctor" "$out" "--doctor"
assert_contains "--help mentions --preview" "$out" "--preview"

# 14. --preview produces a render
out=$("$SCRIPT" --preview)
assert_contains "--preview renders something" "$out" "claude"

# 15. --path prints a path
out=$("$SCRIPT" --path)
assert_contains "--path prints script path" "$out" "claude-statusline"

# 16. unknown flag → exit 2
"$SCRIPT" --bogus >/dev/null 2>&1; rc=$?
if [ "$rc" = "2" ]; then
  pass=$((pass + 1))
  printf '  \033[32mok\033[0m  unknown flag → exit 2\n'
else
  fail=$((fail + 1))
  fail_msgs+=("unknown flag should exit 2, got $rc")
  printf '  \033[31mFAIL\033[0m unknown flag exit code: wanted 2, got %s\n' "$rc"
fi

# 17. --doctor exits 0 when there's no settings.json (it warns, doesn't fail catastrophically)
# Use HOME override to a clean dir so doctor won't be polluted by the host's real ~/.claude
TMP_HOME=$(mktemp -d)
out=$(HOME="$TMP_HOME" CLAUDE_CONFIG_DIR="$TMP_HOME/.claude" "$SCRIPT" --doctor 2>&1) || true
assert_contains "--doctor mentions settings.json" "$out" "settings.json"
rm -rf "$TMP_HOME"

# 18. Regression: install.sh against a 0-byte settings.json must produce a non-empty file
TMP_FIX=$(mktemp -d)
mkdir -p "$TMP_FIX/claude"
: > "$TMP_FIX/claude/settings.json"
CSL_BIN_DIR="$TMP_FIX/bin" CSL_CONFIG_DIR="$TMP_FIX/cfg" CLAUDE_CONFIG_DIR="$TMP_FIX/claude" \
  ./install.sh > /dev/null 2>&1
size=$(wc -c < "$TMP_FIX/claude/settings.json" 2>/dev/null | tr -d ' ')
if [ -n "$size" ] && [ "$size" -gt 10 ]; then
  pass=$((pass + 1))
  printf '  \033[32mok\033[0m  install.sh wires 0-byte settings.json (regression v0.1.2)\n'
else
  fail=$((fail + 1))
  fail_msgs+=("install.sh on empty settings.json should write JSON, got $size bytes")
  printf '  \033[31mFAIL\033[0m install.sh left settings.json at %s bytes\n' "$size"
fi
# And the resulting file must contain statusLine.command
out=$(jq -r '.statusLine.command // ""' "$TMP_FIX/claude/settings.json" 2>/dev/null)
assert_contains "wired settings.json contains statusLine.command" "$out" "claude-statusline"
rm -rf "$TMP_FIX"

# 19. Doctor flags an empty settings.json explicitly (not just "valid JSON")
TMP_EMPTY=$(mktemp -d)
mkdir -p "$TMP_EMPTY/claude"
: > "$TMP_EMPTY/claude/settings.json"
out=$(HOME="$TMP_EMPTY" CLAUDE_CONFIG_DIR="$TMP_EMPTY/claude" "$SCRIPT" --doctor 2>&1) || true
assert_contains "doctor reports empty settings.json" "$out" "empty (0 bytes)"
rm -rf "$TMP_EMPTY"

# 20. ctx bar renders at 0% even with no transcript (fresh-session UX, v0.1.3)
out=$(echo '{"workspace":{"current_dir":"/tmp"}}' | run)
assert_contains "ctx renders without transcript_path" "$out" "ctx:"
assert_contains "ctx shows 0% on fresh session" "$out" "0%"

# 21. ctx bar still renders when transcript_path points to /dev/null
out=$(echo '{"workspace":{"current_dir":"/tmp"},"transcript_path":"/dev/null"}' | run)
assert_contains "ctx renders with /dev/null transcript" "$out" "0%"

# 22. CSL_SEPARATOR override (ASCII fallback for terminals without unicode)
out=$(echo '{"workspace":{"current_dir":"/tmp"}}' | CSL_NO_COLOR=1 CSL_SEPARATOR=" | " "$SCRIPT")
assert_contains "ASCII separator override" "$out" "[claude] | "

echo
if [ "$fail" -gt 0 ]; then
  printf '\033[31m%d FAILED\033[0m, %d passed\n' "$fail" "$pass"
  for m in "${fail_msgs[@]}"; do echo "  - $m"; done
  exit 1
else
  printf '\033[32mall %d passed\033[0m\n' "$pass"
fi
