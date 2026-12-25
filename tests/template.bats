#!/usr/bin/env bats
# Templates: each agent's sandboxes start from a saved template with the tooling installed.

load helpers

setup() {
    setup_fake_sbx
    export _AGENT_SANDBOX_TEMPLATE_MODE=sync
    # Skill sync is covered in skill-sync.bats; keep it quiet here.
    printf '%s\n' "$_AGENT_SANDBOX_OWN_SKILLS" "${_AGENT_SANDBOX_SKILL_REPOS[@]}" > "$HOME/.agent-sandbox-skills-added"
    date > "$HOME/.agent-sandbox-skills-updated"
    mkdir -p "$FAKE_SBX_DIR/skills-store/land"
    # A cleanup already running elsewhere: the image prune skips.
    mkdir -p "$XDG_DATA_HOME/agent-sandbox" && : > "$XDG_DATA_HOME/agent-sandbox/images.lock"
    project="$BATS_TEST_TMPDIR/My Project"
    mkdir -p "$project"
    cd "$project"
    tdir="$XDG_DATA_HOME/agent-sandbox/templates"
    tools="$(git -C "$REPO_ROOT" hash-object sandbox/tools.sh | cut -c1-8)"
    base=7e9ba32e28eb-$tools
    kit=$base-$(date +%Y%m%d)   # the fake's default kit digest, cut to 12, the tooling's hash and today
    new=0123456789ab-$tools-$(date +%Y%m%d)   # the same for the changed kit
}

calls_matching() { sbx_calls | grep -E "$1" || true; }
session_creates() { calls_matching '^create ' | grep -v 'agent-sandbox-template-' || true; }
templates() { cut -d' ' -f1 "$FAKE_SBX_DIR/templates" 2>/dev/null || true; }

@test "the first start goes the normal way, then builds the template from a prep sandbox it removes" {
    local id host defines skills settings prep
    while IFS=$'\t' read -r id host defines skills settings; do
        : > "$FAKE_SBX_DIR/calls"
        prep="agent-sandbox-template-$id"
        run agent-sandbox --agent "$id"
        [ "$status" -eq 0 ]
        [[ "$(session_creates)" == "create --no-input --name $id-"*" $id $project "* ]]
        [ "$(calls_matching "^create .*--name $prep ")" = "create --no-input --name $prep $id" ]
        [ -n "$(calls_matching "^cp .*/sandbox $prep:/tmp/agent-sandbox\$")" ]
        [ -n "$(calls_matching "^exec $prep bash /tmp/agent-sandbox/setup.sh --template $id\$")" ]
        # Stopped before it's saved; removed whatever happened.
        [ "$(calls_matching "$prep" | grep -E '^(stop|template save|rm --force)' | cut -d' ' -f1-2)" = $'rm --force\nstop '"$prep"$'\ntemplate save\nrm --force' ]
        [ -n "$(calls_matching "^template save --no-input $prep agent-sandbox-$id:$kit\$")" ]
        [ -z "$(calls_matching "^exec $prep bash /tmp/agent-sandbox/launch.sh")" ]
        [ ! -d "$FAKE_SBX_DIR/sandboxes/$prep" ]
        [ "$(cat "$tdir/$id")" = "agent-sandbox-$id:$kit" ]
    done < <(agent_rows)
}

@test "the second start creates from the template, with the same workspace and mounts, and builds nothing" {
    agent-sandbox --agent claude 2>/dev/null
    : > "$FAKE_SBX_DIR/calls"
    run agent-sandbox --agent claude
    [ "$status" -eq 0 ]
    [[ "$(session_creates)" == "create --no-input --name claude-"*" -t agent-sandbox-claude:$kit claude $project "*":/agent-sandbox-history:ro"* ]]
    [ "$(session_creates | wc -l)" -eq 1 ]
    [ -z "$(calls_matching 'agent-sandbox-template-')" ]
    [ -z "$(calls_matching '^template save')" ]
    [ -n "$(calls_matching '^exec -i claude-.* bash /tmp/agent-sandbox/launch.sh --agent claude')" ]
}

