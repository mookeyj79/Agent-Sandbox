#!/usr/bin/env bash
# Wait for CI on a pull request's pushed commit, then report.
# Usage: wait-ci.sh <pr> [sha]     (sha defaults to git rev-parse HEAD)
# Run it as one Bash call with a 600000 ms timeout, or with run_in_background
# when CI usually takes longer than 10 minutes.
# Exit: 0 green, 1 red (failing checks listed), 3 no run started for the commit.
set -uo pipefail

pr="${1:?usage: wait-ci.sh <pr> [sha]}"
sha="${2:-$(git rev-parse HEAD)}"

# Right after a push, gh pr checks still shows the previous commit's jobs, so first
# wait up to two minutes for a run on this commit.
started=0
for _ in $(seq 24); do
    if [ "$(gh run list --commit "$sha" --json status -q length 2>/dev/null || echo 0)" -gt 0 ]; then
        started=1
        break
    fi
    sleep 5
done
if [ "$started" = 0 ]; then
    echo "No CI run started for $sha in two minutes. Read the workflows' on: triggers:"
    echo "a path filter that skips this commit counts as no CI."
    exit 3
fi

gh pr checks "$pr" --watch --interval 15 >/dev/null 2>&1
# --watch can return before every job is reported; read the final state once more.
out="$(gh pr checks "$pr" 2>/dev/null)"
if printf '%s\n' "$out" | awk -F'\t' '$2 == "fail" || $2 == "cancel" { bad = 1 } END { exit !bad }'; then
    echo "Red:"
    printf '%s\n' "$out" | awk -F'\t' '$2 == "fail" || $2 == "cancel"'
    exit 1
fi
if printf '%s\n' "$out" | awk -F'\t' '$2 == "pending" { p = 1 } END { exit !p }'; then
    exec "$0" "$pr" "$sha"
fi
echo "Green: $(printf '%s\n' "$out" | grep -c .) check(s) passed or skipped."
