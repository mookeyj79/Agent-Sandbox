#!/usr/bin/env bash
# Report which branches' work is already on the default branch, however it got
# there: a merge, a squash of this branch or of another branch that contained it,
# a rebase or a cherry-pick. A branch has landed when some first-parent commit on
# the default branch, since the branch forked, already held all of its changes:
# merging the branch into that commit changes nothing. Work later edited further
# or reverted on the default branch still counts as landed.
# Usage: landed.sh <default> <ref>...    e.g. landed.sh main feat origin/old-fix
# Prints one line per ref: "landed <ref> <short sha> <subject>" or "live <ref>".
# Exit: 0 when every ref landed, 1 when any is live, 2 bad usage.
set -uo pipefail

[ $# -ge 2 ] || { echo "usage: landed.sh <default> <ref>..." >&2; exit 2; }
default="$1"; shift
git rev-parse --verify -q "$default^{commit}" >/dev/null || { echo "landed.sh: no such ref: $default" >&2; exit 2; }

status=0
for ref in "$@"; do
    if ! git rev-parse --verify -q "$ref^{commit}" >/dev/null; then
        echo "landed.sh: no such ref: $ref" >&2; status=1; continue
    fi
    if git merge-base --is-ancestor "$ref" "$default"; then
        echo "landed $ref $(git log -1 --format='%h %s' "$ref")"; continue
    fi
    hit=""
    base="$(git merge-base "$default" "$ref")"
    for c in $(git rev-list --first-parent --reverse "$base..$default"); do
        if t="$(git merge-tree --write-tree "$c" "$ref" 2>/dev/null)" &&
            [ "$t" = "$(git rev-parse "$c^{tree}")" ]; then
            hit="$c"; break
        fi
    done
    if [ -n "$hit" ]; then
        echo "landed $ref $(git log -1 --format='%h %s' "$hit")"
    else
        echo "live $ref"; status=1
    fi
done
exit "$status"