@test "a changed kit: one normal start, then a rebuild that removes the old template's image" {
    agent-sandbox --agent claude 2>/dev/null
    old_image=$(cut -d' ' -f2 "$FAKE_SBX_DIR/templates")
    echo 0123456789abcdef0123 > "$FAKE_SBX_DIR/kit-claude"
    : > "$FAKE_SBX_DIR/calls"
    run agent-sandbox --agent claude
    [ "$status" -eq 0 ]
    # Tried from the stale template, saw the new kit, and started again from the kit.
    [ "$(session_creates | grep -c -- ' -t ')" -eq 1 ]
    [ "$(session_creates | grep -vc -- ' -t ')" -eq 1 ]
    [ -n "$(calls_matching "^template save --no-input agent-sandbox-template-claude agent-sandbox-claude:$new\$")" ]
    [ -n "$(calls_matching "^template rm --force --no-input $old_image\$")" ]
    [ "$(templates)" = "agent-sandbox-claude:$new" ]
    [ "$(cat "$tdir/claude")" = "agent-sandbox-claude:$new" ]
    : > "$FAKE_SBX_DIR/calls"
    agent-sandbox --agent claude 2>/dev/null
    [[ "$(session_creates)" == *" -t agent-sandbox-claude:$new claude "* ]]
}

@test "changed tooling: one normal start, without trying the old template, then a rebuild" {
    agent-sandbox --agent claude 2>/dev/null
    # As a template from before the tooling changed, or from before its hash or the day was in the tag.
    local old
    for old in 7e9ba32e28eb-00000000-20260101 "$base" 7e9ba32e28eb; do
        echo "agent-sandbox-claude:$old" > "$tdir/claude"
        : > "$FAKE_SBX_DIR/calls"
        run agent-sandbox --agent claude
        [ "$status" -eq 0 ]
        [[ "$output" != *"[!]"* ]]
        [ "$(session_creates | wc -l)" -eq 1 ]
        [ "$(session_creates | grep -c -- ' -t ')" -eq 0 ]
        [ "$(cat "$tdir/claude")" = "agent-sandbox-claude:$kit" ]
    done
}

# Make claude's template one built on day $1.
built_on() {
    sed -i.bak "s/agent-sandbox-claude:$kit/agent-sandbox-claude:$base-$1/" "$FAKE_SBX_DIR/templates"
    echo "agent-sandbox-claude:$base-$1" > "$tdir/claude"
    : > "$FAKE_SBX_DIR/calls"
}

@test "an updated agent: the start uses the old template, then rebuilds it" {
    agent-sandbox --agent claude 2>/dev/null
    built_on 20260101
    echo agent-updated > "$FAKE_SBX_DIR/prepare-says"
    run agent-sandbox --agent claude
    [ "$status" -eq 0 ]
    [[ "$output" != *agent-updated* ]]
    [ "$(session_creates | wc -l)" -eq 1 ]
    [[ "$(session_creates)" == *" -t agent-sandbox-claude:$base-20260101 claude "* ]]
    [ "$(cat "$tdir/claude")" = "agent-sandbox-claude:$kit" ]
    # This session runs on the old image, so the rebuild leaves it for the daily image prune.
    [ -z "$(calls_matching '^template rm')" ]
}

@test "an updated agent rebuilds the template once a day, and an old template alone doesn't" {
    agent-sandbox --agent claude 2>/dev/null
    : > "$FAKE_SBX_DIR/calls"
    echo agent-updated > "$FAKE_SBX_DIR/prepare-says"
    agent-sandbox --agent claude 2>/dev/null
    [ -z "$(calls_matching '^template save')" ]
    rm "$FAKE_SBX_DIR/prepare-says"
    built_on 20260101
    agent-sandbox --agent claude 2>/dev/null
    [ -z "$(calls_matching '^template save')" ]
    [[ "$(session_creates)" == *" -t agent-sandbox-claude:$base-20260101 claude "* ]]
}

