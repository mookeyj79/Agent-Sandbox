#!/usr/bin/env bats
# sandbox/share.sh and its relay, with a fake opencode and a real server behind it.

load helpers

setup() {
    command -v setsid >/dev/null || skip "share.sh runs in the sandbox (Linux)"
    export XDG_RUNTIME_DIR="$BATS_TEST_TMPDIR/run" _AGENT_SANDBOX_RELAY_PORT
    mkdir -p "$XDG_RUNTIME_DIR" "$BATS_TEST_TMPDIR/bin" "$BATS_TEST_TMPDIR/a" "$BATS_TEST_TMPDIR/b"
    _AGENT_SANDBOX_RELAY_PORT="$(free_port)"
    printf '#!/bin/sh\necho "$*" >> "%s/oc-calls"\ncat "%s/oc-status"\n' "$BATS_TEST_TMPDIR" "$BATS_TEST_TMPDIR" > "$BATS_TEST_TMPDIR/bin/opencode"
    chmod +x "$BATS_TEST_TMPDIR/bin/opencode"
    PATH="$BATS_TEST_TMPDIR/bin:$PATH"
    share="$REPO_ROOT/sandbox/share.sh"
    servers=""
}

teardown() {
    [ -z "${share:-}" ] || bash "$share" stop
    # shellcheck disable=SC2086  # one pid per word
    [ -z "${servers:-}" ] || kill $servers 2>/dev/null || :
}

free_port() { python3 -c 'import socket; s = socket.socket(); s.bind(("127.0.0.1", 0)); print(s.getsockname()[1])'; }

# OpenCode's server on localhost, answering <text>: server <text>
server() {
    local port
    port="$(free_port)"
    echo "$1" > "$BATS_TEST_TMPDIR/$1/index.html"
    python3 -m http.server "$port" --bind 127.0.0.1 --directory "$BATS_TEST_TMPDIR/$1" >/dev/null 2>&1 3>&- &
    servers="$servers $!"
    for _ in $(seq 50); do curl -s --noproxy '*' -o /dev/null "http://127.0.0.1:$port/" && break; sleep 0.1; done
    echo "http://127.0.0.1:$port" > "$BATS_TEST_TMPDIR/oc-status"
}

through_relay() { curl -s --noproxy '*' -m 5 "http://127.0.0.1:$_AGENT_SANDBOX_RELAY_PORT/"; }

@test "start passes connections on to OpenCode's server, which it only asks where it is" {
    server a
    bash "$share" start 3>&-
    [ "$(through_relay)" = a ]
    [ "$(cat "$BATS_TEST_TMPDIR/oc-calls")" = "service status" ]
    # Again: the same relay.
    local before
    before="$(cat "$XDG_RUNTIME_DIR/agent-sandbox-relay")"
    bash "$share" start 3>&-
    [ "$(cat "$XDG_RUNTIME_DIR/agent-sandbox-relay")" = "$before" ]
}

@test "start follows a server that moved to another port" {
    server a
    bash "$share" start 3>&-
    server b
    bash "$share" start 3>&-
    [ "$(through_relay)" = b ]
}

@test "start fails with exit 3 while OpenCode isn't open" {
    echo stopped > "$BATS_TEST_TMPDIR/oc-status"
    run bash "$share" start
    [ "$status" -eq 3 ]
    ! through_relay
}

@test "start says why when the relay can't listen" {
    server a
    _AGENT_SANDBOX_RELAY_PORT="$(sed 's/.*://' "$BATS_TEST_TMPDIR/oc-status")"   # taken
    run bash "$share" start
    [ "$status" -eq 1 ]
    [[ "$output" == *"address already in use"* ]]
}

@test "stop ends the relay, and leaves another program that has its old pid alone" {
    server a
    bash "$share" start 3>&-
    bash "$share" stop
    ! through_relay
    sleep 30 3>&- &
    servers="$servers $!"
    echo "$! 1234" > "$XDG_RUNTIME_DIR/agent-sandbox-relay"
    bash "$share" stop
    kill -0 "$!"
}
