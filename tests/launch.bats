#!/usr/bin/env bats
# The whole `claude` function, end to end against the fake sbx.

load helpers

setup() {
    setup_fake_sbx
    # Skill sync is covered in skill-sync.bats; keep it quiet here.
    { for s in "$REPO_ROOT"/skills/*/; do basename "$s"; done
      printf '%s\n' "${_AGENT_SANDBOX_SKILL_REPOS[@]}"; } > "$HOME/.agent-sandbox-skills-added"
    date > "$HOME/.agent-sandbox-skills-updated"
    project="$BATS_TEST_TMPDIR/My Project"
    mkdir -p "$project"
    cd "$project"
    key=$(_agent_sandbox_project_key "$project")
    store="$XDG_DATA_HOME/claude-sandbox/history/$key"
}

calls_matching() { sbx_calls | grep -E "$1" || true; }

# A host claude that says what it was given, on PATH.
host_claude() {
    mkdir -p "$BATS_TEST_TMPDIR/hostbin"
    printf '#!/bin/sh\necho "host claude $*"\n' > "$BATS_TEST_TMPDIR/hostbin/claude"
    chmod +x "$BATS_TEST_TMPDIR/hostbin/claude"
    PATH="$BATS_TEST_TMPDIR/hostbin:$PATH"
}

@test "runs claude in a new sandbox, then saves history and deletes it" {
    mkdir -p "$store/projects/p"; echo s0 > "$store/projects/p/s0.jsonl"
    run claude --resume
    [ "$status" -eq 0 ]
    [[ "$(calls_matching '^create ')" == "create --no-input --name $key-"*" claude $project "* ]]
    [[ "$(calls_matching '^exec ')" == *"bash /tmp/agent-sandbox/setup.sh - - -"* ]]
    [[ "$(calls_matching '^exec ')" == *" claude --resume" ]]
    [ -n "$(calls_matching "^cp .*/sandbox $key-[a-z0-9]{4}:/tmp/agent-sandbox\$")" ]
    [ -n "$(calls_matching "^cp .*/$key $key-[a-z0-9]{4}:/tmp/agent-sandbox/history\$")" ]
    [ -n "$(calls_matching "^rm --force $key-")" ]
    [ -z "$(ls "$FAKE_SBX_DIR/sandboxes")" ]
}

@test "model, effort and permission mode are passed on as set, set-but-empty, or not set" {
    unset AGENT_SANDBOX_CLAUDE_PERMISSION_MODE
    AGENT_SANDBOX_CLAUDE_MODEL=sonnet AGENT_SANDBOX_CLAUDE_EFFORT= run claude
    [[ "$(calls_matching '^exec ')" == *"setup.sh =sonnet = -"* ]]
}

@test "doesn't start Claude in a sandbox whose setup failed" {
    touch "$FAKE_SBX_DIR/setup-fails"
    run claude
    [ "$status" -ne 0 ]
    [[ "$output" == *"ERROR: setting up $key-"*"failed (see above), so Claude wasn't started"* ]]
    [ -z "$(calls_matching ' claude$')" ]
}

@test "doesn't start Claude if the setup files can't be copied in" {
    PATH="$BATS_TEST_TMPDIR/bin:$PATH"
    mkdir -p "$BATS_TEST_TMPDIR/bin"
    printf '#!/bin/sh\n[ "$1" = cp ] && exit 1\nexec "%s" "$@"\n' "$REPO_ROOT/tests/fake-sbx/sbx" > "$BATS_TEST_TMPDIR/bin/sbx"
    chmod +x "$BATS_TEST_TMPDIR/bin/sbx"
    run claude
    [[ "$output" == *"ERROR: couldn't copy setup files and history into $key-"* ]]
    [ -z "$(calls_matching '^exec ')" ]
}

@test "earlier sessions are mounted read-only unless turned off" {
    mkdir -p "$HOME/.claude/projects"
    run claude
    [[ "$(calls_matching '^create ')" == *":/claude-history-sandbox:ro "*":/claude-history-host:ro" ]]
    : > "$FAKE_SBX_DIR/calls"
    AGENT_SANDBOX_SHARE_HISTORY=0 run claude
    [[ "$(calls_matching '^create ')" != *"claude-history"* ]]
}

@test "creates the history folder before mounting it, so sbx has nothing to ask" {
    rm -rf "$XDG_DATA_HOME/claude-sandbox"
    run claude
    [ "$status" -eq 0 ]
    [ -d "$XDG_DATA_HOME/claude-sandbox/history" ]
    [ "$(calls_matching '^create ' | wc -l)" -eq 1 ]
    [[ "$output" != *"couldn't mount earlier sessions"* ]]
}

@test "starts without the mounts if sbx rejects them" {
    touch "$FAKE_SBX_DIR/create-fails-with-mounts"
    run claude
    [ "$status" -eq 0 ]
    [[ "$output" == *"couldn't mount earlier sessions, starting without them"* ]]
    [ "$(calls_matching '^create ' | wc -l)" -eq 2 ]
    [ -n "$(calls_matching ' claude$')" ]
}

@test "stops at once with a plain message when the folder can't be a workspace" {
    touch "$FAKE_SBX_DIR/workspace-sensitive"
    run claude
    [ "$status" -ne 0 ]
    [[ "$output" == *"ERROR: "*"can't be a sandbox workspace"* ]]
    [[ "$output" != *"couldn't mount earlier sessions"* ]]
    [[ "$output" != *"sbx version"* ]]
    [ "$(calls_matching '^create ' | wc -l)" -eq 1 ]
    [ -z "$(calls_matching '^exec ')" ]
}

