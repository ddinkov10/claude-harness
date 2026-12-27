#!/usr/bin/env bash
# Prepares a Claude Code cloud container for the session that it runs. The setup
# script of the environment runs this script, and settings.json then runs it again
# as the SessionStart hook, because a snapshot can be some days old.
# README.md, "Claude Code on the web", gives the result for each kind of session.
# All output goes to the log: hook stdout would enter the session context.
set -euo pipefail

HARNESS=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
SYNC="$HARNESS/claude-sync"
CLAUDE_DIR="$HOME/.claude"
SETTINGS="$CLAUDE_DIR/web-settings.json"

mkdir -p "$CLAUDE_DIR"
exec >>"$CLAUDE_DIR/plugin-bootstrap.log" 2>&1

warn() { echo "warning: $*"; }

# --- What runs this script, and for which session ---

# Only a hook has CLAUDE_PROJECT_DIR, and its input names the event. The update
# below passes the event on, because stdin can be read only once.
if [[ -n "${1:-}" ]]; then
    event=$1
elif [[ -n "${CLAUDE_PROJECT_DIR:-}" ]]; then
    event=$(jq -r '.source // empty') || true
    event=${event:-startup}
else
    event=setup
fi
exec </dev/null
echo "=== web-session-start $event $(date -u +%FT%TZ) ==="

# The container is ready already. A second run could move the celetis plugin to
# another version, and a session then refuses the skills that it listed.
case $event in resume | clear | compact) exit 0 ;; esac

before=$(git -C "$HARNESS" rev-parse HEAD)
git -C "$HARNESS" pull -q
if [[ "$(git -C "$HARNESS" rev-parse HEAD)" != "$before" ]]; then exec "$HARNESS/web-session-start.sh" "$event"; fi

# A bare session starts in its repo. A project thread and the setup script start in
# the folder that holds the repos.
start_dir=${CLAUDE_PROJECT_DIR:-$PWD}
repos=()
celetis_checkout=
for dir in "$start_dir" "$start_dir"/*/; do
    dir=${dir%/}
    origin=$(git -C "$dir" remote get-url origin 2>/dev/null) || continue
    repos+=("$dir")
    if [[ "$origin" =~ ^https://github\.com/ddinkov10/celetis(\.git)?$ ]]; then celetis_checkout=$dir; fi
    if [[ "$dir" == "$start_dir" ]]; then break; fi
done

# Only a hook sees the entrypoint. The setup script sees the shared folder of the
# project, which only the container of a thread mounts.
session=bare
if [[ "${CLAUDE_CODE_ENTRYPOINT:-}" == remote_projects ]] || mountpoint -q /mnt/project-files/; then session=thread; fi

# Work on Celetis uses its main, not the pinned release. A bare session reads the
# plugin of the checkout through CLAUDE_CODE_PLUGIN_DIRS. A thread ignores that
# variable, so it installs the plugin and the engine from main. The snapshot of a
# bare session can later serve another repo, so what it installs is always the release.
celetis_ref=
if [[ $session == thread && -n "$celetis_checkout" ]]; then celetis_ref=main; fi
echo "session: $session; repos: ${repos[*]:-none}; celetis checkout: ${celetis_checkout:-none}"

tmp=$(mktemp -d "$HOME/.web-session-start.XXXXXX")
trap 'rm -rf "$tmp"' EXIT

# --- The steps ---

write_config() {
    cat "$SYNC/CLAUDE.md" "$SYNC/professional-mode.md" "$SYNC/superdinq-mode.md" >"$CLAUDE_DIR/CLAUDE.md"
    cp -rf "$SYNC/skills" "$SYNC/agents" "$CLAUDE_DIR/"

    [[ -s "$HOME/.claude.json" ]] || echo '{}' >"$HOME/.claude.json"
    jq --slurpfile s "$SYNC/mcp-servers.json" '.mcpServers = $s[0]' "$HOME/.claude.json" >"$tmp/claude.json"
    mv -f "$tmp/claude.json" "$HOME/.claude.json"

    # The synced hooks and the status line serve the local machines. The land allow is
    # in the untracked settings.local.json of each product, which a clone lacks.
    jq --arg hook "$HARNESS/web-session-start.sh" --arg session "$session" --arg ref "$celetis_ref" '
        del(.statusLine)
        | .hooks = {SessionStart: [{matcher: "", hooks: [{type: "command", command: $hook, timeout: 120}]}]}
        | .permissions.allow = ((.permissions.allow // []) + ["Bash(celetis --agent claude land *)"] | unique)
        | if $ref != "" then .extraKnownMarketplaces.celetis.source.ref = $ref else . end
        | if $session == "bare" then .env.CLAUDE_CODE_PLUGIN_DIRS = "/home/user/celetis/plugins/celetis" else . end
    ' "$SYNC/settings.json" >"$SETTINGS"
    # `claude plugin` rewrites settings.json, so the later steps read $SETTINGS.
    cp -f "$SETTINGS" "$CLAUDE_DIR/settings.json"
}

install_plugins() {
    "$HARNESS/install-plugins.sh" "$SETTINGS"
    # An old snapshot holds an old celetis; `plugin install` does not update it.
    claude plugin marketplace update celetis || warn "could not update marketplace celetis"
    claude plugin update celetis@celetis || warn "could not update celetis@celetis"
}

bun_floor() { sed -n "s/^export const bunFloor = '\(.*\)';/\1/p" "$1/engine/lib/config/core.ts"; }
install_bun() {
    local dest
    dest=$(readlink -f "$(command -v bun || echo /usr/local/bin/bun)")
    curl -fsSL -o "$tmp/bun.zip" "https://github.com/oven-sh/bun/releases/download/bun-v$1/bun-linux-x64.zip" &&
        python3 -m zipfile -e "$tmp/bun.zip" "$tmp" &&
        install -m 755 "$tmp/bun-linux-x64/bun" "$dest.new" &&
        mv -f "$dest.new" "$dest"
}

# The plugin runs the engine, so both come from the same ref.
install_engine() {
    local ref floor
    ref=$(jq -r '.extraKnownMarketplaces.celetis.source.ref // "main"' "$SETTINGS")
    git clone -q -c advice.detachedHead=false --branch "$ref" https://github.com/ddinkov10/celetis.git "$tmp/celetis" &&
        floor=$(bun_floor "$tmp/celetis") &&
        { bun -e "process.exit(Bun.semver.satisfies(Bun.version, '>=$floor') ? 0 : 1)" 2>/dev/null || install_bun "$floor"; } &&
        if [[ $ref == v[0-9]* ]]; then
            # The engine refuses to install from a clone of a tag. $tmp keeps the bunfig.toml of the project out.
            (cd "$tmp" && DO_NOT_TRACK=1 bunx "celetis@${ref#v}" install)
        else
            bun install --cwd="$tmp/celetis/engine" --frozen-lockfile --production --ignore-scripts &&
                BUN_RUNTIME_TRANSPILER_CACHE_PATH=0 DO_NOT_TRACK=1 bun --no-env-file --no-install --config=/dev/null --no-macros "$tmp/celetis/engine/celetis" install
        fi &&
        ln -sf "$HOME/.local/bin/celetis" /usr/local/bin/celetis
}

# A project thread cannot run a hooks module, and it refuses each skill of a plugin
# that has one. The celetis skills also work without it. The thread reads the plugin
# hooks again only after settings.json changes.
drop_hooks_module() {
    local file
    for file in "$CLAUDE_DIR"/plugins/cache/celetis/celetis/*/hooks/hooks.json; do
        jq 'del(.modules)' "$file" >"$tmp/hooks.json" && mv -f "$tmp/hooks.json" "$file"
    done
    touch "$CLAUDE_DIR/settings.json"
}

