# claude-statusline

A minimal, tmux-aware statusline for [Claude Code](https://claude.com/claude-code). One bash script, no node_modules, no plugin manager.

```
[claude] …/projects/cloudagi main± │ ctx:[████░░░░░░]42% │ pi:dev.0
```

## Why

When you run several Claude Code sessions in parallel — multiple tmux panes, multiple repos, multiple branches — the default statusline doesn't tell them apart. This one does, and it stays out of the way otherwise.

Everything you see above is opt-out. The script does nothing it isn't told to do.

## Install

```bash
curl -fsSL https://raw.githubusercontent.com/aryayt/claude-statusline/main/install.sh | bash
```

That drops the binary at `~/.local/bin/claude-statusline`, writes a config stub at `~/.config/claude-statusline/config.env`, and **automatically wires it into `~/.claude/settings.json`** (with a timestamped backup of any pre-existing `statusLine`).

Then restart Claude Code. That's it.

If you'd rather paste the wiring yourself, pass `--no-wire`:

```bash
curl -fsSL https://raw.githubusercontent.com/aryayt/claude-statusline/main/install.sh | bash -s -- --no-wire
```

Or, from a clone:

```bash
git clone https://github.com/aryayt/claude-statusline
cd claude-statusline
./install.sh
```

## Subcommands

The binary has a few self-help flags. Run them directly when something looks wrong:

```bash
claude-statusline --doctor    # diagnose why the line isn't rendering
claude-statusline --preview   # render once with sample input (sanity check)
claude-statusline --config    # open ~/.config/claude-statusline/config.env in $EDITOR
claude-statusline --path      # print the binary's path
claude-statusline --help
claude-statusline --version
```

`--doctor` is what to reach for if the line never shows up. It checks `jq`/`bash`/`git`/`tmux` presence, settings.json validity and statusLine wiring (including `node script.mjs`-style commands and `settings.local.json` overrides), and does a live render with sample input.

## Shell aliases

Optional. After install, source the alias snippet from your shell rc:

```bash
echo 'source ~/.config/claude-statusline/aliases.sh' >> ~/.zshrc   # or ~/.bashrc
```

Adds: `cs`, `csd` (doctor), `csp` (preview), `csc` (config), `csh` (help).

## just recipes

If you have [just](https://github.com/casey/just) installed and you're working on the repo:

```
$ just
Available recipes:
    default
    install
    install-no-wire
    uninstall
    test
    preview
    doctor
    config
    path
    push msg
    release version
```

`just install` mirrors `./install.sh`. `just test` runs the smoke suite. `just doctor` runs the dev checkout's doctor (not the installed copy — useful while iterating).

## Wire it up manually

If you opted out of auto-wire, add to `~/.claude/settings.json`:

```json
{
  "statusLine": {
    "type": "command",
    "command": "/home/you/.local/bin/claude-statusline"
  }
}
```

Restart Claude Code.

## Elements

| Element | Default | Toggle              | Notes                                    |
|---------|---------|---------------------|------------------------------------------|
| label   | `[claude]` | `CSL_LABEL`       | Set empty to hide the prefix             |
| cwd     | on      | `CSL_SHOW_CWD`      | Last 2 path segments, `~` for `$HOME`    |
| branch  | on      | `CSL_SHOW_BRANCH`   | Git branch + `±` if dirty                |
| ctx     | on      | `CSL_SHOW_CTX`      | Bar based on transcript token usage      |
| tmux    | on      | `CSL_SHOW_TMUX`     | `session:window.pane`, only inside tmux  |
| model   | off     | `CSL_SHOW_MODEL`    | Display name from Claude Code's input    |

All overridable via `~/.config/claude-statusline/config.env`:

```bash
CSL_LABEL=pi
CSL_SHOW_MODEL=1
CSL_CTX_LIMIT=1000000     # 1M-context models
CSL_CWD_DEPTH=3
CSL_SEPARATOR=" │ "
```

Thresholds for the context bar color:
- 0–69%   green
- 70–84%  yellow
- 85%+    red

## How the context bar works

Reads the last `usage` block from the JSONL transcript Claude Code keeps for the session and sums:

```
input_tokens + cache_read_input_tokens + cache_creation_input_tokens + output_tokens
```

Divided by `CSL_CTX_LIMIT` (default `200000`). For models with a 1M-token window, set `CSL_CTX_LIMIT=1000000`.

Only the last 200 lines of the transcript are scanned per render, so it stays fast on long sessions.

## Performance

On a Raspberry Pi 5: ~30–60ms per render. On a modern x86 laptop: ~10–20ms. Each render forks roughly:

- 1 `cat` (stdin)
- 1 `jq` (parse stdin)
- 1 `tail` + 1 `jq` (token usage, only when ctx is enabled)
- 2 `git` (branch + dirty check)
- 1 `tmux display-message` (only inside tmux)

Disable elements you don't need to drop process count.

## Dependencies

Required: `bash` 4+, `jq`.
Optional: `git`, `tmux`.

`NO_COLOR` is honored.

## Run on multiple machines

The whole point. The installer is idempotent — re-running it updates the binary in place. Drop the same config into each machine and you get the same look everywhere.

```bash
# fresh VM, one line:
curl -fsSL https://raw.githubusercontent.com/aryayt/claude-statusline/main/install.sh | bash
```

## License

MIT. See [LICENSE](LICENSE).

## Acknowledgements

Inspired by [oh-my-claudecode's HUD](https://github.com/Yeachan-Heo/oh-my-claudecode) and the GSD statusline. This is the minimum-viable subset I missed when bouncing between machines.
