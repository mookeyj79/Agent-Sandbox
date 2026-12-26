#!/usr/bin/env bats
# opencode-remote-control against the fake sbx. tests/remote-control.Tests.ps1 checks the PowerShell
# wrapper the same way; sandbox/share.sh has its own tests (share.bats).

load helpers

setup() {
    setup_fake_sbx
    export AGENT_SANDBOX_AGENTS=opencode
    source "$REPO_ROOT/agent-sandbox.sh"
    project="$BATS_TEST_TMPDIR/proj"
    mkdir -p "$project"
    cd "$project"
    key=$(_agent_sandbox_project_key "$(pwd -P)")
    box="opencode-$key-aaaa"
    # This machine: its addresses, a terminal, and what answers on a port (what sbx published, or a
    # program named in $FAKE_SBX_DIR/busy).
    _agent_sandbox_addresses() { printf '%s\n' "192.168.1.5 eth0 (default)" "100.64.0.9 tailscale0"; }
    _agent_sandbox_can_ask() { [ ! -e "$FAKE_SBX_DIR/no-terminal" ]; }
    _agent_sandbox_http_status() {
        if grep -qsx "$1 $2" "$FAKE_SBX_DIR/busy"; then echo 200
        elif cat "$FAKE_SBX_DIR"/sandboxes/*/ports 2>/dev/null | grep -q "^$1 $2 "; then cat "$FAKE_SBX_DIR/answers" 2>/dev/null || echo 401
        else echo free; fi
    }
    sleep() { :; }
}

calls_matching() { sbx_calls | grep -E "$1" || true; }
ports() { cat "$FAKE_SBX_DIR/sandboxes/$1/ports"; }

@test "opencode-remote-control is there only when opencode is chosen" {
    declare -F opencode-remote-control
    AGENT_SANDBOX_AGENTS=claude
    source "$REPO_ROOT/agent-sandbox.sh"
    ! declare -F opencode-remote-control
}

@test "shares the only session on the address picked, and prints a link that isn't logged" {
    make_sandbox "$box" running
    run opencode-remote-control <<< ""   # Enter: the default address
    [ "$status" -eq 0 ]
    [[ "$output" == *"[?] Which of this machine's addresses"*"1) 192.168.1.5 eth0 (default)"*"2) 100.64.0.9 tailscale0"* ]]
    [[ "$output" == *"[*] Sharing $box at http://192.168.1.5:4096."*"plain HTTP"*"QR code is for the OpenCode app"*"http://192.168.1.5:4096/auth/connect/SECRET"* ]]
    [[ "$output" == *"allow TCP port 4096"*"OPENCODE_PASSWORD=<password> opencode --server http://192.168.1.5:4096"*"opencode-remote-control $box --stop"* ]]
    [ "$(ports "$box")" = "192.168.1.5 4096 49380 tcp4" ]
    [ "$(calls_matching '^exec ')" = "exec $box bash /tmp/agent-sandbox/share.sh start
exec -it $box opencode pair --url http://192.168.1.5:4096" ]
    [[ "$(launch_log)" == *"opencode-remote-control"* && "$(launch_log)" != *SECRET* ]]
}

@test "takes a listed address by number, another one typed in, or --address" {
    make_sandbox "$box" running
    run opencode-remote-control <<< $'7\n2'   # 7 isn't there: asked again
    [ "$(ports "$box")" = "100.64.0.9 4096 49380 tcp4" ]
    opencode-remote-control --stop
    run opencode-remote-control <<< $'10.0.0.300\n10.0.0.7'
    [[ "$output" == *"[!] 10.0.0.300 isn't an IPv4 address"* ]]
    [ "$(ports "$box")" = "10.0.0.7 4096 49380 tcp4" ]
    opencode-remote-control --stop
    run opencode-remote-control --address 10.0.0.8 < /dev/null
    [ "$status" -eq 0 ]
    [[ "$output" != *"[?]"* ]]
    [ "$(ports "$box")" = "10.0.0.8 4096 49380 tcp4" ]
}

@test "with several sessions, asks which, this folder's first" {
    make_sandbox opencode-a-other-11111111-cccc running
    make_sandbox "$box" running
    make_sandbox "claude-$key-bbbb" running
    make_sandbox opencode-old-22222222-dddd stopped
    run opencode-remote-control --address 10.0.0.8 <<< ""
    [ "$status" -eq 0 ]
    [[ "$output" == *"[?] Which OpenCode session?"*"1) $box (this folder)"*"2) opencode-a-other-11111111-cccc"* ]]
    [[ "$output" != *"claude-$key"* && "$output" != *opencode-old* ]]
    [ "$(ports "$box")" = "10.0.0.8 4096 49380 tcp4" ]
    run opencode-remote-control --address 10.0.0.8 <<< 2
    [ "$(ports opencode-a-other-11111111-cccc)" = "10.0.0.8 4097 49380 tcp4" ]   # 4096 is taken
}

@test "without a terminal it lists the choices and fails" {
    touch "$FAKE_SBX_DIR/no-terminal"
    make_sandbox "$box" running
    run opencode-remote-control
    [ "$status" -eq 1 ]
    [[ "$output" == *"[X] "*"--address"*"192.168.1.5 eth0"* ]]
    make_sandbox opencode-other-11111111-cccc running
    run opencode-remote-control --address 10.0.0.8
    [ "$status" -eq 1 ]
    [[ "$output" == *"[X] Several OpenCode sessions"*"$box"* ]]
    [ -z "$(calls_matching '^(exec|port publish) ')" ]
    run opencode-remote-control "$box" --address 10.0.0.8
    [ "$status" -eq 0 ]
    [ -n "$(calls_matching "^exec $box opencode pair")" ]   # no -it
}

@test "skips a port another program has, though sbx would say Published" {
    make_sandbox "$box" running
    echo "10.0.0.8 4096" > "$FAKE_SBX_DIR/busy"
    run opencode-remote-control --address 10.0.0.8
    [ "$(ports "$box")" = "10.0.0.8 4097 49380 tcp4" ]
    opencode-remote-control --stop
    local n
    for n in 4096 4097 4098 4099 4100 4101 4102 4103 4104 4105; do echo "10.0.0.8 $n"; done > "$FAKE_SBX_DIR/busy"
    run opencode-remote-control --address 10.0.0.8
    [ "$status" -eq 1 ]
    [[ "$output" == *"[X] Ports 4096 to 4105 are all in use on 10.0.0.8"* ]]
}

@test "shared already: the same port and a new link; another address replaces it" {
    make_sandbox "$box" running
    opencode-remote-control --address 10.0.0.8
    run opencode-remote-control < /dev/null
    [ "$status" -eq 0 ]
    [[ "$output" == *"http://10.0.0.8:4096/auth/connect/"* ]]
    [ "$(calls_matching '^port publish ' | wc -l)" -eq 1 ]
    run opencode-remote-control --address 10.0.0.9
    [ "$status" -eq 0 ]
    [ "$(ports "$box")" = "10.0.0.9 4096 49380 tcp4" ]
}

@test "--stop unpublishes and ends the relay, and says so when nothing is shared" {
    make_sandbox "$box" running
    run opencode-remote-control --stop
    [ "$status" -eq 0 ]
    [[ "$output" == *"[*] $box isn't shared"* ]]
    opencode-remote-control --address 10.0.0.8
    run opencode-remote-control "$box" --stop
    [ "$status" -eq 0 ]
    [[ "$output" == *"[*] Stopped sharing $box; OpenCode keeps running"* ]]
    [ -z "$(ports "$box")" ]
    [ -n "$(calls_matching "^exec $box bash /tmp/agent-sandbox/share.sh stop")" ]
}

@test "a share that can't start says why, and publishes nothing" {
    make_sandbox "$box" running
    local case
    for case in "3:still starting" "127:older Agent-Sandbox" "1:Couldn't make OpenCode's server"; do
        echo "${case%%:*}" > "$FAKE_SBX_DIR/share-exit"
        run opencode-remote-control --address 10.0.0.8
        [ "$status" -eq 1 ]
        [[ "$output" == *"[X] "*"${case#*:}"* ]]
    done
    rm "$FAKE_SBX_DIR/share-exit"
    touch "$FAKE_SBX_DIR/port-publish-fails"
    run opencode-remote-control --address 203.0.113.1
    [ "$status" -eq 1 ]
    [[ "$output" == *"[X] Couldn't share $box at 203.0.113.1:4096"*"no local network interface owns host IP"* ]]
    [ ! -e "$FAKE_SBX_DIR/sandboxes/$box/ports" ]
}

@test "a share OpenCode doesn't answer on, or can't pair, is taken back" {
    make_sandbox "$box" running
    echo 404 > "$FAKE_SBX_DIR/answers"
    run opencode-remote-control --address 10.0.0.8
    [ "$status" -eq 1 ]
    [[ "$output" == *"[X] OpenCode doesn't answer at http://10.0.0.8:4096 (got: 404)"* ]]
    [ -z "$(ports "$box")" ]
    rm "$FAKE_SBX_DIR/answers"
    touch "$FAKE_SBX_DIR/pair-fails"
    run opencode-remote-control --address 10.0.0.8
    [ "$status" -eq 1 ]
    [[ "$output" == *"[X] OpenCode couldn't make a link"* ]]
    [ -z "$(ports "$box")" ]
}

@test "usage errors exit 2, and no session or an unknown one exits 1" {
    local call
    for call in "--help" "a b" "--address" "--address 1.2.3" "--stop --address 10.0.0.8"; do
        # shellcheck disable=SC2086  # split on purpose
        run opencode-remote-control $call
        [ "$status" -eq 2 ]
    done
    run opencode-remote-control
    [ "$status" -eq 1 ]
    [[ "$output" == "[X] No OpenCode session is running."*"opencode-remote-control in a new terminal"* ]]
    make_sandbox "$box" running
    run opencode-remote-control nope
    [ "$status" -eq 1 ]
    [[ "$output" == *"[X] nope isn't a running OpenCode sandbox"*"$box"* ]]
}

@test "works in zsh" {
    command -v zsh >/dev/null || skip "no zsh"
    make_sandbox "$box" running
    # shellcheck disable=SC2016  # zsh's variables
    run zsh -fc 'source "$1"
        _agent_sandbox_can_ask() { true; }
        _agent_sandbox_addresses() { printf "%s\n" "192.168.1.5 eth0 (default)" "100.64.0.9 tailscale0"; }
        _agent_sandbox_http_status() { if grep -qs "^$1 $2 " "$FAKE_SBX_DIR"/sandboxes/*/ports; then echo 401; else echo free; fi; }
        opencode-remote-control <<< 2 && opencode-remote-control --stop' zsh "$REPO_ROOT/agent-sandbox.sh"
    [ "$status" -eq 0 ]
    [[ "$output" == *"Sharing $box at http://100.64.0.9:4096"*"Stopped sharing $box"* ]]
}

