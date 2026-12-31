#!/usr/bin/env bats
# The whole `claude` function, end to end against the fake sbx.

load helpers

setup() {
    setup_fake_sbx
    # Skill sync is covered in skill-sync.bats; keep it quiet here.
    printf '%s\n' "$_AGENT_SANDBOX_OWN_SKILLS" "${_AGENT_SANDBOX_SKILL_REPOS[@]}" > "$HOME/.agent-sandbox-skills-added"
    date > "$HOME/.agent-sandbox-skills-updated"
    project="$BATS_TEST_TMPDIR/My Project"
    mkdir -p "$project"
    # Keys come from the resolved path (macOS's /tmp is a symlink).
    project="$(cd "$project" && pwd -P)"
    cd "$project"
    key=$(_agent_sandbox_project_key "$project")
    store="$XDG_DATA_HOME/agent-sandbox/history/claude/$key"
}

calls_matching() { sbx_calls | grep -E "$1" || true; }

# A host claude that says what it was given, on PATH.
host_claude() {
    mkdir -p "$BATS_TEST_TMPDIR/hostbin"
    printf '#!/bin/sh\necho "host claude $*"\n' > "$BATS_TEST_TMPDIR/hostbin/claude"
    chmod +x "$BATS_TEST_TMPDIR/hostbin/claude"
    PATH="$BATS_TEST_TMPDIR/hostbin:$PATH"
}

@test "runs each agent in a new sandbox, then saves its history and deletes it" {
    local id host defines skills settings box
    while IFS=$'\t' read -r id host defines skills settings; do
        : > "$FAKE_SBX_DIR/calls"
        local s="$XDG_DATA_HOME/agent-sandbox/history/$id/$key"
        mkdir -p "$s"; echo kept > "$s/old"
        # What the agent's save step writes to out/.
        mkdir -p "$FAKE_SBX_DIR/save/sub"; echo new > "$FAKE_SBX_DIR/save/sub/new"
        run agent-sandbox --agent "$id" --resume "two words"
        [ "$status" -eq 0 ]
        [[ "$(calls_matching '^create ')" == "create --no-input --name $id-$key-"*" $id $project "* ]]
        box=$(calls_matching '^create ' | cut -d' ' -f4)
        [[ "$box" =~ ^$id-$key-[a-z0-9]{4}$ ]]
        [ -n "$(calls_matching "^cp .*/sandbox $box:/tmp/agent-sandbox\$")" ]
        [ -n "$(calls_matching "^cp .*/$id/$key $box:/tmp/agent-sandbox/history\$")" ]
        [ -n "$(calls_matching "^exec $box bash /tmp/agent-sandbox/setup.sh --agent $id ")" ]
        [ -n "$(calls_matching "^exec -i $box bash /tmp/agent-sandbox/launch.sh --agent $id --resume two words\$")" ]
        [ -n "$(calls_matching "^exec $box bash /tmp/agent-sandbox/setup.sh --agent $id --save\$")" ]
        [ -n "$(calls_matching "^cp $box:/tmp/agent-sandbox/out ")" ]
        [ -n "$(calls_matching "^rm --force $box\$")" ]
        [ "$(cat "$s/old")" = kept ]
        [ "$(cat "$s/sub/new")" = new ]
        [ -z "$(ls "$FAKE_SBX_DIR/sandboxes")" ]
    done < <(agent_rows)
}

@test "claude runs Claude Code as before: agent-sandbox --agent claude" {
    run claude --resume
    [ "$status" -eq 0 ]
    [[ "$(calls_matching '^create ')" == "create --no-input --name claude-$key-"*" claude $project "* ]]
    [[ "$(calls_matching '^exec ')" == *"bash /tmp/agent-sandbox/launch.sh --agent claude --resume"* ]]
}

