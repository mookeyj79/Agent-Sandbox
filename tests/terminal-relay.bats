#!/usr/bin/env bats
# sandbox/terminal-relay.py, which launch.sh starts agents behind when there's a terminal:
# drive-terminal.py is the user's terminal, and a fake claude is the agent.

load helpers

setup() {
    bin="$BATS_TEST_TMPDIR/bin"
    mkdir -p "$bin"
}

# A fake claude running this bash script.
agent() { { echo '#!/bin/bash'; cat; } > "$bin/claude"; chmod +x "$bin/claude"; }

# One that shows the bytes it gets, in hex without spaces, until a q (71). Python reads them raw.
hex_agent() {
    agent <<'SH'
exec python3 -c '
import os, tty
tty.setraw(0)
print("ready", end="", flush=True)
while True:
    data = os.read(0, 100)
    print("<" + data.hex() + ">", end="", flush=True)
    if b"q" in data: break
'
SH
}

# Runs launch.sh in a terminal: the steps, then -- and claude's arguments.
drive() {
    local steps=()
    while [ $# -gt 0 ] && [ "$1" != -- ]; do steps+=("$1"); shift; done
    [ $# -eq 0 ] || shift
    PATH="$bin:$PATH" run python3 "$REPO_ROOT/tests/drive-terminal.py" "${steps[@]}" -- \
        bash "$REPO_ROOT/sandbox/launch.sh" --agent claude "$@"
}

@test "ctrl-z never reaches the agent, in any form a terminal sends" {
    hex_agent
    local z
    for z in '\x1a' '\x1b[122;5u' '\x1b[122;5:1u' '\x1b[122:90;6u' '\x1b[122;133u' '\x1b[27;5;122~'; do
        drive expect:ready "send:a${z}b" pause:0.1 send:q
        [[ "$output" == *"<6162>"* ]] || { echo "$z: $output"; false; }
        [[ "$output" == *"exit status 0"* ]]
    done
}

@test "ctrl-z is dropped when it arrives in pieces" {
    hex_agent
    drive expect:ready 'send:\x1b[12' pause:0.005 'send:2;5u' pause:0.1 send:q
    [[ "$output" == *"ready<71>"* ]]
}

@test "every other key passes through unchanged" {
    hex_agent
    # Escape, Up, shift+enter, z, alt+z, ctrl+alt+z, ctrl+y, ctrl-c, and UTF-8.
    local key hex
    while read -r key hex; do
        drive expect:ready "send:$key" "expect:<$hex>" send:q
        [[ "$output" == *"exit status 0"* ]] || { echo "$key: $output"; false; }
    done <<'KEYS'
\x1b 1b
\x1b[A 1b5b41
\x1b[13;2u 1b5b31333b3275
\x1b[122u 1b5b31323275
\x1b[122;3u 1b5b3132323b3375
\x1b[122;7u 1b5b3132323b3775
\x1b[121;5u 1b5b3132313b3575
\x03 03
\xc3\xbc c3bc
KEYS
}

@test "a large paste and large output both arrive whole" {
    agent <<'SH'
exec python3 -c '
import os, sys, tty
tty.setraw(0)
print("ready", end="", flush=True)
# Writes more than a terminal holds before reading any of the paste. The terminal reads none of it
# until the paste is sent, so a relay that waits on either side never finishes.
sys.stdout.write("x" * 1000000); sys.stdout.flush()
n = 0
while n < 200000: n += len(os.read(0, 65536))
print("got", n, "end", flush=True)
'
SH
    drive expect:ready stall:0.3 "send:$(head -c 100000 /dev/zero | tr '\0' p)" "send:$(head -c 100000 /dev/zero | tr '\0' p)" 'expect:got 200000 end'
    [ "$(printf '%s' "$output" | tr -cd x | wc -c)" -ge 1000000 ]
}

@test "the agent gets the terminal's size, and its changes" {
    agent <<'SH'
trap 'stty size; exit 0' WINCH
stty size
echo ready
while :; do sleep 0.05; done
SH
    drive 'expect:24 80' expect:ready size:40x132 'expect:40 132'
    [[ "$output" == *"exit status 0"* ]]
}

@test "the agent's arguments, exit status and last output come through" {
    agent <<'SH'
for a; do echo "[$a]"; done
echo last
exit 3
SH
    drive -- --resume "two words" ''
    [[ "$output" == *$'[--resume]\r\n[two words]\r\n[]\r\nlast'* ]]
    [[ "$output" == *"exit status 3"* ]]
}

@test "the terminal is back in its normal mode after the agent" {
    hex_agent
    PATH="$bin:$PATH" run python3 "$REPO_ROOT/tests/drive-terminal.py" expect:ready send:q expect:same -- \
        bash -c 'a=$(stty -g); bash "$1" --agent claude; [ "$a" = "$(stty -g)" ] && echo same' _ "$REPO_ROOT/sandbox/launch.sh"
    [[ "$output" == *"exit status 0"* ]]
}

@test "a signal reaches the agent, and closing the terminal hangs it up" {
    agent <<SH
trap 'echo TERM > "$BATS_TEST_TMPDIR/got"; exit 0' TERM
trap 'echo HUP > "$BATS_TEST_TMPDIR/got"; exit 0' HUP
echo ready
while :; do sleep 0.05; done
SH
    drive expect:ready signal:SIGTERM
    [ "$(cat "$BATS_TEST_TMPDIR/got")" = TERM ]
    drive expect:ready hangup
    [ "$(cat "$BATS_TEST_TMPDIR/got")" = HUP ]
}

@test "the relay leaves the agent's environment alone" {
    agent <<'SH'
env | grep -v '^_=' | sort
echo "pipe $(trap -p PIPE)|"
SH
    PATH="$bin:$PATH" run python3 "$REPO_ROOT/tests/drive-terminal.py" -- \
        env -i PATH="$bin:$PATH" TERM=xterm bash "$REPO_ROOT/sandbox/launch.sh" --agent claude
    [[ "$output" != *LC_CTYPE* ]]
    [[ "$output" == *"pipe |"* ]]
}

@test "without python3 the agent starts directly, with a warning" {
    agent <<'SH'
echo started
SH
    local tool
    for tool in bash dirname; do ln -s "$(command -v $tool)" "$bin/$tool"; done
    run python3 "$REPO_ROOT/tests/drive-terminal.py" -- \
        /usr/bin/env PATH="$bin" bash "$REPO_ROOT/sandbox/launch.sh" --agent claude
    [[ "$output" == *"[!] python3 is missing"*started* ]]
    [[ "$output" == *"exit status 0"* ]]
}

@test "without a terminal the agent starts directly" {
    agent <<'SH'
ps -o args= -p "$PPID"
[ -t 0 ] || echo "no terminal"
SH
    PATH="$bin:$PATH" run bash "$REPO_ROOT/sandbox/launch.sh" --agent claude </dev/null
    [[ "$output" != *terminal-relay.py* ]]
    [[ "$output" == *"no terminal"* ]]
}