@test "a failed create from the template falls back to the kit with a warning, then rebuilds" {
    agent-sandbox --agent claude 2>/dev/null
    touch "$FAKE_SBX_DIR/template-create-fails"
    : > "$FAKE_SBX_DIR/calls"
    run agent-sandbox --agent claude
    [ "$status" -eq 0 ]
    [[ "$output" == *"[!] Couldn't create claude-"*" from template agent-sandbox-claude:$kit, so it starts from claude's kit"*"sbx said: error: request failed: 403 Forbidden: pull failed for image \"agent-sandbox-claude:$kit\""* ]]
    [ "$(session_creates | grep -vc -- ' -t ')" -eq 1 ]
    [ -n "$(calls_matching '^exec -i claude-.* bash /tmp/agent-sandbox/launch.sh')" ]
    [ -n "$(calls_matching '^template save ')" ]
}

@test "the warning quotes sbx's error line even when stdout came after it" {
    [ "$(_agent_sandbox_sbx_said $'error: request failed: 403\r\nIMAGE\n  ○ image — checking…')" = 'error: request failed: 403' ]
    [ "$(_agent_sandbox_sbx_said $'one\n  two\n')" = two ]
}

@test "a failed save falls back to the normal start, removes the prep sandbox, and warns at the next start" {
    touch "$FAKE_SBX_DIR/template-save-fails"
    run agent-sandbox --agent claude
    [ "$status" -eq 0 ]
    [[ "$output" != *"[!]"* ]]
    [ ! -d "$FAKE_SBX_DIR/sandboxes/agent-sandbox-template-claude" ]
    [ ! -e "$tdir/claude" ]
    rm "$FAKE_SBX_DIR/template-save-fails"
    : > "$FAKE_SBX_DIR/calls"
    run agent-sandbox --agent claude
    [[ "$output" == *"[!] Couldn't build claude's template (sbx template save --no-input agent-sandbox-template-claude agent-sandbox-claude:$kit failed)"*"The next claude start tries again."* ]]
    # Normal start again, and this time the build works.
    [ "$(session_creates | grep -c -- ' -t ')" -eq 0 ]
    [ "$(cat "$tdir/claude")" = "agent-sandbox-claude:$kit" ]
    [ ! -e "$tdir/claude.warning" ]
}

@test "a failed tooling install keeps no template and names the log" {
    touch "$FAKE_SBX_DIR/template-setup-fails"
    agent-sandbox --agent claude 2>/dev/null
    [ -z "$(calls_matching '^template save')" ]
    [ ! -d "$FAKE_SBX_DIR/sandboxes/agent-sandbox-template-claude" ]
    grep -qF "Couldn't build claude's template (installing prek failed; log: $tdir/claude.failed.log)" "$tdir/claude.warning"
    # A build that works keeps the failed one's log.
    rm "$FAKE_SBX_DIR/template-setup-fails"
    agent-sandbox --agent claude 2>/dev/null
    [ -e "$tdir/claude" ]
    grep -q 'failed to install: prek' "$tdir/claude.failed.log"
}

@test "a start that began without a template doesn't build one another window has saved since" {
    agent-sandbox --agent claude 2>/dev/null
    : > "$FAKE_SBX_DIR/calls"
    _agent_sandbox_template_build claude 7e9ba32e28eb ""
    [ -z "$(sbx_calls)" ]
    [ ! -e "$tdir/claude.lock" ]
    # One that was there at the start is rebuilt.
    _agent_sandbox_template_build claude 7e9ba32e28eb "agent-sandbox-claude:$kit"
    [ -n "$(calls_matching '^template save ')" ]
}

@test "a failed rebuild says the earlier template is still used" {
    agent-sandbox --agent claude 2>/dev/null
    touch "$FAKE_SBX_DIR/template-setup-fails"
    _agent_sandbox_template_build claude 7e9ba32e28eb "agent-sandbox-claude:$kit"
    [ "$(cat "$tdir/claude.warning")" = "Couldn't rebuild claude's template (installing prek failed; log: $tdir/claude.failed.log), so claude sandboxes still start from the earlier one." ]
    [ "$(cat "$tdir/claude")" = "agent-sandbox-claude:$kit" ]
}