@test "each agent's settings are passed on by name, as set, set-but-empty, or not set" {
    local id host defines skills settings n want
    while IFS=$'\t' read -r id host defines skills settings; do
        : > "$FAKE_SBX_DIR/calls"
        # The first setting set, the second set but empty, the rest not set.
        want="" n=0
        for v in $settings; do
            n=$((n + 1))
            case $n in
                1) eval "$v=x1"; want="$want $v=x1" ;;
                2) eval "$v="; want="$want $v=" ;;
                *) unset "$v"; want="$want $v-" ;;
            esac
        done
        run agent-sandbox --agent "$id"
        for v in $settings; do unset "$v"; done
        # The wrapper's own SBX_SECRETS (opencode only) and HOST_DIR come after the user's settings.
        [[ "$(calls_matching '^exec ' | sed 's/ HOST_DIR=.*$//; s/ SBX_SECRETS=[^ ]*$//')" == *"setup.sh --agent $id$want"$'\n'* ]]
    done < <(agent_rows)
}

@test "setup gets the project's path on the host, symlinks resolved, and the key follows it" {
    ln -s "$project" "$BATS_TEST_TMPDIR/link"
    cd "$BATS_TEST_TMPDIR/link"
    run agent-sandbox --agent claude
    [ "$status" -eq 0 ]
    [[ "$(calls_matching '^exec .*setup\.sh --agent claude AGENT')" == *" HOST_DIR=$(cd "$project" && pwd -P)" ]]
    [[ "$(calls_matching '^create ')" == *"claude-$key-"* ]]
}

@test "history saved under a symlinked path's key moves to the resolved path's key, once" {
    local link="$BATS_TEST_TMPDIR/link" old
    ln -s "$project" "$link"
    old="$XDG_DATA_HOME/agent-sandbox/history/claude/$(_agent_sandbox_project_key "$link")"
    mkdir -p "$old/projects" "$store/projects"
    echo old > "$old/projects/a.jsonl"
    echo kept > "$old/projects/b.jsonl"
    echo new > "$store/projects/b.jsonl"
    cd "$link"
    run agent-sandbox --agent claude
    [ "$status" -eq 0 ]
    [ "$(cat "$store/projects/a.jsonl")" = old ]
    [ "$(cat "$store/projects/b.jsonl")" = new ]
    [ -e "$old/.merged" ]
    # Merged once: a file added under the old key later isn't copied.
    echo later > "$old/projects/c.jsonl"
    run agent-sandbox --agent claude
    [ ! -e "$store/projects/c.jsonl" ]
}

@test "history under a symlinked path's key is moved whole when the resolved key has none" {
    local link="$BATS_TEST_TMPDIR/link" old
    ln -s "$project" "$link"
    old="$XDG_DATA_HOME/agent-sandbox/history/opencode/$(_agent_sandbox_project_key "$link")"
    mkdir -p "$old"
    echo s > "$old/ses_1.json"
    cd "$link"
    run agent-sandbox --agent claude
    [ "$(cat "$XDG_DATA_HOME/agent-sandbox/history/opencode/$key/ses_1.json")" = s ]
    [ ! -e "$old" ]
}

@test "doesn't start an agent in a sandbox whose setup failed" {
    local id rest
    touch "$FAKE_SBX_DIR/setup-fails"
    while IFS=$'\t' read -r id rest; do
        run agent-sandbox --agent "$id"
        [ "$status" -ne 0 ]
        [[ "$output" == *"[X] Setting up $id-$key-"*"failed, so $id wasn't started"* ]]
        [ -z "$(calls_matching 'launch\.sh')" ]
    done < <(agent_rows)
}

@test "doesn't start Claude if the setup files can't be copied in" {
    PATH="$BATS_TEST_TMPDIR/bin:$PATH"
    mkdir -p "$BATS_TEST_TMPDIR/bin"
    printf '#!/bin/sh\n[ "$1" = cp ] && exit 1\nexec "%s" "$@"\n' "$REPO_ROOT/tests/fake-sbx/sbx" > "$BATS_TEST_TMPDIR/bin/sbx"
    chmod +x "$BATS_TEST_TMPDIR/bin/sbx"
    run claude
    [[ "$output" == *"[X] Couldn't copy setup files and history into claude-$key-"*"so claude wasn't started"* ]]
    [ -z "$(calls_matching 'setup\.sh --agent claude AGENT')" ]
    [ -z "$(calls_matching 'launch\.sh')" ]
}

