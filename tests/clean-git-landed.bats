#!/usr/bin/env bats
# skills/clean-git/landed.sh: a branch has landed when its work is on the default branch,
# whether it was merged, squashed on its own or squashed inside another branch.

setup() {
    landed="$(cd "$BATS_TEST_DIRNAME/.." && pwd)/skills/clean-git/landed.sh"
    cd "$BATS_TEST_TMPDIR"
    git init -q -b main repo && cd repo
    export GIT_AUTHOR_NAME=t GIT_AUTHOR_EMAIL=t@t GIT_COMMITTER_NAME=t GIT_COMMITTER_EMAIL=t@t
    echo a > f && git add f && git commit -qm init
}

@test "a merged branch has landed" {
    git checkout -qb merged && echo m > m && git add m && git commit -qm m
    git checkout -q main && git merge -q --no-ff -m "merge" merged
    run "$landed" main merged
    [ "$status" -eq 0 ]
    [[ "$output" == "landed merged "* ]]
}

@test "a branch squashed inside another one has landed, even after main edits the same lines" {
    git checkout -qb inner && echo b >> f && git commit -qam b
    git checkout -qb outer && echo c > c && git add c && git commit -qm c
    git checkout -q main && git merge -q --squash outer && git commit -qm "squash outer"
    echo later >> f && git commit -qam later
    run "$landed" main inner outer
    [ "$status" -eq 0 ]
    [ "${lines[0]}" = "landed inner $(git rev-parse --short main~1) squash outer" ]
    [[ "${lines[1]}" == "landed outer "* ]]
}

@test "a branch with work found nowhere else is live" {
    git checkout -qb live && echo x > x && git add x && git commit -qm x
    git checkout -q main && echo y > y && git add y && git commit -qm y
    run "$landed" main live
    [ "$status" -eq 1 ]
    [ "$output" = "live live" ]
}

@test "a branch partly squashed is live" {
    git checkout -qb part && echo p > p && git add p && git commit -qm p
    echo q > q && git add q && git commit -qm q
    git checkout -q main && git checkout part~1 -- p && git commit -qm "only p"
    run "$landed" main part
    [ "$status" -eq 1 ]
}

@test "a missing ref is reported and counts as not landed" {
    run "$landed" main nope
    [ "$status" -eq 1 ]
    [[ "$output" == *"no such ref: nope"* ]]
}

@test "too few arguments is bad usage" {
    run "$landed" main
    [ "$status" -eq 2 ]
}
