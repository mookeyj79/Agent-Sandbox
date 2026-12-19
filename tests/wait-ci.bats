#!/usr/bin/env bats
# skills/land/wait-ci.sh: a full sha only, a budget on every run, a report when one stalls.

setup() {
    REPO_ROOT="$(cd "$BATS_TEST_DIRNAME/.." && pwd)"
    fake="$BATS_TEST_TMPDIR/fake"
    mkdir -p "$fake/bin"
    # A fake gh: `run list --workflow` reads history.json, `run list` runs.json,
    # `run view` view.json; -q filters them with jq, as gh does.
    cat > "$fake/bin/gh" <<'EOF'
#!/usr/bin/env bash
src=""; q="."
case "$1 $2" in
    "run list") src=runs.json; [[ " $* " == *" --workflow "* ]] && src=history.json ;;
    "run view") src=view.json ;;
    "pr view") [ -f "$FAKE_GH/pr.json" ] || exit 1; src=pr.json ;;
    "pr checks") [[ " $* " == *" --watch "* ]] || cat "$FAKE_GH/checks.txt"; exit 0 ;;
    "repo view") echo owner/this-repo; exit 0 ;;
    *) echo "fake gh: unsupported $*" >&2; exit 2 ;;
esac
while [ $# -gt 0 ]; do [ "$1" = "-q" ] && q="$2"; shift; done
jq -r "$q" "$FAKE_GH/$src"
EOF
    chmod +x "$fake/bin/gh"
    export FAKE_GH="$fake" PATH="$fake/bin:$PATH" WAIT_CI_POLL=0 WAIT_CI_MIN_BUDGET=600
    sha=0123456789abcdef0123456789abcdef01234567
    echo '[]' > "$fake/history.json"
    echo '{"jobs": []}' > "$fake/view.json"
    cd "$BATS_TEST_TMPDIR"
}

# A timestamp $1 seconds ago, through jq: date -d is GNU only.
ago() { jq -rn --argjson s "$1" '(now - $s) | floor | todate'; }

# runs.json with one run: run <status> <conclusion> <seconds ago>
run_is() {
    printf '[{"databaseId": 7, "workflowName": "check", "workflowDatabaseId": 1, "status": "%s", "conclusion": "%s", "createdAt": "%s"}]\n' \
        "$1" "$2" "$(ago "$3")" > "$fake/runs.json"
}

@test "PR mode: waits on the PR's head commit, not local HEAD" {
    printf '{"headRefOid": "%s"}\n' "$sha" > "$fake/pr.json"
    run_is completed success 30
    printf 'check\tpass\n' > "$fake/checks.txt"
    run "$REPO_ROOT/skills/land/wait-ci.sh" 12
    [ "$status" -eq 0 ]
}

@test "PR mode: a PR this repo doesn't have fails at once" {
    run "$REPO_ROOT/skills/land/wait-ci.sh" 12
    [ "$status" -eq 2 ]
    [[ "$output" == *"no PR #12 in this repo (owner/this-repo)"* ]]
}

@test "refuses a short sha" {
    run "$REPO_ROOT/skills/land/wait-ci.sh" --commit f418963
    [ "$status" -eq 2 ]
    [[ "$output" == *"not a full commit sha"* ]]
}

@test "commit mode: green when every run passed" {
    run_is completed success 60
    run "$REPO_ROOT/skills/land/wait-ci.sh" --commit "$sha"
    [ "$status" -eq 0 ]
    [[ "$output" == "Green: 1 check(s)"* ]]
}

@test "commit mode: red lists the failed run" {
    run_is completed failure 60
    run "$REPO_ROOT/skills/land/wait-ci.sh" --commit "$sha"
    [ "$status" -eq 1 ]
    [[ "$output" == *$'check\tfail'* ]]
}

@test "a run past its budget stops the wait and names the stuck job" {
    run_is in_progress "" 1500
    echo '{"jobs": [{"name": "scan", "databaseId": 9, "status": "in_progress", "steps": [{"name": "gitleaks", "status": "completed"}]}]}' > "$fake/view.json"
    run "$REPO_ROOT/skills/land/wait-ci.sh" --commit "$sha"
    [ "$status" -eq 4 ]
    [[ "$output" == *"check (run 7): 25 min, budget 10 min"* ]]
    [[ "$output" == *"job scan (9): in_progress, every step finished: stuck"* ]]
}

@test "the budget is twice the median of recent successful runs" {
    run_is in_progress "" 1500
    # Median 900 s, so the budget is 30 min and a 25-minute run is still within it.
    printf '[{"createdAt": "%s", "updatedAt": "%s"}, {"createdAt": "%s", "updatedAt": "%s"}, {"createdAt": "%s", "updatedAt": "%s"}]\n' \
        "$(ago 5000)" "$(ago 4400)" "$(ago 4000)" "$(ago 3100)" "$(ago 3000)" "$(ago 1800)" > "$fake/history.json"
    # Still waiting two seconds in, rather than stalled (macOS has no timeout(1)).
    "$REPO_ROOT/skills/land/wait-ci.sh" --commit "$sha" > "$BATS_TEST_TMPDIR/out" 2>&1 &
    pid=$!
    sleep 2
    kill -0 "$pid"
    kill "$pid"
    [ ! -s "$BATS_TEST_TMPDIR/out" ]
}