@test "copy rows get the host skills store copied in; kit rows don't" {
    local id host defines skills rest box
    mkdir -p "$FAKE_SBX_DIR/skills-store/land" "$FAKE_SBX_DIR/skills-store/tdd"
    echo hi > "$FAKE_SBX_DIR/skills-store/land/SKILL.md"
    while IFS=$'\t' read -r id host defines skills rest; do
        : > "$FAKE_SBX_DIR/calls"
        run agent-sandbox --agent "$id"
        [ "$status" -eq 0 ]
        box=$(calls_matching '^create ' | cut -d' ' -f4)
        if [ "$skills" = copy ]; then
            [ -n "$(calls_matching "^cp $FAKE_SBX_DIR/skills-store $box:/tmp/agent-sandbox/skills\$")" ]
            # Before setup, which puts them in the agent's own skills folder.
            [ "$(sbx_calls | grep -n 'skills-store' | cut -d: -f1)" -lt "$(sbx_calls | grep -n "setup.sh --agent $id" | head -1 | cut -d: -f1)" ]
        else
            [ -z "$(calls_matching '^cp .*skills')" ]
        fi
    done < <(agent_rows)
}

@test "copy rows with no skills installed start without a copy" {
    local id host defines skills rest
    while IFS=$'\t' read -r id host defines skills rest; do
        [ "$skills" = copy ] || continue
        : > "$FAKE_SBX_DIR/calls"
        run agent-sandbox --agent "$id"
        [ "$status" -eq 0 ]
        [ -n "$(calls_matching '^skills ls')" ]
        [ -z "$(calls_matching '^cp .*/tmp/agent-sandbox/skills')" ]
        [ -n "$(calls_matching 'launch\.sh')" ]
    done < <(agent_rows)
}

@test "a copy row whose skills can't be copied in isn't started" {
    local id host defines skills rest
    mkdir -p "$FAKE_SBX_DIR/skills-store/land"
    touch "$FAKE_SBX_DIR/skills-cp-fails"
    while IFS=$'\t' read -r id host defines skills rest; do
        [ "$skills" = copy ] || continue
        : > "$FAKE_SBX_DIR/calls"
        run agent-sandbox --agent "$id"
        [ "$status" -ne 0 ]
        [[ "$output" == *"[X] Couldn't copy the host's skills into $id-$key-"*"so $id wasn't started"* ]]
        [ -z "$(calls_matching "setup\.sh --agent $id( [A-Z]|\$)")" ]   # no prepare
        [ -z "$(calls_matching 'launch\.sh')" ]
    done < <(agent_rows)
    # sbx skills ls failing counts the same.
    rm "$FAKE_SBX_DIR/skills-cp-fails"
    touch "$FAKE_SBX_DIR/skills-ls-fails"
    run agent-sandbox --agent kiro
    [ "$status" -ne 0 ]
    [[ "$output" == *"[X] Couldn't copy the host's skills into kiro-$key-"* ]]
    [ -z "$(calls_matching 'launch\.sh')" ]
}

@test "earlier sessions are mounted read-only unless turned off" {
    mkdir -p "$HOME/.claude/projects"
    run claude
    [[ "$(calls_matching '^create ')" == *":/agent-sandbox-history:ro "*":/claude-history-host:ro" ]]
    : > "$FAKE_SBX_DIR/calls"
    AGENT_SANDBOX_SHARE_HISTORY=0 run claude
    [[ "$(calls_matching '^create ')" != *"history:ro"* ]]
}

@test "sizes each sandbox at 4 CPUs and 4g unless told otherwise" {
    unset AGENT_SANDBOX_CPUS AGENT_SANDBOX_MEMORY
    getconf() { echo 16; }
    run claude
    [ "$status" -eq 0 ]
    [[ "$(calls_matching '^create ')" == "create --no-input --cpus 4 --memory 4g --name claude-$key-"* ]]
    : > "$FAKE_SBX_DIR/calls"
    AGENT_SANDBOX_CPUS=6 AGENT_SANDBOX_MEMORY=6144m run claude
    [[ "$(calls_matching '^create ')" == "create --no-input --cpus 6 --memory 6144m --name "* ]]
}

@test "never asks for more CPUs than the host has" {
    getconf() { echo 2; }
    AGENT_SANDBOX_CPUS=4 run claude
    [[ "$(calls_matching '^create ')" == "create --no-input --cpus 2 --name "* ]]
}

