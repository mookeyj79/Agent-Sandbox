---
name: clean-git
description: Merge outstanding PRs, then prune dead worktrees and branches. Use only when the user asks to clean up git or runs /clean-git, including as one step of a chained request.
---

Tidy the current repo: land open PRs, then sweep away what they leave behind. Merge first so the sweep catches the branches the merges just finished.

## Home repos

A **home repo** holds other projects as git repos of their own, in top-level folders its `.gitignore` ignores. List them from the repo root:

```bash
for d in */; do [ -e "$d.git" ] && git check-ignore -q "$d" && echo "${d%/}"; done
```

When that lists any, run every step below once per repo: the home repo and each sub-project, working from inside that repo's folder and following its own `AGENTS.md` or `CLAUDE.md`. `gh` targets the repo of the folder it runs in, so a PR is merged only from inside its own repo. When the arguments name a path, run only in the repo that holds it. Report under one heading per repo.

Done when the report covers the home repo and every sub-project.

## 1. Merge outstanding PRs

`git fetch --prune`, then list open PRs with `gh pr list`. For each one, check `gh pr view <n> --json mergeable,mergeStateStatus,isDraft,reviewDecision,statusCheckRollup` and merge it when it is **green**: not a draft, mergeable, checks passing, no changes requested. Merge with `gh pr merge <n> --delete-branch`, using a merge method the repo allows (`gh repo view --json mergeCommitAllowed,squashMergeAllowed,rebaseMergeAllowed`; prefer squash when several are allowed).

A PR that is not green stays open; note why for the report.

Each merge can start workflows that open a follow-up PR (a bot's screenshot or lockfile PR). After the last merge, wait for the runs on the default branch to finish (`gh run list --branch <default>`), list open PRs again, and treat new ones the same way.

Done when every open PR, including those the merges opened, is either merged or has a recorded reason it was left open.

## 2. Prune worktrees

Run `git worktree prune`, then walk `git worktree list`. A worktree is **dead** when its directory no longer exists, or its branch has no open PR and has landed: `landed.sh` (step 3) prints it as `landed`. Remove dead worktrees with `git worktree remove <path>`.

Keep the worktree this session is running in, and any worktree with uncommitted or unpushed work (`git -C <path> status --porcelain`, `git -C <path> log @{u}..`). Report those instead.

## 3. Prune branches

Switch the main worktree to the default branch and fast-forward it (`git pull --ff-only`). Fetch every PR once, rather than calling `gh` per branch: `gh pr list --state all --limit 500 --json number,state,headRefName`. A branch with an open PR is live: keep it.

Every other branch is judged by its work, not by its PR. Run `landed.sh <default> <ref>...` from this skill's folder, in the repo, on every local branch and every remote branch (`origin/<name>` from `git branch -r`) in one call. It prints `landed <ref> <sha> <subject>` when the default branch already holds all of the branch's changes, however they got there: a merge, a squash of this branch, a squash of another branch that contained it, a rebase or a cherry-pick. Many branches land with no PR of their own, so a missing PR says nothing about a branch's work.

A **landed** branch is dead. Delete a local one with `git branch -D` (its commits are on the default branch under other hashes, so `-d` refuses), and a remote one with `git push origin --delete <name>`. A branch `landed.sh` prints as `live` has work found nowhere else: keep it and report it, with its last commit (`git log -1 --format='%h %cs %s' <ref>`).

Done when every branch other than the default, local and remote, is deleted or listed in the report with a reason.

## 4. Report

One short summary: PRs merged, PRs left open (with reason), worktrees and branches removed, and anything kept that the user may want to look at.

When the user asked for everything but the default branch gone and something was kept, open the report with it, and ask one direct question per item: finish and merge, delete, or keep.
