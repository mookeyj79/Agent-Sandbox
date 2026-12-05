# Claude Code in Docker Sandboxes

**Type `claude` as usual: it runs in a fresh Docker Sandbox, not on your machine.**

[Install](#install) ·
[Setup by hand](docs/setup.md) ·
[Troubleshooting](docs/troubleshooting.md) ·
[Network policy](NETWORK-POLICY.md) ·
[Glossary](GLOSSARY.md) ·
[Licence](LICENSE)

[![Lint](https://github.com/mookeyj79/Claude-Sandbox/actions/workflows/lint.yml/badge.svg)](https://github.com/mookeyj79/Claude-Sandbox/actions/workflows/lint.yml)
[![Test](https://github.com/mookeyj79/Claude-Sandbox/actions/workflows/test.yml/badge.svg)](https://github.com/mookeyj79/Claude-Sandbox/actions/workflows/test.yml)
[![License: MIT](https://img.shields.io/badge/license-MIT-blue.svg)](LICENSE)

Claude Code installs packages, runs scripts and starts processes as it works. Agent Sandbox gives every `claude` run its own [Docker Sandbox](https://docs.docker.com/ai/sandboxes/) (`sbx`), a microVM that's deleted when Claude exits. Your project folder is mounted in, your sessions come back for `--resume`, and nothing Claude installs touches your machine.

It works the same from PowerShell on Windows and from bash or zsh on Linux and macOS.

## Install

You need Windows 11 with Windows Hypervisor Platform turned on, or Linux with KVM. See [Requirements](docs/setup.md#1-requirements) to check.

**Windows** (Windows PowerShell 5.1 or PowerShell 7):

```powershell
& ([scriptblock]::Create((irm https://raw.githubusercontent.com/mookeyj79/Claude-Sandbox/main/install.ps1)))
```

**Ubuntu 24.04+ or Debian 13+**, or a distro built on them such as Linux Mint 22+:

```bash
curl -fsSL https://raw.githubusercontent.com/mookeyj79/Claude-Sandbox/main/install.sh | bash
```

The install does every step in [Setup](docs/setup.md) for you:

- First it asks which agents you want, from a numbered list; agents it finds on your machine are ticked. Enter keeps the ticked ones. To choose without being asked, pass `--agents claude` (`-Agents claude` in PowerShell). Your choice is saved as `AGENT_SANDBOX_AGENTS` in your shell profile. When you choose both `claude` and `opencode`, it also asks whether OpenCode should use your Claude subscription (see [Claude subscription in OpenCode](#claude-subscription-in-opencode); `--opencode-claude-subscription` or `--no-opencode-claude-subscription` answer it without asking, `-OpenCodeClaudeSubscription` or `-NoOpenCodeClaudeSubscription` in PowerShell).
- It installs sbx, Git and the GitHub CLI (with winget, or apt), and PowerShell 7 on Windows. On Linux it adds you to the `kvm` group.
- It signs you in to GitHub and Docker, each in your browser, and sets the network policy and GitHub access for sandboxes.
- It clones this repo to `~/Agent-Sandbox` (set `AGENT_SANDBOX_DIR` to put it elsewhere; a clone already at `~/Claude-Sandbox` is reused), and loads the wrapper in every new terminal. If you run it from a clone, it uses that clone.

It's safe to run again: anything already done is left alone. If you use [Nowhere](https://github.com/mookeyj79/Nowhere), the wrapper is loaded from Nowhere's local override, and `goto as` takes you to the clone. Anything the install couldn't do, such as a sign-in with no terminal to ask in, is listed at the end with the command to run.

On Fedora, RHEL, macOS or another distro, or to do it by hand, follow [Setup by hand](docs/setup.md#by-hand).

### Try it

In a new terminal (on Windows, PowerShell 7: `pwsh`):

```text
cd <some project>
claude          # first run downloads the sandbox image (~430 MB)
/login          # inside Claude, once. Later sandboxes start signed in.
```

The launch prints `agent-sandbox (<commit>): starting claude-<folder>-<hash>-<id>`. Inside Claude, check where you are:

```text
! echo $SANDBOX_NAME
claude-my-project-1a2b3c4d-x7k2
```

Outside a sandbox that prints nothing. More ways to tell:

| Check | Sandboxed | Not sandboxed |
|---|---|---|
| `Get-Command claude` (PowerShell) / `type claude` (bash) | `Function` / `claude is a function` | `Application` / a file path |
| On launch | `agent-sandbox (<commit>): starting claude-<folder>-<hash>-<id>` | nothing |
| `! echo $SANDBOX_NAME` inside Claude | `claude-my-project-1a2b3c4d-x7k2` | empty |
| `! whoami` inside Claude | `agent` | your username |
| `sbx ls` in another terminal | sandbox listed as `● running` | nothing |

## What you get

- **Same commands:** `claude`, `claude --resume`, `claude -c`, `claude "fix the bug"`, ...
- **Host Claude still there:** `claude-local` runs the Claude Code installed on your machine, with the same arguments, when there is one.
- **A fresh sandbox every run,** deleted when Claude exits. Packages, binaries and stray processes never touch your machine.
- **History is kept:** sessions are saved on your machine and restored into the next sandbox, so `--resume` works.
- **Old chats are searchable:** Claude can read earlier sessions from your other projects and from host Claude, read-only.
- **Any number of windows,** in the same folder or different ones. Each gets its own sandbox.
- **Your defaults:** Opus, medium effort, auto permission mode.
- **A guard on `rm -r`:** a hook stops Claude from recursively deleting the project folder, a folder at its top, or a git repo inside it.
- **Commits as your GitHub noreply address**, so a push is never rejected for publishing a private email. Setup reads the account with `gh api user` and leaves an identity you already set.
- **Chromium, ShellCheck, Python 3, PowerShell (`pwsh`) and [prek](https://github.com/j178/prek) installed** in every sandbox before Claude starts, with `pre-commit` running prek so hooks set up elsewhere still work, alongside the Claude Code update (about a minute). If an install fails, the launch says so and how to retry.
- **Skills installed for you:** [Matt Pocock's skills](https://github.com/mattpocock/skills) and this repo's own [`/clean-git`](skills/clean-git/SKILL.md), [`/clean-repo`](skills/clean-repo/SKILL.md), [`/clean-docs`](skills/clean-docs/SKILL.md), [`/create-human-guide`](skills/create-human-guide/SKILL.md), [`/land`](skills/land/SKILL.md) and [`/update-readme`](skills/update-readme/SKILL.md), refreshed daily.

## Usage

| Command | What happens |
|---|---|
| `claude` | Fresh sandbox for this folder, history restored, Claude starts. Deleted on exit. |
| `claude --resume` / `claude -c` | Resume an earlier session from this folder. |
| `claude "do X"` | Start with a prompt. |
| `agent-sandbox --agent claude ...` | The same as `claude ...`, for scripts: every argument after the agent id goes to the agent unchanged. |
| `claude-local ...` | Run the real Claude Code on the host, with the same arguments. Only there if Claude Code is installed on the host when the terminal opens. |
| `claude.exe ...` (PowerShell) / `command claude ...` (bash) | The same, even when `claude-local` isn't there. |
| `$env:CLAUDE_NO_SANDBOX='1'` / `export CLAUDE_NO_SANDBOX=1` | Use the host for the rest of this shell session. |

### Defaults

New sandboxes start with **Opus, medium effort, auto mode**. A flag overrides these for one run (`claude --model sonnet`), and so do in-session changes (`/model`, Shift+Tab). To change the defaults, set these in your profile (bash: `export ...`):

```powershell
$env:AGENT_SANDBOX_CLAUDE_MODEL           = 'opus'      # any model alias or ID
$env:AGENT_SANDBOX_CLAUDE_EFFORT          = 'medium'    # low | medium | high | ...
$env:AGENT_SANDBOX_CLAUDE_PERMISSION_MODE = 'auto'      # auto | bypassPermissions | default | acceptEdits | plan
```

`unset` keeps the sandbox's own default (bash also accepts an empty string). For the permission mode, that default is `bypassPermissions`. The defaults themselves are at the top of `sandbox/setup.sh`. The old `CLAUDE_SANDBOX_*` names still work for now, with a warning.

### Earlier sessions

Claude can look things up in earlier chats, including ones from other projects. Each sandbox gets two read-only mounts, and `sandbox/setup.sh` adds a note to the sandbox's `~/.claude/CLAUDE.md` saying where they are:

| Path in the sandbox | Contents |
|---|---|
| `/agent-sandbox-history` | The history store: sessions run in sandboxes, for every agent and project (`claude/<project>/`) |
| `/claude-history-host` | The host's `~/.claude/projects`: sessions run directly on the host (mounted only if the folder exists) |

Ask naturally, such as "check how we fixed this in the blog project". Other limits:

- **Reading, not resuming:** `--resume` still only finds the current folder's sessions, so run it from the project the session belongs to.
- **Open windows:** a sandbox's sessions reach the store when it exits, so a chat in a window that's still open isn't visible yet.
- **Privacy:** transcripts hold everything from those sessions, including file contents, command output and anything you pasted, so any sandboxed agent can read all of it. To keep them out, set `AGENT_SANDBOX_SHARE_HISTORY` to `0`. Sessions from the current folder are still restored, because `--resume` needs them.

**Why auto and not bypass?** The sandbox protects your machine, but your project folder is mounted read-write and GitHub is reachable. Auto mode runs routine work without prompts and still blocks risky actions like deleting the project or force-pushing. Choose `bypassPermissions` only if your work is always committed and pushed.

### Claude subscription in OpenCode

OpenCode can run on your Claude subscription instead of an API key, through its `claude-agent` models. The install turns this on when you answer yes; to turn it on by hand, set this in your profile and open a new terminal:

```powershell
$env:AGENT_SANDBOX_OPENCODE_CLAUDE_SUBSCRIPTION = '1'    # bash: export AGENT_SANDBOX_OPENCODE_CLAUDE_SUBSCRIPTION=1
```

Each OpenCode sandbox then gets Claude Code (installed once, about a minute, then reused), connects `claude-agent`, and makes `claude-agent/sonnet` the default model. A project's own `opencode.json` still picks its model. The Claude Code that OpenCode runs never sees the sandbox's Anthropic API key, so a turn uses the subscription or fails; it's never billed to the key.

To log in, the first time:

1. Run `opencode` in a project. It prints a warning with a command like `sbx exec -it opencode-myproject-1a2b3c4d-x9k2 claude auth login`.
2. Run that command in a second terminal, while OpenCode is open, and finish in your browser.

When OpenCode exits, the login is saved on your machine (beside the history store, in `agent-sandbox/claude-subscription`, under `%LOCALAPPDATA%` or `~/.local/share`), and later OpenCode sandboxes reuse it. Your host's own Claude login is never copied into a sandbox.

**Known limit:** two OpenCode sandboxes open at once start from the same saved login, and when one refreshes it the other can be logged out. The next start then asks you to log in again.

## Skills

There's nothing to set up. The first time you run `claude`, the wrapper installs these into `sbx`, so every sandbox has them:

- **All of [Matt Pocock's skills](https://github.com/mattpocock/skills)** (`mattpocock/skills`), including drafts that the Claude plugin leaves out.
- **This repo's own skills:**

| Skill | What it does |
|---|---|
| `/clean-git` | Merges open PRs that are ready (not a draft, no conflicts, checks passing), then removes dead worktrees and merged branches. Keeps anything with unpushed or unmerged work and reports it. |
| `/clean-repo` | Tidies the files on disk: deletes leftover junk (OS and editor files, merge leftovers, logs, stale build output), untracks junk that was committed, and adds `.gitignore` patterns so it stays out. Never deletes anything it can't identify as junk, runs the repo's checks afterwards, and leaves the change uncommitted for you to review. |
| `/clean-docs` | Cleans AI leftovers out of the docs people read: the agent explaining its own choices, decision records and "alternatives considered" inside a guide, echoed prompts and notes-to-self. Decisions worth keeping move to `docs/adr/` or the agent docs (`CLAUDE.md`, `docs/agents/`); the rest is deleted. Claude can also run it on its own when a doc reads like an agent's notes. Leaves the change uncommitted for you to review. |
| `/create-human-guide` | For the `ready-for-human` issues: tasks Claude can't do for you, because they need your machine, a login, a secret, a browser or your decision. Turns them all into one step-by-step guide so you can clear them in one sitting: tasks in dependency order, copy-paste commands checked against the repo, where to run each one, how to confirm it worked, and how to close the issue. Writes `human-guide.md` and leaves it uncommitted. |
| `/land` | Commits the current work, opens a PR (or uses the one already open), waits for CI on that commit, then squash-merges and updates your local default branch. Stops without merging if a check fails. |
| `/update-readme` | Writes or refreshes the project's README as a GitHub/GitLab front page: a short pitch, a one-command install with a command that proves it works, runnable examples with their output, and links out to the docs for depth. Checks every command, link and example against the repo, recommends the images the page is missing (header, diagram, screenshots, icons) with a path, size and generation prompt for each, and leaves the change uncommitted for you to review. |

This happens silently. If an install fails, you'll see a message, and it's retried on the next run. Installed skills are refreshed at most once a day. A new skill in this repo is installed on the next run after a `git pull`. A skill added to `mattpocock/skills` after the first install isn't picked up by the refresh, so run `sbx skills add mattpocock/skills` to get it.

To remove one of the installed skills, run `sbx skills rm <name>`. It stays removed, because the wrapper installs each skill and skill repo only once. When a skill is deleted or renamed in this repo, the wrapper removes the old one for you on the next run.

To also copy in skills you already have locally (`~/.claude/skills`, `~/.agents/skills`, ...), run `sbx skills import`. Add `--dry-run` first to preview. List the installed skills with `sbx skills ls`.

## How it works

```mermaid
flowchart LR
    A[claude] --> B[Clean up stopped sandboxes<br>save their history]
    B --> C[Create sandbox<br>mount earlier sessions]
    C --> D[Prepare: restore history,<br>tools, defaults]
    D --> E[Claude runs]
    E -->|exit or Ctrl+C| F[Save history<br>delete sandbox]
    F -.->|next run| A
```

Each `claude` run:

1. **Cleans up** stopped sandboxes left from earlier runs (for example a window closed with the X button): saves their history, then deletes them. If the save fails, it warns you and keeps the sandbox to retry on the next run.
2. **Creates** a sandbox named `claude-<folder>-<hash>-<id>`. The hash of the full path keeps `D:\Dev\api` and `D:\Work\api` apart. The random id lets several windows share a folder.
   Then, at most once a day, it deletes every image no sandbox uses, running or stopped. `sbx` keeps each version of the Claude image it downloads and never deletes old ones, which can add up to tens of GB. The new sandbox's own image is in use by then, so it's kept.
3. **Prepares** the sandbox: copies in `sandbox/` and that folder's history, then runs `sandbox/setup.sh`. Setup restores the history, adds the sandbox's working rules to Claude's instructions, sets the git identity, makes git ignore the empty `shim-start.lock` that sbx leaves in each workspace, installs the `rm -r` guard hook, installs Chromium, ShellCheck, Python 3, PowerShell and prek, updates Claude Code and applies your defaults. If any of this fails, Claude isn't started and the message says why. Earlier sessions are mounted read-only when the sandbox is created.
4. **Starts Claude** in the sandbox, with your arguments and the permission mode from your defaults.
5. **On exit**, including Ctrl+C, has setup save the history inside the sandbox (`setup.sh --save`), copies it back out and deletes the sandbox. If the save fails, it warns you and stops the sandbox instead, so the next run can retry.

**History store:** `%LOCALAPPDATA%\agent-sandbox\history\` on Windows (shared by PowerShell and Git Bash), or `~/.local/share/agent-sandbox/history/` on Linux/macOS (under `$XDG_DATA_HOME` instead, if you set it). There's one folder per agent, then one per project (`claude/<folder>-<hash>/`), holding session files (`projects/`) and prompt history (`history.jsonl`). Delete a project's folder to forget its history. History saved by Claude-Sandbox under `claude-sandbox/history/` is moved here at the next start, and again whenever a window still running the old wrapper saves there; if a move fails, the warning gives the command to finish it by hand.

**Good to know:**
- Several windows on one folder never lose sessions, because session files have unique names. Only the up-arrow prompt history keeps whichever window closed last.
- Anything Claude installs inside the sandbox (apt packages, global npm/pip tools) is gone next run. Files in your project folder are kept.
- Sandboxes are microVMs, not Docker containers, so `docker ps` won't show them. Use `sbx ls`.

## Updating

- **Skills** update automatically: the wrapper runs `sbx skills update` in the background at most once a day. To update now: `sbx skills update`.
- **Claude Code** updates inside each sandbox before it starts, so a new session is already on the latest version. If the update fails, Claude starts on the image's version.
- **`sbx`:**
  - Windows: `winget upgrade Docker.sbx`
  - Ubuntu: `sudo apt update && sudo apt upgrade docker-sbx`
  - Debian, Fedora, RHEL, tarball: these installs have no repository to update from, so run the same [install command](docs/setup.md#2-install-sbx) again. It downloads the latest release.
  - macOS: `brew upgrade sbx`
- **These scripts:** run `git pull` in the folder you cloned. The next `claude` run uses the new versions (open a new terminal first, so the wrapper reloads).

## Limitations

- **Host `~/.claude` isn't used:** global settings, status line, plugins, MCP servers and memory stay on the host. Project-level config in the repo (`.claude/`, `CLAUDE.md`, `.mcp.json`) *is* used.
- **Separate history:** `--resume` doesn't mix host and sandboxed sessions, or sessions from different folders. Claude can still [read them](#earlier-sessions).
- **Pasting images** is off by default. Turn it on with `sbx settings set clipboard.imagePaste true`.
- **Linux only inside:** Windows tools (`powershell.exe`, host `.exe` files) aren't available. PowerShell 7 for Linux (`pwsh`) is.
- **Blocked traffic:** local-network UDP (mDNS/SSDP) and ICMP (`ping`).

## Contributing

| File | Purpose |
|---|---|
| `install.ps1`, `install.sh` | The install for Windows and for Ubuntu/Debian (see [Install](#install)) |
| `agent-sandbox.ps1` | PowerShell wrapper (Windows) |
| `agent-sandbox.sh` | bash/zsh wrapper (Linux, macOS, Git Bash) |
| `sandbox/` | Everything that runs inside the sandbox. The wrappers copy it into each new sandbox. |
| `sandbox/setup.sh` | Prepares each new sandbox: restores history, points Claude at earlier sessions, adds the sandbox's working rules to the agent's guidance file (`~/.claude/CLAUDE.md`, or `~/.config/opencode/AGENTS.md` for OpenCode) and moves the image's rarely needed guidance (network, git auth, workspace mode) to `sbx-reference.md` beside it behind a pointer list, sets the git identity and a global ignore for sbx's `shim-start.lock`, installs a hook that stops `rm -r` from deleting the project folder or a repo in it, installs Chromium, ShellCheck, Python 3, PowerShell and prek, updates Claude Code and applies defaults. The defaults are set here. On close (`--save`) it writes the history for the wrapper to copy out. |
| `sandbox/launch.sh` | Starts the agent in the sandbox with your arguments, once setup has prepared it |
| `sandbox/statusline.sh` | Status line (model, folder, branch, context %, tokens, rate limits), installed into each sandbox |
| `skills/` | Skills this repo adds to every sandbox, installed by the wrappers on the first run after each one appears |
| `tests/` | Tests for both wrappers, run against a fake `sbx` (needs Python 3): `tests/check.sh` runs ShellCheck and bats as CI does; `Invoke-Pester tests` (Pester 5) on Windows |
| `docs/sbx-cli.md` | Real `sbx` output the wrappers depend on, for working on them from inside a sandbox, where `sbx` isn't available |
| `docs/setup.md`, `docs/troubleshooting.md` | Setup by hand, requirements and uninstall; fixes for common problems and managing sandboxes by hand |
| `GLOSSARY.md` | The terms the code and docs use (project key, history store, sweep, ...) |
| `CODING_STANDARDS.md` | What a review checks beyond the linters: both wrappers changed together, real `sbx` behaviour, messages that show the wrapper's commit |
| `.githooks/` | Optional pre-commit lint, the same as CI's (ShellCheck is skipped where it isn't installed): `git config core.hooksPath .githooks` |

Keep these files and `skills/` together, as the clone leaves them: the wrappers look for the others next to themselves.

Run `tests/check.sh` before committing: it runs ShellCheck, the text checks and the bats tests, as CI does. PowerShell is tested only in CI. [CODING_STANDARDS.md](CODING_STANDARDS.md) lists what a review checks beyond the linters. Report bugs and requests in [GitHub Issues](https://github.com/mookeyj79/Claude-Sandbox/issues).

---

[Setup by hand](docs/setup.md) · [Troubleshooting](docs/troubleshooting.md) · [Network policy](NETWORK-POLICY.md) · [Glossary](GLOSSARY.md) · [`sbx` reference](docs/sbx-cli.md) · [Issues](https://github.com/mookeyj79/Claude-Sandbox/issues)

## License

[MIT](LICENSE)
