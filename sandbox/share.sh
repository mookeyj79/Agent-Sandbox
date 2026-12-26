#!/usr/bin/env bash
# The sandbox's half of opencode-remote-control: makes OpenCode's server, which listens on the
# sandbox's localhost, reachable on the port the wrappers publish. The server itself isn't touched,
# so a running turn carries on.
#
# Usage: bash share.sh start    start the relay, if it isn't running; exit 3: OpenCode isn't open yet
#        bash share.sh stop     stop it
set -u
port="${_AGENT_SANDBOX_RELAY_PORT:-49380}"   # the wrappers publish this one
state="${XDG_RUNTIME_DIR:-/tmp}/agent-sandbox-relay"   # "<pid> <server port>"

pid="" target=""
[ ! -r "$state" ] || read -r pid target < "$state"
# Still our relay, and not another program that has its pid now?
running() { [ -n "$pid" ] && tr '\0' ' ' 2>/dev/null < "/proc/$pid/cmdline" | grep -q 'relay\.py '; }
stop() { if running; then kill "$pid" 2>/dev/null; fi; rm -f "$state"; }

case "${1:-}" in
    start)
        url="$(opencode service status 2>/dev/null)"   # http://127.0.0.1:49374, or "stopped"
        now="$(printf '%s\n' "$url" | sed -n 's|^http://.*:\([0-9][0-9]*\)/*$|\1|p')"
        [ -n "$now" ] || { echo "OpenCode's server isn't running" >&2; exit 3; }
        if running && [ "$target" = "$now" ]; then exit 0; fi
        stop
        log="$(mktemp)"
        setsid python3 "$(dirname "$0")/relay.py" "$port" "$now" </dev/null >"$log" 2>&1 &
        pid=$!
        for _ in $(seq 50); do
            kill -0 "$pid" 2>/dev/null || break
            sleep 0.1
            # Its own word for it: a connection could be answered by another program on the port.
            if grep -qx listening "$log"; then
                printf '%s %s\n' "$pid" "$now" > "$state"
                rm -f "$log"
                exit 0
            fi
        done
        echo "The relay didn't start" >&2
        cat "$log" >&2
        stop
        rm -f "$log"
        exit 1 ;;
    stop) stop ;;
    *) echo "[X] Usage: bash share.sh start|stop" >&2; exit 2 ;;
esac
