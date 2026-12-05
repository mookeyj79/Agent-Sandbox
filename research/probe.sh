#!/usr/bin/env bash
# Runs inside a sandbox. Prints the facts about one agent's kit that need no
# sign-in. Usage: probe.sh <agent-id> <project-path-in-sandbox> [short]
# "short" prints only paths, mounts, skills and the agents' state folders.
# Never prints credential values: env vars by name only, no auth files.
id=$1
proj=$2
full=1; [ "${3-}" = short ] && full=

h() { printf '\n### %s\n' "$*"; }

h "identity and paths"
echo "user=$(id -un) uid=$(id -u) HOME=$HOME"
echo "exec cwd=$PWD"
echo "project=$proj"
echo "PATH=$PATH"

if [ -n "$full" ]; then
h "binaries"
for b in codex copilot cursor-agent agent cursor devin devin-cli docker-agent droid kiro kiro-cli python3 python pip uv gh git jq node; do
  p=$(command -v "$b" 2>/dev/null) || { printf '%-14s -\n' "$b"; continue; }
  printf '%-14s %s' "$b" "$p"
  [ -L "$p" ] && printf ' -> %s' "$(readlink -f "$p")"
  echo
done

h "versions"
case $id in
  codex) bins=(codex) ;;
  copilot) bins=(copilot) ;;
  cursor) bins=(cursor-agent) ;;
  devin) bins=(devin devin-cli) ;;
  docker-agent) bins=(docker-agent) ;;
  droid) bins=(droid) ;;
  kiro) bins=(kiro-cli) ;;
  *) bins=() ;;
esac
for b in "${bins[@]}" python3; do
  command -v "$b" >/dev/null || continue
  echo "\$ $b --version"
  timeout 20 "$b" --version </dev/null 2>&1 | head -5
done

for b in "${bins[@]}"; do
  command -v "$b" >/dev/null || continue
  h "$b --help"
  timeout 20 "$b" --help </dev/null 2>&1 | head -80
done
case $id in
  docker-agent) h "docker-agent run --help"; timeout 20 docker-agent run --help </dev/null 2>&1 | head -80 ;;
  kiro) h "kiro-cli chat --help"; timeout 20 kiro-cli chat --help </dev/null 2>&1 | head -80 ;;
esac

h "environment (names only)"
env | cut -d= -f1 | grep -Ei 'copilot|cursor|devin|factory|droid|openai|anthropic|github|^gh_|kiro|cagent|docker_agent|sbx|codex|proxy|workspace' | sort

fi

h "mounts under /home/agent and the project"
grep -E " /home/agent| $proj" /proc/mounts | awk '{print $2, $3, $4}' | cut -c1-200

h "skills folders"
for d in ~/.agents/skills ~/.claude/skills ~/.codex/skills ~/.copilot/skills ~/.cursor/skills \
         ~/.factory/skills ~/.kiro/skills ~/.config/devin/skills ~/.config/opencode/skills; do
  [ -e "$d" ] || { echo "$d: missing"; continue; }
  n=$(find -L "$d" -mindepth 2 -maxdepth 2 -name SKILL.md 2>/dev/null | wc -l)
  echo "$d: present, $(ls -A "$d" 2>/dev/null | wc -l) entries, $n SKILL.md readable (following links)"
  ls -la "$d" 2>&1 | sed -n '2,4p'
done

if [ -n "$full" ]; then
h "guidance files (AGENTS.md, KIRO.md, CLAUDE.md, copilot-instructions.md, steering)"
find / \( -path /proc -o -path /sys -o -path /dev -o -path /usr -o -path /var/lib -o -path /tmp -o -path /opt -o -name node_modules -o -path '/c' -o -path '/mnt' \) -prune -o \
  \( -name AGENTS.md -o -name AGENT.md -o -name KIRO.md -o -name CLAUDE.md -o -name copilot-instructions.md -o -path '*/.kiro/steering/*' \) \
  -print 2>/dev/null | grep -v '/skills/' | while read -r f; do
  echo "== $f ($(wc -c < "$f") bytes), first lines:"
  head -3 "$f" | cut -c1-160
done

h "project folder and its parent, as seen inside"
ls -la "$proj" 2>&1
ls -la "$(dirname "$proj")" 2>&1

h "agent config files (no credentials)"
for f in ~/.codex/config.toml ~/.copilot/config.json ~/.copilot/settings.json ~/.cursor/cli-config.json \
         ~/.config/devin/config.json ~/.factory/settings.json ~/.kiro/settings/permissions.yaml \
         ~/.config/cagent/config.yaml; do
  [ -f "$f" ] || continue
  echo "== $f"
  head -40 "$f" | cut -c1-200
done
fi
h "agent state folders"
for d in ~/.codex ~/.copilot ~/.cursor ~/.config/devin ~/.factory ~/.kiro ~/.config/cagent ~/.cagent ~/.local/share/kiro-cli ~/.local/share/devin; do
  [ -d "$d" ] && { echo "== ls $d"; ls -A "$d"; }
done

[ -n "$full" ] || exit 0
h "GitHub from inside"
echo "\$ gh auth status"; timeout 30 gh auth status 2>&1 | head -8
echo "\$ git config --get-regexp credential"; git config --global --get-regexp credential 2>&1
echo "\$ curl api.github.com"; timeout 20 curl -s -o /dev/null -w '%{http_code}\n' https://api.github.com/user -H "Authorization: Bearer ${GH_TOKEN:-none}" 2>&1
echo "\$ git ls-remote (read)"; timeout 30 git ls-remote https://github.com/mookeyj79/Claude-Sandbox HEAD 2>&1 | head -3
echo "\$ git push --dry-run (authenticates, changes nothing)"
cd "$proj" && timeout 60 git push --dry-run https://github.com/mookeyj79/Claude-Sandbox HEAD:refs/heads/agent-test-dry-run 2>&1 | tail -5
true
