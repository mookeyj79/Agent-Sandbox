#!/usr/bin/env bats
# Image cleanup: _agent_sandbox_prune_images

load helpers

setup() {
    setup_fake_sbx
    data="$XDG_DATA_HOME/agent-sandbox"
    mkdir -p "$data/started" "$data/templates"
    # claude and opencode were started recently; codex last ran long ago.
    : > "$data/started/claude"
    : > "$data/started/opencode"
    : > "$data/started/codex"
    touch -t 202001010000 "$data/started/codex"
    # Rows as `sbx df --verbose` shows them: one image can be listed tagged and untagged. Each
    # recent agent's newest image (claude 3h, opencode 5d) stays even when unused.
    cat > "$FAKE_SBX_DIR/images" <<'ROWS'
docker.io/library/sandbox-kit-assembled 3344a263200166f7 55dabccee96c 0 2w
docker.io/sbx/claude <none> 55dabccee96c 0 2w
docker.io/library/sandbox-kit-assembled 8c076eb8c89a6a0d 6925fc818508 1 3h
docker.io/sbx/claude <none> 6925fc818508 1 3h
docker.io/sbx/claude <none> 01b847e74f7a 0 1w
docker.io/sbx/claude <none> fa91ca160b08 2 2d
docker.io/library/sandbox-kit-assembled 1d2e3f4a5b6c7d8e aaaa11112222 0 5d
docker.io/sbx/opencode <none> aaaa11112222 0 5d
docker.io/sbx/opencode <none> bbbb33334444 0 3w
docker.io/sbx/codex <none> cccc55556666 0 6w
ROWS
}

removals() { sbx_calls | grep '^template rm' || true; }

@test "removes each unused image that isn't the newest of a recently started agent, and keeps the ones in use" {
    _agent_sandbox_log_open test
    run _agent_sandbox_prune_images
    [ "$status" -eq 0 ]
    [[ "$(launch_log)" == *"Removing 4 unused sandbox images"* ]]
    [ "$(removals)" = $'template rm --force --no-input 55dabccee96c\ntemplate rm --force --no-input 01b847e74f7a\ntemplate rm --force --no-input bbbb33334444\ntemplate rm --force --no-input cccc55556666' ]
}

@test "keeps the newest kit and template of an agent started in the last 7 days, and nothing of one never started" {
    printf '%s\n' 'docker.io/sbx/opencode <none> aaaa11112222 0 3h' 'docker.io/sbx/opencode <none> bbbb33334444 0 2mo' \
        'docker.io/library/agent-sandbox-opencode 0123456789ab dddd77778888 0 1d' \
        'docker.io/library/sandbox-kit-assembled 0123456789abcdef dddd77778888 0 1d' \
        'docker.io/library/agent-sandbox-hc117b kit-0123456789ab ffff11112222 0 1d' \
        'docker.io/sbx/kiro <none> 999988887777 0 1d' \
        'docker.io/library/sandbox-kit-assembled fedcba9876543210 eeee99990000 0 9d' > "$FAKE_SBX_DIR/images"
    run _agent_sandbox_prune_images
    [ "$(removals)" = $'template rm --force --no-input bbbb33334444\ntemplate rm --force --no-input ffff11112222\ntemplate rm --force --no-input 999988887777\ntemplate rm --force --no-input eeee99990000' ]
}

@test "runs at every start" {
    _agent_sandbox_prune_images 2>/dev/null
    : > "$FAKE_SBX_DIR/calls"
    printf '%s\n' 'docker.io/sbx/claude <none> 6925fc818508 1 3h' 'docker.io/sbx/claude <none> 01b847e74f7a 0 1w' > "$FAKE_SBX_DIR/images"
    run _agent_sandbox_prune_images
    [ "$(removals)" = 'template rm --force --no-input 01b847e74f7a' ]
    [ ! -e "$data/images.lock" ]
}

@test "skips while another start's cleanup holds the lock, and takes over a lock over 10 minutes old" {
    : > "$data/images.lock"
    run _agent_sandbox_prune_images
    [ "$output" = "" ]
    [ "$(sbx_calls)" = "" ]
    [ -e "$data/images.lock" ]

    touch -t 202001010000 "$data/images.lock"
    _agent_sandbox_prune_images 2>/dev/null
    [ -n "$(removals)" ]
    [ ! -e "$data/images.lock" ]
}

@test "forgets the template of an agent not started recently, so its next start builds a new one" {
    echo 'agent-sandbox-claude:7e9ba32e28eb' > "$data/templates/claude"
    echo 'agent-sandbox-codex:7e9ba32e28eb' > "$data/templates/codex"
    echo 'agent-sandbox-kiro:7e9ba32e28eb' > "$data/templates/kiro"
    : > "$data/templates/claude.log"
    _agent_sandbox_prune_images 2>/dev/null
    [ -f "$data/templates/claude" ]
    [ -f "$data/templates/claude.log" ]
    [ ! -e "$data/templates/codex" ]
    [ ! -e "$data/templates/kiro" ]
}

@test "leaves images and templates alone when sbx df gives no table" {
    : > "$FAKE_SBX_DIR/images"
    echo fail > "$FAKE_SBX_DIR/df-fails"
    echo 'agent-sandbox-codex:7e9ba32e28eb' > "$data/templates/codex"
    run _agent_sandbox_prune_images
    [ "$(removals)" = "" ]
    [ -f "$data/templates/codex" ]
}

@test "says nothing when every image is in use" {
    printf '%s\n' 'docker.io/sbx/claude <none> 6925fc818508 1' > "$FAKE_SBX_DIR/images"
    run _agent_sandbox_prune_images
    [ "$output" = "" ]
    [ "$(removals)" = "" ]
}

@test "a failed removal is reported with the command, and the rest still go" {
    echo fail > "$FAKE_SBX_DIR/image-55dabccee96c"
    run _agent_sandbox_prune_images
    [ "$status" -eq 0 ]
    [[ "$output" == *"Couldn't remove image 55dabccee96c. To try now: sbx template rm 55dabccee96c"* ]]
    [[ "$(removals)" == *"01b847e74f7a"* ]]
}

@test "zsh: a start with no template yet cleans up and carries on" {
    command -v zsh >/dev/null || skip "zsh isn't installed"
    run zsh -fc "source '$REPO_ROOT/agent-sandbox.sh'; _agent_sandbox_mark_started claude; _agent_sandbox_prune_images && echo carried-on"
    [ "$status" -eq 0 ]
    [[ "$output" == *carried-on* && "$output" != *"no matches found"* ]]
    # and forgets an old agent's template, as in bash
    mkdir -p "$XDG_DATA_HOME/agent-sandbox/templates"
    : > "$XDG_DATA_HOME/agent-sandbox/templates/codex"; : > "$XDG_DATA_HOME/agent-sandbox/templates/claude"
    zsh -fc "source '$REPO_ROOT/agent-sandbox.sh'; _agent_sandbox_prune_images" 2>/dev/null
    [ ! -e "$XDG_DATA_HOME/agent-sandbox/templates/codex" ] && [ -e "$XDG_DATA_HOME/agent-sandbox/templates/claude" ]
}
