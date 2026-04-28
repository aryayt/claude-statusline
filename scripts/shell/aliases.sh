# claude-statusline shell aliases
# Source this from your ~/.zshrc or ~/.bashrc:
#   source ~/.config/claude-statusline/aliases.sh
#
# All aliases assume `claude-statusline` is on $PATH.

alias cs='claude-statusline'             # render once (rarely useful interactively)
alias csd='claude-statusline --doctor'   # diagnose
alias csp='claude-statusline --preview'  # render with sample input
alias csc='claude-statusline --config'   # edit config in $EDITOR
alias csh='claude-statusline --help'

# Reload Claude Code's settings.json — useful if you tweaked statusLine and don't want to fully restart.
# (Currently a placeholder — Claude Code does not expose a hot-reload, so just kill+relaunch.)
csreload() {
  pkill -x claude 2>/dev/null
  echo "killed claude. relaunch with: claude"
}