@test "keeps the sandbox when its history can't be saved" {
    # No setup run means no ~/.claude/projects in the sandbox, so the save fails.
    PATH="$BATS_TEST_TMPDIR/bin:$PATH"
    mkdir -p "$BATS_TEST_TMPDIR/bin"
    cat > "$BATS_TEST_TMPDIR/bin/sbx" <<EOF
#!/bin/sh
case "\$1 \$3" in "exec bash") exit 0 ;; esac
exec "$REPO_ROOT/tests/fake-sbx/sbx" "\$@"
EOF
    chmod +x "$BATS_TEST_TMPDIR/bin/sbx"
    run claude
    [[ "$output" == *"so the sandbox was kept"* ]]
    name=$(ls "$FAKE_SBX_DIR/sandboxes")
    [ "$(cat "$FAKE_SBX_DIR/sandboxes/$name/status")" = stopped ]
}

@test "cleans up a leftover sandbox from an earlier window before starting" {
    make_sandbox "$key-old1" stopped
    sandbox_file "$key-old1" /home/agent/.claude/projects/p/s1.jsonl s
    run claude
    [[ "$output" == *"cleaning up leftover sandbox $key-old1"* ]]
    [ -f "$store/projects/p/s1.jsonl" ]
}

@test "CLAUDE_NO_SANDBOX runs the host claude" {
    host_claude
    CLAUDE_NO_SANDBOX=1 run claude -p hi
    [ "$output" = "host claude -p hi" ]
    [ -z "$(sbx_calls)" ]
}

@test "claude-local runs the host claude, if there is one" {
    host_claude
    source "$REPO_ROOT/agent-sandbox.sh"
    run claude-local -p "hi there"
    [ "$output" = "host claude -p hi there" ]
    [ -z "$(sbx_calls)" ]
}

@test "claude-local isn't defined when there's no host claude" {
    # Only what sourcing the wrapper needs, so a real claude on this machine isn't found.
    mkdir -p "$BATS_TEST_TMPDIR/nobin"
    ln -s "$(command -v dirname)" "$BATS_TEST_TMPDIR/nobin/dirname"
    claude-local() { :; }   # left over from an earlier source
    local saved="$PATH"
    PATH="$BATS_TEST_TMPDIR/nobin"
    source "$REPO_ROOT/agent-sandbox.sh"
    PATH="$saved"
    ! type claude-local >/dev/null 2>&1
}

@test "says which commit of the wrapper is running" {
    run claude
    [[ "$output" == *"agent-sandbox ($(git -C "$REPO_ROOT" rev-parse --short HEAD)): starting $key-"* ]]
}

@test "removes unused images only after its own sandbox exists, so its image is kept" {
    run claude
    [ "$status" -eq 0 ]
    order=$(sbx_calls | grep -nE '^(create|df) ' | cut -d: -f2 | cut -d' ' -f1 | tr '\n' ' ')
    [ "$order" = "create df " ]
}

# ---- The rename from Claude-Sandbox (removed with the shims, after stage 3) ----------------

@test "the old claude-sandbox.sh loads the wrapper and says it was renamed, once per shell" {
    unset -f claude _agent_sandbox_main
    { source "$REPO_ROOT/claude-sandbox.sh"; source "$REPO_ROOT/claude-sandbox.sh"; } 2>"$BATS_TEST_TMPDIR/err"
    declare -F claude _agent_sandbox_main >/dev/null
    [ "$(grep -c 'claude-sandbox.sh is now agent-sandbox.sh' "$BATS_TEST_TMPDIR/err")" -eq 1 ]
    [ "$(wc -l < "$BATS_TEST_TMPDIR/err")" -eq 1 ]
}

@test "an old CLAUDE_SANDBOX_ setting still works, with one warning per shell naming the new one" {
    CLAUDE_SANDBOX_MODEL=opus
    CLAUDE_SANDBOX_PERMISSION_MODE=auto
    { claude; claude; } >/dev/null 2>"$BATS_TEST_TMPDIR/err"
    [ "$(grep -c 'CLAUDE_SANDBOX_MODEL.*AGENT_SANDBOX_CLAUDE_MODEL' "$BATS_TEST_TMPDIR/err")" -eq 1 ]
    [ "$(grep -c 'CLAUDE_SANDBOX_PERMISSION_MODE.*AGENT_SANDBOX_CLAUDE_PERMISSION_MODE' "$BATS_TEST_TMPDIR/err")" -eq 1 ]
    [ "$(calls_matching 'setup\.sh =opus - =auto$' | wc -l)" -eq 2 ]
}

@test "an old CLAUDE_SANDBOX_SHARE_HISTORY=0 still keeps earlier sessions out" {
    CLAUDE_SANDBOX_SHARE_HISTORY=0 run claude
    [[ "$(calls_matching '^create ')" != *"claude-history"* ]]
    [[ "$output" == *"AGENT_SANDBOX_SHARE_HISTORY"* ]]
}

@test "a new setting wins over its old name, silently" {
    CLAUDE_SANDBOX_MODEL=opus AGENT_SANDBOX_CLAUDE_MODEL=sonnet run claude
    [[ "$(calls_matching '^exec ')" == *"setup.sh =sonnet - -"* ]]
    [[ "$output" != *"CLAUDE_SANDBOX_MODEL"* ]]
}