@test "a bad or unset size leaves it to sbx; a bad one says so" {
    AGENT_SANDBOX_CPUS=lots AGENT_SANDBOX_MEMORY=4GB run claude
    [ "$status" -eq 0 ]
    [[ "$output" == *"[!] AGENT_SANDBOX_CPUS=lots isn't a whole number"* ]]
    [[ "$output" == *"[!] AGENT_SANDBOX_MEMORY=4GB isn't a size"* ]]
    [[ "$(calls_matching '^create ')" == "create --no-input --name "* ]]
}

@test "creates the history folder before mounting it, so sbx has nothing to ask" {
    rm -rf "$XDG_DATA_HOME/agent-sandbox"
    run claude
    [ "$status" -eq 0 ]
    [ -d "$XDG_DATA_HOME/agent-sandbox/history" ]
    [ "$(calls_matching '^create ' | wc -l)" -eq 1 ]
    [[ "$output" != *"Couldn't mount earlier sessions"* ]]
}

@test "starts without the mounts if sbx rejects them" {
    touch "$FAKE_SBX_DIR/create-fails-with-mounts"
    run claude
    [ "$status" -eq 0 ]
    [[ "$output" == *"Couldn't mount earlier sessions, starting without them"* ]]
    # Both lines carry the tag with the wrapper's commit.
    [[ "$output" == *"[!] These mounts need sbx 0.51.0 or newer"* ]]
    [ "$(calls_matching '^create ' | wc -l)" -eq 2 ]
    [ -n "$(calls_matching 'launch\.sh --agent claude$')" ]
}

@test "stops at once with a plain message when the folder can't be a workspace" {
    touch "$FAKE_SBX_DIR/workspace-sensitive"
    run claude
    [ "$status" -ne 0 ]
    [[ "$output" == *"[X] "*"can't be a sandbox workspace"* ]]
    [[ "$output" != *"Couldn't mount earlier sessions"* ]]
    [[ "$output" != *"sbx version"* ]]
    [ "$(calls_matching '^create ' | wc -l)" -eq 1 ]
    [ -z "$(calls_matching '^exec ')" ]
}

@test "stops at once and says how to sign in when the Docker sign-in has expired" {
    touch "$FAKE_SBX_DIR/signed-out"
    run claude
    [ "$status" -ne 0 ]
    [[ "$output" == *"[X] "*"sbx logout"*"sbx login"* ]]
    [[ "$output" != *"Couldn't mount earlier sessions"* ]]
    [[ "$output" != *"sbx version"* ]]
    [ "$(calls_matching '^create ' | wc -l)" -eq 1 ]
    [ -z "$(calls_matching '^log(in|out)')" ]
    [ -z "$(calls_matching '^exec ')" ]
}

@test "keeps each agent's sandbox, stopped, when its history can't be saved" {
    local id rest name
    touch "$FAKE_SBX_DIR/save-fails"
    while IFS=$'\t' read -r id rest; do
        run agent-sandbox --agent "$id"
        [[ "$output" == *"[!] Couldn't save history from $id-$key-"*", so the sandbox was kept"* ]]
        name=$(ls "$FAKE_SBX_DIR/sandboxes" | grep "^$id-")
        [ "$(cat "$FAKE_SBX_DIR/sandboxes/$name/status")" = stopped ]
        [ -z "$(calls_matching "^rm --force $name")" ]
    done < <(agent_rows)
}

@test "keeps the sandbox when its history can't be copied out" {
    PATH="$BATS_TEST_TMPDIR/bin:$PATH"
    mkdir -p "$BATS_TEST_TMPDIR/bin"
    printf '#!/bin/sh\ncase "$1 $2" in "cp "*:/tmp/agent-sandbox/out) exit 1 ;; esac\nexec "%s" "$@"\n' "$REPO_ROOT/tests/fake-sbx/sbx" > "$BATS_TEST_TMPDIR/bin/sbx"
    chmod +x "$BATS_TEST_TMPDIR/bin/sbx"
    run claude
    [[ "$output" == *"so the sandbox was kept"* ]]
    name=$(ls "$FAKE_SBX_DIR/sandboxes")
    [ "$(cat "$FAKE_SBX_DIR/sandboxes/$name/status")" = stopped ]
}

