# Shared setup for the bash wrapper tests: a fake sbx on PATH, and a throwaway HOME.
# shellcheck shell=bash

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"

setup_fake_sbx() {
    export FAKE_SBX_DIR="$BATS_TEST_TMPDIR/sbx"
    export HOME="$BATS_TEST_TMPDIR/home"
    export XDG_DATA_HOME="$HOME/.local/share"
    unset XDG_STATE_HOME _AGENT_SANDBOX_LOG NO_COLOR   # launch.log goes in the throwaway HOME
    mkdir -p "$FAKE_SBX_DIR" "$HOME"
    : > "$FAKE_SBX_DIR/calls"
    # Start from none of the user's wrapper settings, so a test sees only what it sets.
    # shellcheck disable=SC2046  # one word per variable name
    unset $(compgen -v AGENT_SANDBOX_)
    # Templates have their own tests (template.bats), which turn them back on.
    export _AGENT_SANDBOX_TEMPLATE_MODE=off
    # Self-update has its own tests (self-update.bats), which turn it back on. Left on, every test
    # would fetch this repo's own clone.
    export AGENT_SANDBOX_NO_UPDATE=1
    # Sandbox size has its own tests (launch.bats), which set these back. Left at the defaults,
    # every `sbx create` call a test matches would carry --cpus and --memory.
    export AGENT_SANDBOX_CPUS=unset AGENT_SANDBOX_MEMORY=unset
    PATH="$REPO_ROOT/tests/fake-sbx:$PATH"
    # shellcheck source=agent-sandbox.sh  # paths are from the repo root, where CI runs
    source "$REPO_ROOT/agent-sandbox.sh"
}

# The sbx calls made so far, one per line, arguments joined by spaces.
sbx_calls() {
    python3 -c 'import json,sys
for line in open(sys.argv[1]): print(" ".join(json.loads(line)))' "$FAKE_SBX_DIR/calls"
}

# What the launches so far logged.
launch_log() { cat "$HOME/.local/state/agent-sandbox/launch.log"; }

# A sandbox in the fake, with a status and optional files: make_sandbox <name> <status>
make_sandbox() {
    mkdir -p "$FAKE_SBX_DIR/sandboxes/$1/fs"
    printf '%s' "$2" > "$FAKE_SBX_DIR/sandboxes/$1/status"
}

# Write a file inside a fake sandbox: sandbox_file <name> <path> <content>
sandbox_file() {
    local f="$FAKE_SBX_DIR/sandboxes/$1/fs/${2#/}"
    mkdir -p "$(dirname "$f")"
    printf '%s' "$3" > "$f"
}

# The rows of tests/agents.tsv, comments dropped: id, host binary, defines <id>, skills, settings,
# tab-separated. Agent-neutral tests run once per row.
agent_rows() { grep -v '^#' "$REPO_ROOT/tests/agents.tsv"; }