@test "the real address list starts with a private default, and the real port check tells free from in use" {
    source "$REPO_ROOT/agent-sandbox.sh"
    unset -f sleep
    _agent_sandbox_is_windows() { false; }
    ip() {
        case "$*" in
            *addr*) printf '%s\n' '2: eth0    inet 172.17.0.1/16 brd x scope global eth0' '3: wlan0    inet 192.168.1.5/24 scope global wlan0' ;;
            *) echo "1.1.1.1 via 192.168.1.1 dev wlan0 src $src uid 1000" ;;
        esac
    }
    src=192.168.1.5
    [ "$(_agent_sandbox_addresses)" = $'192.168.1.5 wlan0 (default)\n172.17.0.1 eth0' ]
    src=203.0.113.9   # public: never the default
    [ "$(_agent_sandbox_addresses)" = $'172.17.0.1 eth0\n192.168.1.5 wlan0' ]
    local port
    port="$(python3 -c 'import socket; s = socket.socket(); s.bind(("127.0.0.1", 0)); print(s.getsockname()[1])')"
    [ "$(_agent_sandbox_http_status 127.0.0.1 "$port")" = free ]
    python3 -m http.server "$port" --bind 127.0.0.1 >/dev/null 2>&1 3>&- &
    local pid=$!
    for _ in $(seq 50); do [ "$(_agent_sandbox_http_status 127.0.0.1 "$port")" = free ] || break; sleep 0.1; done
    local got
    got="$(_agent_sandbox_http_status 127.0.0.1 "$port")"
    kill "$pid"
    [ "$got" = 404 ]
}