@test "a leftover sandbox goes to the longest id its name starts with" {
    # A test-only row, docker, ahead of docker-agent: no real id starts another one yet.
    eval "_real$(declare -f _agent_sandbox_agent)"
    _agent_sandbox_agent_ids() { printf '%s' "claude docker docker-agent"; }
    _agent_sandbox_agent() { if [ "$1" = docker ]; then printf '%s\t%s\t%s\t%s' docker yes kit ""; else _real_agent_sandbox_agent "$@"; fi; }
    make_sandbox "docker-agent-$key-old1" stopped
    mkdir -p "$FAKE_SBX_DIR/save"; echo saved > "$FAKE_SBX_DIR/save/from-old1"
    run claude
    [ -n "$(calls_matching "^exec docker-agent-$key-old1 bash /tmp/agent-sandbox/setup.sh --agent docker-agent --save\$")" ]
    [ "$(cat "$XDG_DATA_HOME/agent-sandbox/history/docker-agent/$key/from-old1")" = saved ]
    [ ! -e "$XDG_DATA_HOME/agent-sandbox/history/docker" ]
}

@test "cleans up each agent's leftover sandbox from an earlier window before starting" {
    local id rest
    while IFS=$'\t' read -r id rest; do
        make_sandbox "$id-$key-old1" stopped
        mkdir -p "$FAKE_SBX_DIR/save"; echo "$id" > "$FAKE_SBX_DIR/save/from-old1"
        run claude
        [[ "$output" == *"Cleaning up leftover sandbox $id-$key-old1"* ]]
        [ -n "$(calls_matching "^exec $id-$key-old1 bash /tmp/agent-sandbox/setup.sh --agent $id --save\$")" ]
        [ "$(cat "$XDG_DATA_HOME/agent-sandbox/history/$id/$key/from-old1")" = "$id" ]
        [ ! -d "$FAKE_SBX_DIR/sandboxes/$id-$key-old1" ]
    done < <(agent_rows)
}

@test "removes a template build's prep sandbox left by a build that died, and not one a build is using" {
    local tdir="$XDG_DATA_HOME/agent-sandbox/templates"
    mkdir -p "$tdir"
    make_sandbox agent-sandbox-template-opencode stopped
    make_sandbox agent-sandbox-template-codex running
    touch -t 202001010000 "$tdir/codex.lock"
    make_sandbox agent-sandbox-template-claude running
    : > "$tdir/claude.lock"
    run claude
    [[ "$(launch_log)" == *"Removing leftover template build sandbox agent-sandbox-template-opencode"* ]]
    [ ! -d "$FAKE_SBX_DIR/sandboxes/agent-sandbox-template-opencode" ]
    [ ! -d "$FAKE_SBX_DIR/sandboxes/agent-sandbox-template-codex" ]
    [ -d "$FAKE_SBX_DIR/sandboxes/agent-sandbox-template-claude" ]
}

@test "records each agent's start, for the image prune" {
    local id rest
    while IFS=$'\t' read -r id rest; do
        run agent-sandbox --agent "$id"
        [ "$status" -eq 0 ]
        [ -f "$XDG_DATA_HOME/agent-sandbox/started/$id" ]
    done < <(agent_rows)
}

