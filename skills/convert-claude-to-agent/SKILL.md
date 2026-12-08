---
name: convert-claude-to-agent
description: Move a repo's `CLAUDE.md` instructions into `AGENTS.md`, leave `CLAUDE.md` as a one-line `@AGENTS.md` import, and repoint the docs at `AGENTS.md`. Never overwrites a populated `AGENTS.md`. Use only when the user asks to convert `CLAUDE.md` to `AGENTS.md` or runs /convert-claude-to-agent.
argument-hint: "[path to repo, default current]"
---

Make `AGENTS.md` the repo's instructions file, so every coding agent reads the same rules, and keep Claude Code reading them through a `CLAUDE.md` that only imports it. Work in the current repo, or the path in the arguments.

The rule this skill exists to keep: **a populated `AGENTS.md` is never overwritten, emptied or replaced.** A file is **populated** when it holds any non-whitespace character; an empty or whitespace-only file is **blank**. Only `git mv`/`mv -n` and the guarded commands below touch `AGENTS.md`; never write it with `>`, `cp`, `mv` without `-n`, or the Write tool when it already exists.

## 1. Find the files

```bash
git ls-files -co --exclude-standard -- ':(glob)**/CLAUDE.md'
```

Each `CLAUDE.md` is converted in its own directory, next to its own `AGENTS.md`. Skip any inside a nested git repo or submodule: that repo is converted on its own. Leave `CLAUDE.local.md` and `~/.claude/CLAUDE.md` alone.

The repo root is always on the list, whether or not it has a `CLAUDE.md`.

Done when you have the list of directories to convert.

## 2. Classify each directory

For each directory, check both files. A file is populated when this succeeds:

```bash
grep -q '[^[:space:]]' FILE 2>/dev/null
```

| `CLAUDE.md` | `AGENTS.md` | Case |
|---|---|---|
| imports `@AGENTS.md` (a line that is exactly that) | any | **Done already.** Skip it and report it. |
| populated | missing or blank | **Move.** |
| populated | populated, same text (ignoring trailing whitespace) | **Duplicate.** |
| populated | populated, different text | **Conflict.** |
| blank or missing | populated | **Point only.** |
| blank or missing | missing or blank, at the repo root | **No instructions.** |
| blank or missing | missing or blank, below the root | **Nothing to convert.** Skip it and report it. |

Done when every directory has exactly one case.

## 3. Convert

**Move** (the only case where `CLAUDE.md`'s text becomes `AGENTS.md`):

```bash
cd <dir>
grep -q '[^[:space:]]' AGENTS.md 2>/dev/null && { echo "AGENTS.md is populated: stop" >&2; exit 1; }
[ -e AGENTS.md ] && git rm -q --cached --ignore-unmatch AGENTS.md && rm AGENTS.md   # blank only
git mv CLAUDE.md AGENTS.md 2>/dev/null || mv -n CLAUDE.md AGENTS.md
printf '@AGENTS.md\n' > CLAUDE.md
```

`git mv` keeps the history on `AGENTS.md`. Run the guard line every time, right before the move, even though step 2 already checked: the file can change between steps.

**Duplicate:** `AGENTS.md` already holds the text. Replace `CLAUDE.md` with the import line; leave `AGENTS.md` as it is.

**Point only:** replace the blank `CLAUDE.md` with the import line (create it if missing). `AGENTS.md` is not touched.

**No instructions:** the repo has no rules file to convert. Tell the user so and ask whether to write a new `AGENTS.md`. If they say no, stop. If yes, write one the way `/init` does: read the README, manifests, build, test and CI files and the layout, then write a short `AGENTS.md` with what an agent can't quickly work out alone: the commands to build, test and lint (one test too), the architecture that spans several files, and the repo's conventions and gotchas. Leave out generic advice and anything a directory listing shows. Check every command against the repo before writing it down. Create the file only if it is still missing or blank (run the guard line first), then make `CLAUDE.md` the import line.

**Conflict:** change nothing in that directory yet. Show the user a diff (`git diff --no-index AGENTS.md CLAUDE.md`) and ask which to do:

- merge: add the parts of `CLAUDE.md` that `AGENTS.md` lacks to the end of `AGENTS.md` (append only, with an edit, never a rewrite), then make `CLAUDE.md` the import line;
- keep `AGENTS.md` and drop `CLAUDE.md`'s text;
- leave this directory unconverted.

Then do what they chose. Don't guess: losing either file's rules is the failure this skill guards against.

If `CLAUDE.md` holds rules that only make sense for Claude Code (its hooks, `/` commands, `settings.json`), still move them: `AGENTS.md` is the one file of rules. Mention them in the report so the user can move them back under the `@AGENTS.md` line if they want them Claude-only.

Done when every converted `CLAUDE.md` is exactly `@AGENTS.md` and no `AGENTS.md` lost a line. Check the second with `git diff -- '*AGENTS.md'`: an existing `AGENTS.md` may only show added lines.

## 4. Repoint the docs

Find every mention:

```bash
git grep -n 'CLAUDE\.md' -- ':!:*CLAUDE.md'
```

Change a mention to `AGENTS.md` when it points the reader at this repo's instructions file: "see `CLAUDE.md`", "follow the rules in CLAUDE.md", a link like `[CLAUDE.md](CLAUDE.md)` or `docs/CLAUDE.md` (when that file was converted). Collapse "`AGENTS.md` or `CLAUDE.md`" and the like to `AGENTS.md`. Fix the grammar around it if the sentence changes, and keep link text and target in step.

Leave a mention alone when it is about the `CLAUDE.md` file itself rather than this repo's rules: how Claude Code loads `CLAUDE.md`, code or config that reads, writes or ignores a file by that name, `~/.claude/CLAUDE.md`, `CLAUDE.local.md`, a test fixture, a quoted error. Also leave history as written: changelogs, release notes, ADRs and other decision records describe what was true then.

This covers every tracked text file, not only Markdown: code comments, CI files and templates count. When you can't tell which kind a mention is, leave it and list it in the report.

Done when every remaining match from the grep is one you chose to leave.

## 5. Verify

```bash
git status --short
git grep -n 'CLAUDE\.md' -- ':!:*CLAUDE.md'
```

Check that each converted `CLAUDE.md` contains only `@AGENTS.md`, each `AGENTS.md` is populated, and every link you changed resolves to a file that exists. If the repo has a doc or link check (in `AGENTS.md`, the README or CI), run it.

## 6. Report

Don't commit. Tell the user in a few lines: each directory and its case, whether a new `AGENTS.md` was written, any **Conflict** and what was decided, the files whose mentions you changed, the mentions you left and why (grouped), and any Claude-only rules now in `AGENTS.md`.
