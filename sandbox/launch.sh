#!/usr/bin/env bash
# Runs the sandbox's agent, once sandbox/setup.sh has prepared it. The wrappers call this with
# `sbx exec`, giving the agent and then the user's arguments, which go to the agent unchanged.
#
# Usage: bash launch.sh --agent <id> [args...]
set -u

if [ "${1:-}" != --agent ]; then
    echo "agent-sandbox: usage: bash launch.sh --agent <id> [args...]" >&2
    exit 2
fi
agent="${2:-}"
shift 2

case "$agent" in
    claude) exec claude "$@" ;;
    opencode) exec opencode "$@" ;;
    *) echo "agent-sandbox: unknown agent '$agent'; launch.sh can't start it" >&2; exit 2 ;;
esac
