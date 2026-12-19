---
name: land
description: Land the current work (commit, open a PR, wait for CI, then merge). Use when the user asks to land a change, or to commit, PR and merge in one go.
---

Land the current work on the default branch: commit, PR, **green** CI, squash-merge, sync. The user asked for all of it, so run straight through without stopping between steps. Stop only when a step goes **red**: a failed check, a conflict, a refused merge.

## Home repos

A **home repo** holds other projects as git repos of their own, in top-level folders its `.gitignore` ignores. List them from the repo root:

```bash
for d in */; do [ -e "$d.git" ] && git check-ignore -q "$d" && echo "${d%/}"; done
```

When that lists any, land each repo that has work: uncommitted changes, or a checked-out branch ahead of its default branch. Other branches are left alone. Take the sub-projects first and the home repo last, each from inside its own folder and following its own `AGENTS.md` or `CLAUDE.md`, with its own branch, commit and PR. A repo that goes **red** stops there; the others still land. When the arguments name a path, land only the repo that holds it. Report under one heading per repo.

Done when every repo with work is merged or stopped on a reported red.

## 0. Check for open gates

Before step 1, look for work this branch is still waiting on: subagents still running for it (code review, implementers, screenshot runs), or a PR or linked ticket that requires an owner approval nobody has given yet. If there is any, list it and ask once whether to land anyway. This is the one stop before red.

## 1. Commit

Find the default branch (`gh repo view --json defaultBranchRef -q .defaultBranchRef.name`). If you're on it, branch off with a short kebab-case name for the change. Read `git status --short` and stage the files that belong to this change. Leave unrelated files unstaged and mention them in the report. Commit with a message in the style of `git log --oneline -5`, without the `(#n)` at the end: the squash merge adds it.

If the default branch moved on (`git fetch`, then `git log HEAD..origin/<default>`), rebase onto it now so CI tests what will land. If this branch was stacked on a PR that has since been squash-merged, rebase only its own commits: `git rebase --onto origin/<default> <old base tip>`.

Done when `git status --short` shows nothing of this change left uncommitted.

## 2. Open the PR

`git push -u origin <branch>`. If the branch already has an open PR (`gh pr view --json number,state`), use that one and go to step 3. Otherwise write the body with the `pr` skill, or as a short summary of what changed and why if it isn't installed, and create the PR with `gh pr create --base <default> --title ... --body-file <file>`. Then read its number back with `gh pr view --json number -q .number 2>/dev/null` and use that in steps 3 and 4: what `gh pr create` printed also holds gh's stderr notices (an uncommitted-changes warning, the `hint:` block), and passing it to `gh pr merge` fails with `invalid qualified head ref format`.

To edit an existing body, read it with stderr dropped: `gh api repos/<owner>/<repo>/pulls/<n> --jq .body 2>/dev/null`. gh prints a `hint:` block on stderr for any PR call, and a reader that merges stderr into stdout (the REPL's `$`) writes the hint back into the body.

## 3. Wait for CI

If the repo has no `.github/workflows/`, skip to step 4.

Run `wait-ci.sh <n>` from this skill's folder, in the repo, as one Bash call with a 600000 ms timeout (`run_in_background` if CI usually takes longer than 10 minutes). It waits for the run on **the commit you pushed**, not the previous commit's jobs, then watches the checks. Use it for any CI wait, inside this skill or not: a hand-rolled `sleep` gets blocked, and a hand-rolled watch has no budget.

Every run gets a **budget**: twice the median of its workflow's recent successful runs, ten minutes at least. Exits:

- **0** green.
- **1** red, with the failing checks listed.
- **2** the commit isn't a full sha it can resolve: `gh run list --commit` matches only full shas, so a short one waits forever.
- **3** no run started for the commit in two minutes: read the workflows' `on:` triggers, since a path filter that skips the commit counts as no CI.
- **4** **stalled**: a run passed its budget. Tell the user at once what the report lists (run, minutes, budget, each unfinished job and its step). A job marked `stuck` finished every step but GitHub never closed it: `gh run cancel <run>`, then `gh run rerun <run>`, and wait again. A job still on a step is slow, not stuck: say so, and wait again only if the user agrees.

Done when every check has finished. **Green** means all passed. **Red** means anything failed: get the failing lines with `gh run view --job <id> --log-failed`, then fix the problem and go back to step 1, or stop and report it. Never merge red. A cancelled or skipped-by-hand check is not green: rerun it (`gh run rerun <id>`).

## 4. Merge

If a workflow on the default branch deploys to GitHub Pages (`actions/deploy-pages`), check that Pages is on (`gh api repos/<owner>/<repo>/pages`). On a 404, ask the user to turn it on before merging.

`gh pr merge <n> --squash --delete-branch`, or the method the repo history uses if squash isn't allowed (`gh repo view --json squashMergeAllowed,mergeCommitAllowed,rebaseMergeAllowed`).

If auto mode's safety check refuses the merge, stop. Tell the user the PR is green and waiting, and that they can approve the exact command with `/permissions` or merge it themselves.

## 5. Sync and report

`git checkout <default> && git pull --ff-only && git fetch --prune`.

When the PR's head was rebased onto the default branch's tip before merging, the merge commit holds the tree CI just passed: skip its runs, unless a workflow triggered only on the default branch does more than test (deploys, publishes, opens a follow-up PR). Otherwise, or for those workflows, watch the runs the merge commit starts with `wait-ci.sh --commit <merge sha>`, which has the same exits. A failed run goes in the report. A run that opens a follow-up PR (a bot's screenshot or lockfile PR) is part of this landing: wait for it, and land that PR through steps 3 and 4 before reporting.

Report in a few lines: PR link, merge commit, checks that ran (or "no CI"), and anything left unstaged or unverified, such as code CI doesn't exercise.
