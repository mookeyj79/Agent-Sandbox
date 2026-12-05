#!/usr/bin/env bash
# Runs inside the t-judge sandbox for run-tests.ps1 ("Check an approval plugin under the
# OpenCode kit", Claude-Sandbox #67). Throwaway.
set -u
J=/tmp/judge
CFG="$HOME/.config/opencode"
T="$(cd "$(dirname "$0")" && pwd)"
PROJ="$(dirname "$T")"
mkdir -p "$J" "$CFG"
[ -f "$CFG/opencode.json" ] || echo '{}' > "$CFG/opencode.json"

jset() { jq "$@" "$CFG/opencode.json" > "$CFG/o.tmp" && mv "$CFG/o.tmp" "$CFG/opencode.json"; }

cmd=$1; shift
case $cmd in
  setup)
    jset --arg m "$1" '.model = $m'
    echo log > "$J/mode"
    echo "--- opencode --version"; opencode --version 2>&1
    echo "--- OPENCODE_* env"; env | grep '^OPENCODE' | sort
    echo "--- $CFG/opencode.json"; cat "$CFG/opencode.json"
    echo "--- $CFG"; ls -la "$CFG"
    echo "--- openai models"; opencode models 2>&1 | grep -i '^openai/' | head -40
    echo "--- opencode service --help"; opencode service --help 2>&1 | head -30
    echo "--- opencode plugin list --builtin"; opencode plugin list --builtin 2>&1 | head -30
    ;;
  small-model)
    jset --arg m "$1" '.small_model = $m'; cat "$CFG/opencode.json" ;;
  mode)
    echo "$1" > "$J/mode"; echo "{\"event\":\"case\",\"case\":\"$2\",\"mode\":\"$1\"}" >> "$J/log.jsonl"; echo "mode: $1" ;;
  install-global)
    mkdir -p "$CFG/plugins"; tr -d '\r' < "$T/judge.ts" > "$CFG/plugins/judge.ts"; ls -la "$CFG/plugins" ;;
  install-config)
    rm -f "$CFG/plugins/judge.ts"
    d="$HOME/.config/judge-test/judge"; mkdir -p "$d"; tr -d '\r' < "$T/judge.ts" > "$d/index.ts"
    jset --arg p "$d" '.plugins = [$p]'
    ls -la "$CFG/plugins" "$d"; cat "$CFG/opencode.json" ;;
  restart)
    opencode service stop 2>&1; echo "(service stop exit $?)" ;;
  run)
    cd "$PROJ" || exit 1
    start=$(date +%s)
    timeout 300 opencode run -m "$(jq -r .model "$CFG/opencode.json")" "$1" 2>&1
    code=$?
    echo "(opencode run exit $code, $(( $(date +%s) - start )) s)" ;;
  tui)
    cd "$PROJ" && exec opencode ;;
  show)
    # The log since the last case marker; everything if there is none.
    if [ ! -s "$J/log.jsonl" ]; then echo "(no log yet: the plugin has not loaded)"; exit 0; fi
    last=$(grep -n '"event":"case"' "$J/log.jsonl" | tail -1 | cut -d: -f1)
    tail -n +"${last:-1}" "$J/log.jsonl" ;;
  show-all)
    cat "$J/log.jsonl" 2>/dev/null || echo "(no log)" ;;
  mark)
    for f in "$@"; do if [ -e "$f" ]; then echo "$f: exists"; else echo "$f: absent"; fi; done ;;
  plugins)
    opencode plugin list 2>&1 | head -30 ;;
  *)
    echo "unknown command: $cmd" >&2; exit 2 ;;
esac
