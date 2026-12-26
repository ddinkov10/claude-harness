# claude-harness

Claude Code harness synced across machines via claude-sync (git mode) — installed from our **private fork** [ddinkov10/claude-sync](https://github.com/ddinkov10/claude-sync) of [baptisterajaut/claude-sync](https://github.com/baptisterajaut/claude-sync), which carries Windows/MSYS fixes upstream lacks. Synced content lives in [`claude-sync/`](claude-sync/): `CLAUDE.md`, `settings.json`, `skills/`, `statusline/`, `plugins.list`.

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
EOF

# 5. Bootstrap: first sync (pulls harness config, including the SessionStart
# auto-sync hook), then register plugin marketplaces + install plugins
# (idempotent — re-run anytime)
~/claude-harness/bootstrap.sh
```

### Windows

claude-sync is a bash script — run everything below inside **Git Bash** (ships bash 4.4+; installed with [Git for Windows](https://gitforwindows.org)). Also install [jq](https://jqlang.github.io/jq/) and [gh](https://cli.github.com).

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

`web-session-start.sh` pulls the repo, writes `~/.claude/CLAUDE.md` (with both mode files appended), `skills/`, `agents/`, and a `settings.json` whose only hook runs the script itself again at every session start. It then runs `install-plugins.sh`, so a marketplace or plugin added to the repo after the environment snapshot was built is still installed. At each session start it also installs the plugins (and their marketplaces) that the session's own repo enables in its `.claude/settings.json`, because a cloud session does not install them; a project needs no cloud hook of its own. It installs the `celetis` engine at the ref of the `celetis` marketplace in `settings.json`: a release tag from npm, a branch from Git. If the session starts in a checkout of `ddinkov10/celetis`, or has one at `/home/user/celetis`, it also sets the global Git config `celetis.source` to that folder, so `celetis` runs the engine of that checkout, sets `origin/HEAD` there, and installs the exact Bun version that the checkout names, because the verify gate needs both. There it also installs the engine packages and the pinned `hc`, because the integration and browser tests need them. In a project thread it also removes the hooks module of the installed `celetis` plugin, because a thread refuses every skill of a plugin that has one. It logs to `~/.claude/plugin-bootstrap.log` and prints nothing.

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
