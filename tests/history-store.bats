#!/usr/bin/env bats
# History store, close and sweep: _agent_sandbox_{project_key,new_name,store_of,prepare,
# save_history,close,sweep}

load helpers

setup() {
    setup_fake_sbx
    key=proj-0123abcd
    store="$XDG_DATA_HOME/agent-sandbox/history/claude/$key"
    box=claude-$key-x1y2
}

@test "project key: lowercase leaf plus a hash of the full path" {
    run _agent_sandbox_project_key "/home/me/My Project!"
    [ "$output" = "my-project-$(printf '%s' '/home/me/My Project!' | sha256sum | cut -c1-8)" ]
}

@test "project key: a folder with no usable name is 'root'" {
    run _agent_sandbox_project_key "/"
    [[ "$output" == root-* ]]
}

@test "new names carry the agent and are unique per window, but trace back to the store" {
    a=$(_agent_sandbox_new_name claude "$key"); b=$(_agent_sandbox_new_name claude "$key")
    [ "$a" != "$b" ]
    [[ "$a" =~ ^claude-$key-[a-z0-9]{4}$ ]]
    [ "$(_agent_sandbox_store_of "$a")" = "$store" ]
}

@test "store_of accepts names from older wrappers, rejects others" {
    # Before the project key lost its agent prefix, a sandbox was claude-<leaf>-<hash>[-<rand>]:
    # the same shape, so a leftover one still saves to history/claude/<key>.
    [ "$(_agent_sandbox_store_of "claude-$key")" = "$store" ]
    run _agent_sandbox_store_of "my-own-sandbox"
    [ "$status" -ne 0 ]
}

@test "prepare copies sandbox/ and the project's store into the sandbox" {
    mkdir -p "$store/projects/p"; echo s1 > "$store/projects/p/s1.jsonl"
    make_sandbox "$box" running
    _agent_sandbox_prepare "$box"
    [ "$(cat "$FAKE_SBX_DIR/sandboxes/$box/fs/tmp/agent-sandbox/history/projects/p/s1.jsonl")" = s1 ]
    [ -f "$FAKE_SBX_DIR/sandboxes/$box/fs/tmp/agent-sandbox/setup.sh" ]
}

@test "prepare works for a project seen for the first time" {
    make_sandbox "$box" running
    _agent_sandbox_prepare "$box"
    [ -d "$store" ]
}

@test "save_history merges sessions and copies prompt history" {
    mkdir -p "$store/projects/p"; echo old > "$store/projects/p/s0.jsonl"
    make_sandbox "$box" stopped
    sandbox_file "$box" /home/agent/.claude/projects/p/s1.jsonl new
    sandbox_file "$box" /home/agent/.claude/projects/lost+found/junk x
    sandbox_file "$box" /home/agent/.claude/history.jsonl prompts
    _agent_sandbox_save_history "$box"
    [ "$(cat "$store/projects/p/s0.jsonl")" = old ]
    [ "$(cat "$store/projects/p/s1.jsonl")" = new ]
    [ ! -e "$store/projects/lost+found" ]
    [ "$(cat "$store/history.jsonl")" = prompts ]
}

@test "save_history fails when the sandbox has no projects folder" {
    make_sandbox "$box" stopped
    run _agent_sandbox_save_history "$box"
    [ "$status" -ne 0 ]
}

@test "close deletes the sandbox once history is saved" {
    make_sandbox "$box" running
    sandbox_file "$box" /home/agent/.claude/projects/p/s1.jsonl s
    run _agent_sandbox_close "$box"
    [ "$status" -eq 0 ]
    [ ! -d "$FAKE_SBX_DIR/sandboxes/$box" ]
    [ -f "$store/projects/p/s1.jsonl" ]
}

@test "close keeps the sandbox, stopped, when the save fails" {
    make_sandbox "$box" running
    sandbox_file "$box" /home/agent/.claude/projects/p/s1.jsonl s
    touch "$FAKE_SBX_DIR/sandboxes/$box/fail-cp"
    run _agent_sandbox_close "$box"
    [ "$status" -ne 0 ]
    [[ "$output" == *"couldn't save history from $box, so the sandbox was kept"* ]]
    [ "$(cat "$FAKE_SBX_DIR/sandboxes/$box/status")" = stopped ]
}

@test "sweep closes our stopped sandboxes and leaves everything else" {
    make_sandbox "$box" stopped
    sandbox_file "$box" /home/agent/.claude/projects/p/s1.jsonl s
    make_sandbox "claude-$key-busy" running
    make_sandbox "someone-elses" stopped
    run _agent_sandbox_sweep
    [[ "$output" == *"cleaning up leftover sandbox $box"* ]]
    [ ! -d "$FAKE_SBX_DIR/sandboxes/$box" ]
    [ -d "$FAKE_SBX_DIR/sandboxes/claude-$key-busy" ]
    [ -d "$FAKE_SBX_DIR/sandboxes/someone-elses" ]
    [ -f "$store/projects/p/s1.jsonl" ]
}

@test "sweep reads the sbx ls table with or without the status dot" {
    make_sandbox "$box" stopped
    sandbox_file "$box" /home/agent/.claude/projects/p/s1.jsonl s
    make_sandbox "claude-$key-busy" running
    touch "$FAKE_SBX_DIR/ls-plain"
    _agent_sandbox_sweep 2>/dev/null
    [ ! -d "$FAKE_SBX_DIR/sandboxes/$box" ]
    [ -d "$FAKE_SBX_DIR/sandboxes/claude-$key-busy" ]
}

@test "sweep retries a sandbox whose save failed last time" {
    make_sandbox "$box" stopped
    touch "$FAKE_SBX_DIR/sandboxes/$box/fail-cp"
    _agent_sandbox_sweep 2>/dev/null
    [ -d "$FAKE_SBX_DIR/sandboxes/$box" ]
    rm "$FAKE_SBX_DIR/sandboxes/$box/fail-cp"
    sandbox_file "$box" /home/agent/.claude/projects/p/s1.jsonl s
    _agent_sandbox_sweep 2>/dev/null
    [ ! -d "$FAKE_SBX_DIR/sandboxes/$box" ]
}