@test "AGENT_SANDBOX_NO_SANDBOX runs the host claude" {
    host_claude
    AGENT_SANDBOX_NO_SANDBOX=1 run claude -p hi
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

@test "claude-local fails when there's no host claude, and installs nothing" {
    # Only what the wrapper needs, so a real claude on this machine isn't found.
    mkdir -p "$BATS_TEST_TMPDIR/nobin"
    local tool code=0
    for tool in dirname cksum sed date git; do
        ln -s "$(command -v "$tool")" "$BATS_TEST_TMPDIR/nobin/$tool"
    done
    PATH="$BATS_TEST_TMPDIR/nobin" claude-local -p hi 2> "$BATS_TEST_TMPDIR/err" || code=$?
    [ "$code" -eq 127 ]
    [ "$(cat "$BATS_TEST_TMPDIR/err")" = "[X] claude isn't installed on this machine: no claude on your PATH. To run it in a sandbox instead: claude" ]
    [ -z "$(sbx_calls)" ]
}

@test "says which commit of the wrapper is running" {
    run claude
    [[ "$(launch_log)" == *"agent-sandbox ($(git -C "$REPO_ROOT" rev-parse --short HEAD)): --agent claude"*"[*] Starting claude-$key-"* ]]
}

@test "removes unused images only after its own sandbox exists, so its image is kept" {
    run claude
    [ "$status" -eq 0 ]
    order=$(sbx_calls | grep -nE '^(create|df) ' | cut -d: -f2 | cut -d' ' -f1 | tr '\n' ' ')
    [ "$order" = "create df " ]
}

@test "OpenCode's setup gets the host's sbx secrets: the global ones and this sandbox's, OAuth ones marked" {
    cat > "$FAKE_SBX_DIR/secrets" <<'TXT'
(global)                                service   github      (stored)
claude-other-c0a307ea-fry4              service   groq        (stored)
(global)                                service   anthropic   (oauth configured)
{sandbox}                               service   mistral     (stored)
(global)                                service   openai      (oauth configured)
TXT
    run agent-sandbox --agent opencode
    [ "$status" -eq 0 ]
    [[ "$(calls_matching '^exec .*setup\.sh --agent opencode AGENT' | sed 's/ HOST_DIR=.*$//')" == *" SBX_SECRETS=github,anthropic:oauth,mistral,openai:oauth" ]]
    # Only OpenCode uses them.
    : > "$FAKE_SBX_DIR/calls"
    run agent-sandbox --agent claude
    [ -z "$(calls_matching 'SBX_SECRETS')" ]
}

@test "OpenCode's setup gets an empty SBX_SECRETS with no secrets, and none when sbx can't list them" {
    run agent-sandbox --agent opencode
    [[ "$(calls_matching '^exec .*setup\.sh --agent opencode AGENT' | sed 's/ HOST_DIR=.*$//')" == *" SBX_SECRETS=" ]]
    : > "$FAKE_SBX_DIR/calls"
    touch "$FAKE_SBX_DIR/secret-ls-fails"
    run agent-sandbox --agent opencode
    [ "$status" -eq 0 ]
    [ -z "$(calls_matching 'SBX_SECRETS')" ]
}

# --- Claude subscription in OpenCode --------------------------------------------------------

# A Claude login file whose access token expires at $2 (ms), with access token $1, and its
# refresh token at $3 if given.
login_file() {
    printf '{"claudeAiOauth":{"accessToken":"%s","refreshToken":"r","expiresAt":%s%s}}\n' "$1" "$2" "${3:+,\"refreshTokenExpiresAt\":$3}"
}
token_in() { sed -n 's/.*"accessToken":"\([^"]*\)".*/\1/p' "$1"; }

@test "OpenCode on the Claude subscription: the saved login and claude go in, and close keeps them outside the history store" {
    export AGENT_SANDBOX_OPENCODE_CLAUDE_SUBSCRIPTION=1
    local sub="$XDG_DATA_HOME/agent-sandbox/claude-subscription" box ostore="$XDG_DATA_HOME/agent-sandbox/history/opencode/$key"
    mkdir -p "$sub" "$HOME/.claude"
    echo old-claude > "$sub/claude"
    login_file saved 100 > "$sub/.credentials.json"
    login_file host-login 999 > "$HOME/.claude/.credentials.json"
    mkdir -p "$FAKE_SBX_DIR/save-subscription"
    login_file refreshed 200 > "$FAKE_SBX_DIR/save-subscription/.credentials.json"
    echo new-claude > "$FAKE_SBX_DIR/save-subscription/claude"
    run agent-sandbox --agent opencode
    [ "$status" -eq 0 ]
    box=$(calls_matching '^create ' | cut -d' ' -f4)
    [ -n "$(calls_matching "^cp $sub $box:/tmp/agent-sandbox/claude-subscription\$")" ]
    # The host's own login never goes in.
    [ -z "$(calls_matching '\.claude/\.credentials\.json|\.claude ')" ]
    [ -n "$(calls_matching "^cp $box:/tmp/agent-sandbox/claude-subscription-out ")" ]
    [ "$(token_in "$sub/.credentials.json")" = refreshed ]
    [ "$(cat "$sub/claude")" = new-claude ]
    [ -z "$(find "$ostore" -name '.credentials.json' -o -name claude)" ]
    [ "$(token_in "$HOME/.claude/.credentials.json")" = host-login ]
}

@test "Claude subscription: the newest saved login wins" {
    export AGENT_SANDBOX_OPENCODE_CLAUDE_SUBSCRIPTION=1
    local sub="$XDG_DATA_HOME/agent-sandbox/claude-subscription"
    mkdir -p "$sub" "$FAKE_SBX_DIR/save-subscription"
    # Another window saved a newer login meanwhile.
    login_file newer 300 > "$sub/.credentials.json"
    login_file older 200 > "$FAKE_SBX_DIR/save-subscription/.credentials.json"
    run agent-sandbox --agent opencode
    [ "$(token_in "$sub/.credentials.json")" = newer ]
    # With nothing saved yet, the sandbox's login is kept.
    rm "$sub/.credentials.json"
    run agent-sandbox --agent opencode
    [ "$(token_in "$sub/.credentials.json")" = older ]
}

@test "Claude subscription: newest is judged by the access token's expiry, which a refresh moves forward" {
    export AGENT_SANDBOX_OPENCODE_CLAUDE_SUBSCRIPTION=1
    local sub="$XDG_DATA_HOME/agent-sandbox/claude-subscription"
    mkdir -p "$sub" "$FAKE_SBX_DIR/save-subscription"
    # As a real refresh left it (docs/sbx-cli.md): expiresAt later, refreshTokenExpiresAt a second
    # earlier. The kept file's refresh token was rotated away, so the sandbox's login must win.
    login_file kept 500 900 > "$sub/.credentials.json"
    login_file sandbox 600 899 > "$FAKE_SBX_DIR/save-subscription/.credentials.json"
    run agent-sandbox --agent opencode
    [ "$(token_in "$sub/.credentials.json")" = sandbox ]
    # A kept login whose access token expires later stays.
    login_file kept 700 100 > "$sub/.credentials.json"
    run agent-sandbox --agent opencode
    [ "$(token_in "$sub/.credentials.json")" = kept ]
}

@test "Claude subscription: a sandbox not logged in gets one warning with the login command for that sandbox, and OpenCode starts" {
    export AGENT_SANDBOX_OPENCODE_CLAUDE_SUBSCRIPTION=1
    echo claude-login-needed > "$FAKE_SBX_DIR/prepare-says"
    run agent-sandbox --agent opencode
    [ "$status" -eq 0 ]
    box=$(calls_matching '^create ' | cut -d' ' -f4)
    [ "$(grep -c 'claude auth login' <<<"$output")" -eq 1 ]
    [[ "$output" == *"[!] "*"opencode-claude-login"*"sbx exec -it $box claude auth login"* ]]
    [[ "$output" != *"claude-login-needed"* ]]
    [ -n "$(calls_matching 'launch\.sh --agent opencode')" ]
}

@test "opencode-claude-login is there only when the Claude subscription is on" {
    ! declare -F opencode-claude-login
    AGENT_SANDBOX_OPENCODE_CLAUDE_SUBSCRIPTION=1
    source "$REPO_ROOT/agent-sandbox.sh"
    declare -F opencode-claude-login
    AGENT_SANDBOX_OPENCODE_CLAUDE_SUBSCRIPTION=0
    source "$REPO_ROOT/agent-sandbox.sh"
    ! declare -F opencode-claude-login
}

@test "opencode-claude-login logs in to the running OpenCode sandbox" {
    export AGENT_SANDBOX_OPENCODE_CLAUDE_SUBSCRIPTION=1
    source "$REPO_ROOT/agent-sandbox.sh"
    # None running: a stopped one, and other agents' sandboxes, don't count.
    make_sandbox opencode-old-00000000-aaaa stopped
    make_sandbox "claude-$key-bbbb" running
    run opencode-claude-login
    [ "$status" -eq 1 ]
    [[ "$output" == "[X] No OpenCode session is running. Start opencode "*"new terminal"* ]]
    [ -z "$(calls_matching '^exec ')" ]
    # The only one, whatever its folder.
    make_sandbox opencode-other-11111111-cccc running
    run opencode-claude-login
    [ "$status" -eq 0 ]
    [ "$(calls_matching '^exec ')" = "exec -it opencode-other-11111111-cccc claude auth login" ]
    # Of several, this folder's.
    : > "$FAKE_SBX_DIR/calls"
    make_sandbox "opencode-$key-dddd" running
    run opencode-claude-login
    [ "$status" -eq 0 ]
    [ "$(calls_matching '^exec ')" = "exec -it opencode-$key-dddd claude auth login" ]
    if command -v zsh >/dev/null; then
        : > "$FAKE_SBX_DIR/calls"
        run zsh -fc 'source "$1"; opencode-claude-login' zsh "$REPO_ROOT/agent-sandbox.sh"
        [ "$status" -eq 0 ]
        [ "$(calls_matching '^exec ')" = "exec -it opencode-$key-dddd claude auth login" ]
    fi
}

@test "opencode-claude-login lists the sandboxes when it can't pick one, and takes a name" {
    export AGENT_SANDBOX_OPENCODE_CLAUDE_SUBSCRIPTION=1
    source "$REPO_ROOT/agent-sandbox.sh"
    make_sandbox "opencode-$key-aaaa" running
    make_sandbox "opencode-$key-bbbb" running
    run opencode-claude-login
    [ "$status" -eq 1 ]
    [[ "$output" == *"[X] Several OpenCode sessions"*"opencode-$key-aaaa"*"opencode-$key-bbbb"* ]]
    run opencode-claude-login nope
    [ "$status" -eq 1 ]
    [[ "$output" == *"[X] nope isn't a running OpenCode sandbox"*"opencode-$key-aaaa"* ]]
    run opencode-claude-login --help
    [ "$status" -eq 2 ]
    [ -z "$(calls_matching '^exec ')" ]
    run opencode-claude-login "opencode-$key-bbbb"
    [ "$status" -eq 0 ]
    [ "$(calls_matching '^exec ')" = "exec -it opencode-$key-bbbb claude auth login" ]
}

@test "opencode-claude-login fails when the login or sbx ls does" {
    export AGENT_SANDBOX_OPENCODE_CLAUDE_SUBSCRIPTION=1
    source "$REPO_ROOT/agent-sandbox.sh"
    make_sandbox "opencode-$key-aaaa" running
    touch "$FAKE_SBX_DIR/claude-login-fails"
    run opencode-claude-login
    [ "$status" -eq 1 ]
    [[ "$output" == *"[X] The Claude login in opencode-$key-aaaa didn't finish"*"again"* ]]
    touch "$FAKE_SBX_DIR/ls-fails"
    run opencode-claude-login
    [ "$status" -eq 1 ]
    [[ "$output" == *"[X] Couldn't list the sandboxes"* ]]
}

@test "Claude subscription off: nothing of it is copied in or out" {
    mkdir -p "$XDG_DATA_HOME/agent-sandbox/claude-subscription"
    echo c > "$XDG_DATA_HOME/agent-sandbox/claude-subscription/claude"
    run agent-sandbox --agent opencode
    [ "$status" -eq 0 ]
    [ -z "$(calls_matching 'claude-subscription')" ]
}

@test "a symlinked path with no history store yet starts in zsh too" {
    local zsh_bin
    zsh_bin=$(command -v zsh) || skip "zsh isn't installed"
    ln -s "$project" "$BATS_TEST_TMPDIR/link"
    rm -rf "$XDG_DATA_HOME/agent-sandbox"
    run "$zsh_bin" -fc 'source "$1"; cd "$2" && _agent_sandbox_merge_moved_history "$(_agent_sandbox_project_key "$PWD")" "$(_agent_sandbox_project_key "$(pwd -P)")"' \
        zsh "$BATS_TEST_DIRNAME/../agent-sandbox.sh" "$BATS_TEST_TMPDIR/link"
    [ "$status" -eq 0 ]
    [ -z "$output" ]
}