# What the verify gate and the tests of Celetis need: the mark that makes `celetis`
# run the engine of the checkout, origin/HEAD, the exact Bun version of the checkout,
# the engine packages, actionlint, and hc.
prepare_celetis_checkout() {
    local tools="$HOME/.local/share/celetis-tools" bun_version
    local run=(bun --no-env-file --no-install --config=/dev/null --no-macros)
    git config --global --replace-all celetis.source "$celetis_checkout"
    git -C "$celetis_checkout" remote set-head origin --auto || warn "could not set origin/HEAD"
    bun_version=$(bun_floor "$celetis_checkout")
    [[ "$(bun --version)" == "$bun_version" ]] || install_bun "$bun_version" || warn "could not install Bun $bun_version"
    (cd "$celetis_checkout" &&
        "${run[@]}" scripts/worktree-setup.ts &&
        "${run[@]}" scripts/install-tools.ts "$tools" --herdr-core &&
        ln -sf "$tools/bin/actionlint" "$tools/bin/hc" /usr/local/bin/) || warn "could not install the tools of the checkout"
}

# A cloud session does not install the plugins that the settings of a repo enable.
install_repo_plugins() {
    local settings=$1/.claude/settings.json name
    [[ -f "$settings" ]] || return 0
    for name in $(jq -r '.extraKnownMarketplaces // {} | .[].source | .repo // .url // empty' "$settings"); do
        claude plugin marketplace add "$name" || warn "could not add marketplace $name"
    done
    for name in $(jq -r '.enabledPlugins // {} | to_entries[] | select(.value == true) | .key' "$settings"); do
        claude plugin install "$name" --scope user || warn "could not install $name"
    done
}

# --- The setup ---

write_config
install_plugins
install_engine || warn "could not install the celetis engine"
if [[ -n "$celetis_checkout" ]]; then prepare_celetis_checkout; fi
# The snapshot of a bare session can later serve another repo.
if [[ $session == thread || $event != setup ]]; then
    for repo in "${repos[@]}"; do install_repo_plugins "$repo"; done
fi
if [[ $session == thread ]]; then drop_hooks_module; fi
echo "=== done $(date -u +%FT%TZ) ==="
