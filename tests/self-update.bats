#!/usr/bin/env bats
# Self-update: _agent_sandbox_self_update <clone>, and the commands that rerun on the new code.

load helpers

setup() {
    setup_fake_sbx
    export GIT_AUTHOR_NAME=test GIT_AUTHOR_EMAIL=test@example.com
    export GIT_COMMITTER_NAME=test GIT_COMMITTER_EMAIL=test@example.com
    export GIT_CONFIG_GLOBAL="$BATS_TEST_TMPDIR/gitconfig"
    : > "$GIT_CONFIG_GLOBAL"
    unset AGENT_SANDBOX_NO_UPDATE
    origin="$BATS_TEST_TMPDIR/origin.git"
    work="$BATS_TEST_TMPDIR/work"     # someone else's clone, pushing to origin
    clone="$BATS_TEST_TMPDIR/clone"   # the clone under test
    git init --quiet --bare --initial-branch=main "$origin"
    git clone --quiet "$origin" "$work" 2>/dev/null
    git -C "$work" switch --quiet -c main
    echo one > "$work/file"
    git -C "$work" add file
    git -C "$work" commit --quiet -m one
    git -C "$work" push --quiet origin main
    git clone --quiet "$origin" "$clone"
    stamp="$HOME/.agent-sandbox-updated"
}

# Push a commit to origin from the other clone: push_commit <message>
push_commit() {
    echo "$1" >> "$work/file"
    git -C "$work" commit --quiet -am "$1"
    git -C "$work" push --quiet origin main
}

head_of() { git -C "$1" rev-parse --short HEAD; }

@test "fast-forwards a clean clone on the default branch and says so" {
    old=$(head_of "$clone")
    push_commit two
    push_commit three
    run _agent_sandbox_self_update "$clone"
    [ "$status" -eq 0 ]
    [ "$(head_of "$clone")" = "$(head_of "$work")" ]
    [ "$output" = "[*] Updated Agent-Sandbox $old -> $(head_of "$work") (2 commits)" ]
    [ -f "$stamp" ]
}

@test "an interactive shell doesn't announce the time limit's background jobs" {
    local sh out
    for sh in bash zsh; do
        command -v "$sh" >/dev/null || continue
        # Typed at a terminal, as the shell reports jobs only there.
        cat > "$BATS_TEST_TMPDIR/type.py" <<'PY'
import os, pty, sys
pid, fd = pty.fork()
if pid == 0:
    os.execvp(sys.argv[1], sys.argv[1:-1])
os.write(fd, sys.argv[-1].encode())
out = b""
while True:
    try:
        data = os.read(fd, 65536)
    except OSError:
        break
    if not data:
        break
    out += data
os.waitpid(pid, 0)
sys.stdout.write(out.decode(errors="replace"))
PY
        local quiet=(--norc --noprofile -i)
        [ "$sh" = zsh ] && quiet=(-fi)
        out="$(python3 "$BATS_TEST_TMPDIR/type.py" "$sh" "${quiet[@]}" "source '$REPO_ROOT/agent-sandbox.sh'"$'\n'"_agent_sandbox_with_limit 9 sleep 0.2; echo ran=\$?"$'\nexit\n')"
        [[ "$out" == *"ran=0"* ]]
        ! grep -E '^\[[0-9]+\]' <<<"${out//$'\r'/}" || { echo "$sh: $out"; false; }
    done
}

@test "says nothing when the clone is already current" {
    run _agent_sandbox_self_update "$clone"
    [ "$status" -eq 1 ]
    [ "$output" = "" ]
    [ -f "$stamp" ]
}

@test "leaves a clone with local changes alone, and says how to update" {
    old=$(head_of "$clone")
    push_commit two
    echo mine >> "$clone/file"
    run _agent_sandbox_self_update "$clone"
    [ "$status" -eq 1 ]
    [ "$(head_of "$clone")" = "$old" ]
    [[ "$output" == *"Updates available, but $clone has local changes or commits"* ]]
    [[ "$output" == *"git -C '$clone' pull"* ]]
    [ "$(tail -c 5 "$clone/file")" = "mine" ]
}

@test "leaves a clone with local commits alone" {
    old=$(head_of "$clone")
    push_commit two
    echo mine > "$clone/other"
    git -C "$clone" add other
    git -C "$clone" commit --quiet -m mine
    mine=$(head_of "$clone")
    run _agent_sandbox_self_update "$clone"
    [ "$status" -eq 1 ]
    [ "$(head_of "$clone")" = "$mine" ]
    [[ "$output" == *"Updates available, but $clone has local changes or commits"* ]]
}

@test "untracked files don't count as local changes" {
    push_commit two
    echo scratch > "$clone/notes.txt"
    run _agent_sandbox_self_update "$clone"
    [ "$status" -eq 0 ]
    [ "$(head_of "$clone")" = "$(head_of "$work")" ]
}

@test "does nothing, quietly, on another branch" {
    git -C "$clone" switch --quiet -c feature
    old=$(head_of "$clone")
    push_commit two
    run _agent_sandbox_self_update "$clone"
    [ "$status" -eq 1 ]
    [ "$output" = "" ]
    [ "$(head_of "$clone")" = "$old" ]
}

