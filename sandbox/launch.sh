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

# OpenCode copies by owning the Wayland selection itself (it never runs wl-copy), and sbx's
# Wayland bridge doesn't pass that on to the host. wayland-clipboard.py is a Wayland clipboard
# that copies through sbx's sbx-clipboard-write instead; point OpenCode at it once it listens.
# Without python3, or if it doesn't start, OpenCode keeps sbx's bridge.
own_clipboard() {
    local sock="${XDG_RUNTIME_DIR:-/run/user/$(id -u)}/agent-sandbox-clipboard"
    command -v python3 >/dev/null 2>&1 || return 0
    setsid python3 "$(dirname "$0")/wayland-clipboard.py" "$sock" </dev/null >/dev/null 2>&1 &
    for _ in 1 2 3 4 5 6 7 8 9 10; do
        [ -S "$sock" ] && { export WAYLAND_DISPLAY="$sock"; return 0; }
        sleep 0.1
    done
}

case "$agent" in
    claude) exec claude "$@" ;;
    opencode) own_clipboard; exec opencode "$@" ;;
    # The kits put these agents' no-prompt flags in the image's entrypoint, which `sbx exec`
    # skips (codex's is in its config instead), so they're given here.
    codex) exec codex "$@" ;;
    copilot) exec copilot --yolo "$@" ;;
    cursor) exec cursor-agent --yolo "$@" ;;
    devin) exec devin --permission-mode dangerous --respect-workspace-trust=false "$@" ;;
    # Always Docker Agent's default agent, so its default model never changes. With Ollama set,
    # prepare also wrote an agent file on the server's models (setup.sh, add_ollama_docker_agent),
    # which the user runs by giving its path: docker-agent /home/agent/.agents/ollama.yaml
    docker-agent) exec docker-agent run --yolo "$@" ;;
    droid) exec droid --auto high "$@" ;;
    kiro) exec kiro-cli chat --trust-all-tools "$@" ;;
    *) echo "agent-sandbox: unknown agent '$agent'; launch.sh can't start it" >&2; exit 2 ;;
esac
