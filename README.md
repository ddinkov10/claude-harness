# claude-harness

Claude Code harness synced across machines via claude-sync (git mode) — installed from our **private fork** [ddinkov10/claude-sync](https://github.com/ddinkov10/claude-sync) of [baptisterajaut/claude-sync](https://github.com/baptisterajaut/claude-sync), which carries Windows/MSYS fixes upstream lacks. Synced content lives in [`claude-sync/`](claude-sync/): `CLAUDE.md`, `settings.json`, `skills/`, `statusline/`, `hooks/check-answer.py`, `plugins.list`.

## New machine setup

### macOS

```bash
# 1. Prerequisites: git, jq, bash >= 4 (macOS ships 3.2)
brew install bash jq gh uv   # uv: used by pdf-inspector skill
gh auth login   # if not already authenticated

# 2. Install claude-sync (private fork — gh auth required)
gh repo clone ddinkov10/claude-sync ~/.local/share/claude-sync
# bootstrap.sh (step 5) puts a `claude-sync` shim on PATH; ensure
# ~/.local/bin is in PATH (add to ~/.zshrc if missing):
#   export PATH="$HOME/.local/bin:$PATH"

# 3. Clone this repo
git clone https://github.com/ddinkov10/claude-harness.git ~/claude-harness

# 4. Configure claude-sync (git mode)
mkdir -p ~/.config/claude-sync
cat > ~/.config/claude-sync/config <<'EOF'
BACKEND="git"
GIT_REPO="$HOME/claude-harness"
GIT_SUBDIR="claude-sync"
CLAUDE_DIR="$HOME/.claude"
EOF
cat > ~/.config/claude-sync/synclist <<'EOF'
CLAUDE.md
settings.json
skills/
agents/
plugins.list
statusline/
professional-mode.md
superdinq-mode.md
hooks/check-answer.py
EOF

# 5. Bootstrap: first sync (pulls harness config, including the SessionStart
# auto-sync hook), then register plugin marketplaces + install plugins
# (idempotent — re-run anytime)
~/claude-harness/bootstrap.sh
```

### Windows

claude-sync is a bash script — run everything below inside **Git Bash** (ships bash 4.4+; installed with [Git for Windows](https://gitforwindows.org)). Also install [jq](https://jqlang.github.io/jq/), [gh](https://cli.github.com), and [Python](https://www.python.org/downloads/) 3.10 or later (the hook `check-answer.py` needs it).

```bash
# In Git Bash:
gh auth login   # if not already authenticated (private fork)
gh repo clone ddinkov10/claude-sync ~/.local/share/claude-sync

git clone https://github.com/ddinkov10/claude-harness.git ~/claude-harness

mkdir -p ~/.config/claude-sync
cat > ~/.config/claude-sync/config <<'EOF'
BACKEND="git"
GIT_REPO="$HOME/claude-harness"
GIT_SUBDIR="claude-sync"
CLAUDE_DIR="$HOME/.claude"
EOF
cat > ~/.config/claude-sync/synclist <<'EOF'
CLAUDE.md
settings.json
skills/
agents/
plugins.list
statusline/
professional-mode.md
superdinq-mode.md
hooks/check-answer.py
EOF

# Bootstrap: first sync, then register plugin marketplaces + install plugins
# (idempotent — re-run anytime)
~/claude-harness/bootstrap.sh
```

Windows caveats:

- The synced SessionStart hook runs the repo script `$HOME/.local/share/claude-sync/claude-sync sync` directly through bash (nothing load-bearing depends on `~/.local/bin`). Claude Code on Windows uses Git Bash for hooks when available — make sure Git Bash is installed **before** starting Claude Code, or the hook fails (harmless, but no auto-sync).
- The `PATH="/opt/homebrew/bin:$PATH"` prefix in the hook command is a macOS-ism; on Windows/Linux the directory doesn't exist and the prefix is a no-op.
- No symlinks needed: `bootstrap.sh` installs `~/.local/bin/claude-sync` as a tiny exec shim (works without Developer Mode, never goes stale, and `claude-sync update` works from PATH). It exists purely for typing `claude-sync` in a terminal.
- Upstream claude-sync has two silent Windows bugs, both fixed in our private fork: (1) MSYS `md5sum` emits a binary marker (`hash *./file`) that breaks checksum parsing — sync reports "Everything in sync" while transferring **nothing**; (2) native `jq.exe` emits CRLF line endings — the trailing `\r` empties the enabledPlugins intersection, so `plugins.list` gets regenerated wrong (drops installed plugins) and syncs that upstream. `claude-sync update` pulls from the fork, so the fixes survive updates.

## Claude Code on the web

Web sessions run in a fresh container, so there is no claude-sync install there. The environment's setup script (Environment settings on claude.ai) is only these two lines:

```bash
git clone https://github.com/ddinkov10/claude-harness.git /opt/claude-harness
/opt/claude-harness/web-session-start.sh
```

`web-session-start.sh` finds out what runs it (the setup script, or the SessionStart hook that it writes into `settings.json`), what kind of session the container has, and which repos are in it. Then it sets up the container:

| Session | The `celetis` plugin and engine |
| --- | --- |
| Project thread with a checkout of `ddinkov10/celetis` | Both installed from `main`. |
| Bare session in a checkout of `ddinkov10/celetis` | The plugin of the checkout, through `CLAUDE_CODE_PLUGIN_DIRS`, and the engine of the checkout, through `celetis.source`. |
| Any other session | Both from the release that `settings.json` pins. |

- **Each session** gets `~/.claude/CLAUDE.md` (with both mode files appended), `skills/`, `agents/`, the MCP servers, `settings.json`, the plugins of `plugins.list`, and the plugins that its repos enable in `.claude/settings.json`. A project needs no cloud hook of its own.
- **A checkout of Celetis** also gets the Git mark `celetis.source`, `origin/HEAD`, the exact Bun version that it names, the engine packages, `actionlint`, and `hc`. Its verify gate and its tests need them.
- **A project thread** cannot run a hooks module and refuses every skill of a plugin that has one, so the script removes that module from the installed `celetis` plugin.
- **A resume, a clear, or a compaction** changes nothing. A session refuses the skills of a plugin that moves to another version after the session listed it.

The environment needs no variable for this. The script logs to `~/.claude/plugin-bootstrap.log` and prints nothing.

The environment snapshot rebuilds on its own when the setup script or allowed network hosts change, and about every 7 days; until then, the hook adds new skills but never removes deleted ones. A private marketplace needs a git credential in the container; without one its add fails with a warning and the rest still install.

## Daily use

Sync runs automatically at every Claude Code session start (SessionStart hook in the synced `settings.json`). Manual commands:

```bash
claude-sync status    # per-file sync state
claude-sync sync      # bidirectional sync
claude-sync diff      # local vs remote
claude-sync fix       # Claude-assisted conflict resolution
claude-sync resolve <files>  # accept local version
```

Known issue: `--dry-run` is unreliable (observed pushing anyway) — don't rely on it.

Re-run `~/claude-harness/bootstrap.sh` (idempotent) after adding a new marketplace to `claude-sync/settings.json` (registers it on this machine).

## Maintaining the claude-sync fork

`claude-sync update` pulls our private fork (Windows fixes included). To pull in upstream improvements (one-time `remote add` per machine, then merge and push):

```bash
git -C ~/.local/share/claude-sync remote add upstream https://github.com/baptisterajaut/claude-sync.git
```

```bash
git -C ~/.local/share/claude-sync fetch upstream && git -C ~/.local/share/claude-sync merge upstream/main && git -C ~/.local/share/claude-sync push origin main
```

## What is NOT synced

Machine-local by design: credentials, `history.jsonl`, `sessions/`, `transcripts/`, `cache/`, `projects/`, plugin cache, `settings.local.json`, `CLAUDE.local.md`.