@test "a build already running for the agent isn't started twice; a lock over an hour old is taken over" {
    mkdir -p "$tdir"; touch "$tdir/claude.lock"
    agent-sandbox --agent claude 2>/dev/null
    [ -z "$(calls_matching 'agent-sandbox-template-')" ]
    touch -t 202001010000 "$tdir/claude.lock"   # long ago; BSD touch has no -d '2 hours ago'
    agent-sandbox --agent claude 2>/dev/null
    [ -n "$(calls_matching '^template save ')" ]
    [ ! -e "$tdir/claude.lock" ]
}

@test "an old template a running sandbox still uses isn't removed" {
    agent-sandbox --agent claude 2>/dev/null
    make_sandbox other-window running
    printf '%s' "agent-sandbox-claude:$kit" > "$FAKE_SBX_DIR/sandboxes/other-window/template"
    echo 0123456789abcdef0123 > "$FAKE_SBX_DIR/kit-claude"
    : > "$FAKE_SBX_DIR/calls"
    agent-sandbox --agent claude 2>/dev/null
    [ -n "$(calls_matching '^template save ')" ]
    [ -z "$(calls_matching '^template rm')" ]
    [ "$(templates | sort)" = "$(printf '%s\n' "agent-sandbox-claude:$new" "agent-sandbox-claude:$kit")" ]
}

@test "a workspace sbx refuses gives sbx's reason, without a template warning" {
    agent-sandbox --agent claude 2>/dev/null
    touch "$FAKE_SBX_DIR/workspace-sensitive"
    run agent-sandbox --agent claude
    [ "$status" -ne 0 ]
    [[ "$output" == *"can't be a sandbox workspace"* ]]
    [[ "$output" != *"from template"* ]]
}

@test "the sweep leaves a stopped prep sandbox alone while its build holds the lock (it is stopped to be saved)" {
    mkdir -p "$tdir" && : > "$tdir/claude.lock"
    make_sandbox agent-sandbox-template-claude stopped
    _AGENT_SANDBOX_TEMPLATE_MODE=off run agent-sandbox --agent claude
    [ -z "$(calls_matching '^exec agent-sandbox-template-claude ')" ]
    [ -d "$FAKE_SBX_DIR/sandboxes/agent-sandbox-template-claude" ]
}

@test "the image prune keeps the current template and removes a stale one" {
    printf '%s\n' 'docker.io/library/agent-sandbox-claude 0123456789ab aaaa00000001 0 1d' \
        'docker.io/library/agent-sandbox-claude 7e9ba32e28eb bbbb00000002 0 1w' \
        'docker.io/library/sandbox-kit-assembled 5aafdd24bb2a65a8 bbbb00000002 0 1w' \
        'docker.io/library/sandbox-kit-assembled 1111222233334444 cccc00000003 0 3d' \
        'docker.io/sbx/claude <none> cccc00000003 0 3d' > "$FAKE_SBX_DIR/images"
    rm "$XDG_DATA_HOME/agent-sandbox/images.lock"
    mkdir -p "$XDG_DATA_HOME/agent-sandbox/started" && : > "$XDG_DATA_HOME/agent-sandbox/started/claude"
    run _agent_sandbox_prune_images
    [ "$(calls_matching '^template rm')" = 'template rm --force --no-input bbbb00000002' ]
}

@test "outside the tests the build runs in the background and still finishes" {
    unset _AGENT_SANDBOX_TEMPLATE_MODE
    run agent-sandbox --agent claude
    [ "$status" -eq 0 ]
    for _ in $(seq 50); do [ -e "$tdir/claude" ] && [ ! -e "$tdir/claude.lock" ] && break; sleep 0.2; done
    [ "$(cat "$tdir/claude")" = "agent-sandbox-claude:$kit" ]
    [ ! -d "$FAKE_SBX_DIR/sandboxes/agent-sandbox-template-claude" ]
}
