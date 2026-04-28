# claude-statusline — common dev workflows
# https://github.com/aryayt/claude-statusline

default:
    @just --list

# Install the statusline globally and auto-wire ~/.claude/settings.json
install:
    ./install.sh

# Install but don't touch settings.json (paste the snippet yourself)
install-no-wire:
    ./install.sh --no-wire

# Uninstall — remove binary + revert settings.json statusLine to nothing
uninstall:
    rm -f ~/.local/bin/claude-statusline
    @echo "removed binary. To remove the wiring, run:"
    @echo "  jq 'del(.statusLine)' ~/.claude/settings.json > /tmp/cs.json && mv /tmp/cs.json ~/.claude/settings.json"

# Run the smoke test suite
test:
    ./test/smoke.sh

# Render once with synthetic input — sanity check during development
preview:
    bash bin/claude-statusline.sh --preview

# Run the doctor against this dev checkout (not the installed copy)
doctor:
    bash bin/claude-statusline.sh --doctor

# Open the config file in $EDITOR
config:
    bash bin/claude-statusline.sh --config

# Print path of the installed binary
path:
    @command -v claude-statusline 2>/dev/null || echo "(not installed — run 'just install')"

# Commit+push helper. Usage: just push "fix: foo"
push msg:
    git add -A
    git commit -m "{{msg}}"
    git push

# Tag a release. Usage: just release 0.2.0
release version:
    git tag -a v{{version}} -m "v{{version}}"
    git push origin v{{version}}
