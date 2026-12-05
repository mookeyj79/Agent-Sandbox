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
    # The kits put these agents' no-prompt flags in the image's entrypoint, which `sbx exec`
    # skips (codex's is in its config instead), so they're given here.
    codex) exec codex "$@" ;;
    copilot) exec copilot --yolo "$@" ;;
    cursor) exec cursor-agent --yolo "$@" ;;
    devin) exec devin --permission-mode dangerous --respect-workspace-trust=false "$@" ;;
    # With Ollama set, prepare wrote an agent file on the server's models (setup.sh,
    # add_ollama_docker_agent), as Docker Agent has no user config for a provider.
    docker-agent)
        if [ -f "$HOME/.agents/ollama.yaml" ]; then
            exec docker-agent run --yolo "$HOME/.agents/ollama.yaml" "$@"
        fi
        exec docker-agent run --yolo "$@" ;;
    droid) exec droid --auto high "$@" ;;
    kiro) exec kiro-cli chat --trust-all-tools "$@" ;;
    *) echo "agent-sandbox: unknown agent '$agent'; launch.sh can't start it" >&2; exit 2 ;;
esac