@test "does nothing, quietly, in a folder that isn't a git clone" {
    plain="$BATS_TEST_TMPDIR/plain"
    mkdir -p "$plain"
    run _agent_sandbox_self_update "$plain"
    [ "$status" -eq 1 ]
    [ "$output" = "" ]
}

@test "does nothing, quietly, in a folder inside some other repo" {
    mkdir -p "$work/sub"
    run _agent_sandbox_self_update "$work/sub"
    [ "$status" -eq 1 ]
    [ "$output" = "" ]
}

@test "checks at most once a day" {
    date > "$stamp"
    old=$(head_of "$clone")
    push_commit two
    run _agent_sandbox_self_update "$clone"
    [ "$status" -eq 1 ]
    [ "$(head_of "$clone")" = "$old" ]

    touch -d '2 days ago' "$stamp"
    run _agent_sandbox_self_update "$clone"
    [ "$status" -eq 0 ]
}

@test "AGENT_SANDBOX_NO_UPDATE=1 turns it off" {
    old=$(head_of "$clone")
    push_commit two
    AGENT_SANDBOX_NO_UPDATE=1 run _agent_sandbox_self_update "$clone"
    [ "$status" -eq 1 ]
    [ "$output" = "" ]
    [ "$(head_of "$clone")" = "$old" ]
    [ ! -e "$stamp" ]
}

@test "a failed fetch warns once, keeps this version, and waits a day to retry" {
    git -C "$clone" remote set-url origin "$BATS_TEST_TMPDIR/gone.git"
    run _agent_sandbox_self_update "$clone"
    [ "$status" -eq 1 ]
    [[ "$output" == "[!] Couldn't check for updates to $clone"* ]]
    [[ "$output" == *"git -C '$clone' pull --ff-only"* ]]
    [ "$(printf '%s\n' "$output" | wc -l)" -eq 1 ]
    [ -f "$stamp" ]
    run _agent_sandbox_self_update "$clone"
    [ "$output" = "" ]
}

# A clone holding this wrapper, whose next commit on origin replaces _agent_sandbox_main and the
# host binary's command, so a test can see which version ran.
wrapper_clone() {
    cp "$REPO_ROOT/agent-sandbox.sh" "$work/agent-sandbox.sh"
    git -C "$work" add agent-sandbox.sh
    git -C "$work" commit --quiet -m wrapper
    git -C "$work" push --quiet origin main
    git -C "$clone" pull --quiet --ff-only
    # shellcheck source=agent-sandbox.sh
    source "$clone/agent-sandbox.sh"
    cat >> "$work/agent-sandbox.sh" <<'EOF'
_agent_sandbox_main() { echo "new main: $*"; }
_agent_sandbox_host_command() { echo echo "new host:"; }
_agent_sandbox_define_commands
EOF
    git -C "$work" commit --quiet -am "new wrapper"
    git -C "$work" push --quiet origin main
}

@test "agent-sandbox reruns on the new wrapper after an update" {
    wrapper_clone
    run agent-sandbox --agent claude -p hi
    [ "$status" -eq 0 ]
    [[ "$output" == *"[*] Updated Agent-Sandbox "*" (1 commit)"* ]]
    [[ "$output" == *"new main: claude -p hi"* ]]
    [ "$(sbx_calls)" = "" ]
}

@test "<id> reruns on the new wrapper after an update" {
    wrapper_clone
    run claude -p hi
    [ "$status" -eq 0 ]
    [[ "$output" == *"new main: claude -p hi"* ]]
}

@test "<id>-local reruns on the new wrapper after an update" {
    mkdir -p "$BATS_TEST_TMPDIR/bin"
    printf '#!/bin/sh\necho "old host: $*"\n' > "$BATS_TEST_TMPDIR/bin/claude"
    chmod +x "$BATS_TEST_TMPDIR/bin/claude"
    PATH="$BATS_TEST_TMPDIR/bin:$PATH"
    wrapper_clone
    run claude-local -p hi
    [ "$status" -eq 0 ]
    [[ "$output" == *"new host: -p hi"* ]]
}

@test "a wrapper changed on disk by anything else is loaded before the command runs" {
    wrapper_clone
    git -C "$clone" pull --quiet --ff-only   # as by hand, or from another window
    export AGENT_SANDBOX_NO_UPDATE=1
    claude -p one > "$BATS_TEST_TMPDIR/out"   # no run: the reload has to last in this shell
    agent-sandbox --agent claude -p two >> "$BATS_TEST_TMPDIR/out"
    [ "$(cat "$BATS_TEST_TMPDIR/out")" = "new main: claude -p one
new main: claude -p two" ]
    [ "$(sbx_calls)" = "" ]
}

@test "a changed wrapper that can't be loaded is tried once, not forever" {
    wrapper_clone
    _agent_sandbox_main() { echo "loaded main: $*"; }
    echo 'if' > "$clone/agent-sandbox.sh"
    AGENT_SANDBOX_NO_UPDATE=1 run claude -p hi
    [ "$status" -eq 0 ]
    [[ "$output" == *"loaded main: claude -p hi"* ]]
}

@test "the agent list (no --agent) doesn't self-update" {
    wrapper_clone
    old=$(head_of "$clone")
    run agent-sandbox
    [ "$status" -eq 2 ]
    [ "$(head_of "$clone")" = "$old" ]
}
