#!/usr/bin/env bats
# What the wrapper prints and logs (docs/adr/0006), against tests/fake-sbx. The PowerShell side is
# tests/messages.Tests.ps1.

load helpers

setup() {
    setup_fake_sbx
    cd "$(mktemp -d "$BATS_TEST_TMPDIR/proj.XXXX")" || return 1
}

@test "a launch prints that it starts and that it saves the history, and nothing else" {
    run agent-sandbox --agent claude
    [ "$status" -eq 0 ]
    [ "$(grep -c '^\[' <<< "$output")" = 2 ]
    [[ "$output" == *"[*] Starting claude-"*"[*] Saving history...done."* ]]
}

@test "setup's marked lines become the wrapper's, and the rest goes to the log" {
    printf '%s\n' '[*] Installing tooling...' '[D] quiet detail' 'raw apt line' '[!] Careful' > "$FAKE_SBX_DIR/prepare-errs"
    run agent-sandbox --agent claude
    [ "$status" -eq 0 ]
    [[ "$output" == *"[*] Installing tooling..."*"[!] Careful"* ]]
    [[ "$output" != *"quiet detail"* && "$output" != *"raw apt line"* ]]
    [[ "$(launch_log)" == *"[D] quiet detail"*"    raw apt line"* ]]
    AGENT_SANDBOX_DEBUG=1 run agent-sandbox --agent claude
    [[ "$output" == *"[D] quiet detail"*"    raw apt line"* ]]
}

@test "a failed setup shows the end of its own output, and where the log is" {
    seq 1 15 > "$FAKE_SBX_DIR/prepare-errs"; : > "$FAKE_SBX_DIR/setup-fails"
    run agent-sandbox --agent claude
    [[ "$output" == *"[X] Setting up claude-"*" failed, so claude wasn't started"*"    15"*"    Log: $HOME/.local/state/agent-sandbox/launch.log"* ]]
    [[ "$output" != *$'\n    5\n'* ]]
}

@test "the plain command logs its launch as agent-sandbox does" {
    run claude
    [[ "$(launch_log)" == *"--agent claude ==="*"[*] Starting claude-"* ]]
}

@test "the same in zsh" {
    command -v zsh >/dev/null || skip "zsh isn't installed"
    printf '%s\n' '[!] Careful' 'raw apt line' > "$FAKE_SBX_DIR/prepare-errs"
    run zsh -fc "source '$REPO_ROOT/agent-sandbox.sh'; agent-sandbox --agent claude"
    [ "$status" -eq 0 ]
    [[ "$output" == *"[*] Starting claude-"*"[!] Careful"*"[*] Saving history...done."* ]]
    [[ "$output" != *"raw apt line"* && "$output" != *"exit-status"* ]]
}

@test "only the marker is colored, on a terminal, and never with NO_COLOR" {
    tty_run() { python3 -c 'import os, pty, sys; pty.spawn(sys.argv[1:], lambda fd: os.read(fd, 4096))' bash -c "source '$REPO_ROOT/agent-sandbox.sh'; _agent_sandbox_warn hello" < /dev/null; }
    run tty_run
    [[ "$output" == *$'\e[33m[!]\e[0m hello'* ]]
    NO_COLOR=1 run tty_run
    [[ "$output" == *"[!] hello"* && "$output" != *$'\e['* ]]
}

@test "the log is private, becomes .1 when full, and five old ones are kept" {
    local i dir="$HOME/.local/state/agent-sandbox"
    for i in 1 2 3 4 5 6 7 8; do _AGENT_SANDBOX_LOG_MAX=1 _agent_sandbox_log_open "run$i"; done
    [ "$(cd "$dir" && echo *)" = "launch.log launch.log.1 launch.log.2 launch.log.3 launch.log.4 launch.log.5" ]
    [[ "$(cat "$dir/launch.log")" == *run8* && "$(cat "$dir/launch.log.5")" == *run3* ]]
    [ "$(ls -l "$dir/launch.log" | cut -c1-10)" = "-rw-------" ]
}

@test "a log that can't be written doesn't stop a launch" {
    mkdir -p "$HOME/.local"; : > "$HOME/.local/state"
    run agent-sandbox --agent claude
    [ "$status" -eq 0 ]
    [[ "$output" == *"[*] Saving history...done."* && "$output" != *"Log:"* ]]
}
