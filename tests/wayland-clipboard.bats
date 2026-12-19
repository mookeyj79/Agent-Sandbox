#!/usr/bin/env bats
# sandbox/wayland-clipboard.py, OpenCode's Wayland clipboard, against a fake sbx: wl-clipboard's
# wl-copy and wl-paste are the clients (they speak the data-control protocol, as OpenCode does),
# and the sbx-clipboard scripts it calls record what they're given.

load helpers

setup() {
    # A Unix socket path must fit in 108 bytes, which BATS_TEST_TMPDIR may not.
    run_dir="$(mktemp -d /tmp/as-clip.XXXXXX)"
    sock="$run_dir/clip"
    bin="$BATS_TEST_TMPDIR/bin"
    mkdir -p "$bin"
    printf '#!/bin/sh\ncat > "%s/copied"\n' "$BATS_TEST_TMPDIR" > "$bin/sbx-clipboard-write"
    # The host clipboard holds an image: the type list for "", the bytes for image/png.
    printf '#!/bin/sh\nif [ -z "$1" ]; then echo image/png; elif [ "$1" = image/png ]; then printf PNGDATA; fi\n' \
        > "$bin/sbx-clipboard"
    chmod +x "$bin"/*
    export AGENT_SANDBOX_CLIPBOARD_BIN="$bin"
    server=""
}

teardown() {
    [ -z "$server" ] || kill "$server" 2>/dev/null || true
    [ ! -f "$run_dir/pid" ] || kill "$(cat "$run_dir/pid")" 2>/dev/null || true
    rm -rf "$run_dir"
}

need_wl_clipboard() {
    [ -x /usr/bin/wl-copy ] && [ -x /usr/bin/wl-paste ] || skip "wl-clipboard isn't installed"
}

start_server() {
    python3 "$REPO_ROOT/sandbox/wayland-clipboard.py" "$sock" &
    server=$!
    for _ in 1 2 3 4 5 6 7 8 9 10; do [ -S "$sock" ] && return 0; sleep 0.1; done
    return 1
}

# The text sbx-clipboard-write got, waiting a moment for the copy to arrive.
copied() {
    for _ in 1 2 3 4 5 6 7 8 9 10; do [ -s "$BATS_TEST_TMPDIR/copied" ] && break; sleep 0.1; done
    cat "$BATS_TEST_TMPDIR/copied"
}

@test "a copy goes to sbx-clipboard-write" {
    need_wl_clipboard
    start_server
    WAYLAND_DISPLAY="$sock" timeout 5 /usr/bin/wl-copy 'hello from the sandbox, ünïcode'
    [ "$(copied)" = 'hello from the sandbox, ünïcode' ]
}

@test "a new copy replaces the last, from a client that stays connected" {
    need_wl_clipboard
    start_server
    WAYLAND_DISPLAY="$sock" timeout 10 /usr/bin/wl-copy --foreground 'first' &
    local first=$!
    [ "$(copied)" = first ]
    rm "$BATS_TEST_TMPDIR/copied"
    WAYLAND_DISPLAY="$sock" timeout 5 /usr/bin/wl-copy 'second'
    [ "$(copied)" = second ]
    # The first copier lost the selection, so it exits, as under a real compositor.
    for _ in 1 2 3 4 5 6 7 8 9 10; do kill -0 "$first" 2>/dev/null || break; sleep 0.1; done
    run kill -0 "$first"
    [ "$status" -ne 0 ]
}

@test "a paste reads the host's image through sbx-clipboard" {
    need_wl_clipboard
    start_server
    [ "$(WAYLAND_DISPLAY="$sock" timeout 5 /usr/bin/wl-paste --list-types)" = image/png ]
    [ "$(WAYLAND_DISPLAY="$sock" timeout 5 /usr/bin/wl-paste --type image/png)" = PNGDATA ]
}

@test "a second server on the same socket leaves the first serving" {
    start_server
    run timeout 5 python3 "$REPO_ROOT/sandbox/wayland-clipboard.py" "$sock"
    [ "$status" -eq 0 ]
    kill -0 "$server"
    [ -S "$sock" ]
}

@test "replaces a socket left by a server that exited" {
    python3 -c 'import socket,sys; socket.socket(socket.AF_UNIX).bind(sys.argv[1])' "$sock"
    start_server
    kill -0 "$server"
}

@test "launch.sh points OpenCode at it" {
    # setsid isn't on macOS; this one records the server's pid for teardown.
    printf '#!/bin/sh\n"$@" &\necho $! > "%s/pid"\n' "$run_dir" > "$bin/setsid"
    printf '#!/bin/sh\necho "WAYLAND_DISPLAY=$WAYLAND_DISPLAY"\n' > "$bin/opencode"
    chmod +x "$bin/setsid" "$bin/opencode"
    PATH="$bin:$PATH" XDG_RUNTIME_DIR="$run_dir" WAYLAND_DISPLAY=wayland-0 \
        run bash "$REPO_ROOT/sandbox/launch.sh" --agent opencode
    [ "$output" = "WAYLAND_DISPLAY=$run_dir/agent-sandbox-clipboard" ]
    [ -S "$run_dir/agent-sandbox-clipboard" ]
}

@test "launch.sh leaves the other agents on sbx's bridge" {
    printf '#!/bin/sh\necho "WAYLAND_DISPLAY=$WAYLAND_DISPLAY"\n' > "$bin/claude"
    chmod +x "$bin/claude"
    PATH="$bin:$PATH" XDG_RUNTIME_DIR="$run_dir" WAYLAND_DISPLAY=wayland-0 \
        run bash "$REPO_ROOT/sandbox/launch.sh" --agent claude
    [ "$output" = "WAYLAND_DISPLAY=wayland-0" ]
    [ ! -e "$run_dir/agent-sandbox-clipboard" ]
}
