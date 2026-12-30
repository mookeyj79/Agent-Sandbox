# How it works

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="../.github/assets/run-cycle-dark.png">
  <img alt="Each run: 1 clean up leftovers, 2 create sandbox, 3 prepare history, tools and guidance, 4 agent runs, 5 save history and delete sandbox, then the next run starts again at 1" src="../.github/assets/run-cycle-light.png">
</picture>

Each run of an agent:

1. **Cleans up** stopped sandboxes left from earlier runs of any agent (for example a window closed with the X button): saves their history, then deletes them. If the save fails, it warns you and keeps the sandbox to retry on the next run.
2. **Creates** a sandbox for the agent, named `<agent>-<folder>-<hash>-<id>`, such as `claude-my-project-1a2b3c4d-x7k2`. The hash of the full path keeps `D:\Dev\api` and `D:\Work\api` apart; on Linux and macOS it's the path with symlinks resolved, so one folder reached through a symlink keeps one history. The random id lets several windows share a folder.
   Then it deletes every image no sandbox uses, running or stopped, except the newest image and template of each agent started in the last 7 days. `sbx` keeps each version of an agent's image it downloads and never deletes old ones, which can add up to tens of GB. If you go 7 days without starting an agent, starting another one deletes its images, so its next start downloads them again (5 minutes or more). The new sandbox's own image is in use by then, so it's kept. Windows starting at the same time don't get in each other's way.
3. **Prepares** the sandbox: copies in `sandbox/` and that folder's history for the agent (and, for Docker Agent and Kiro, sbx's skills), then runs `sandbox/setup.sh`. For every agent, setup sets the git identity, makes git ignore the empty `shim-start.lock` that sbx leaves in each workspace, installs the tooling (`sandbox/tools.sh`), and adds the sandbox's working rules and the earlier-sessions note to the agent's guidance file. For Claude it also restores the history, installs the `rm -r` guard hook, updates Claude Code and applies your defaults. For OpenCode it imports the saved sessions, updates OpenCode to the newest 2.x, adds your [Ollama](ollama.md) server's models when it finds one (as it does for Codex, Copilot and Docker Agent), installs the `rm -r` guard and plan-usage plugins and, in `auto` [approval mode](opencode.md#approval-mode), the approval plugin. If the files can't be copied in, or the history or Claude's settings can't be put in place, the agent isn't started and the message says why. A tool, update or plugin that fails to install only gives a warning. Earlier sessions are mounted read-only when the sandbox is created.
4. **Starts the agent** in the sandbox, with your arguments.
5. **On exit**, including Ctrl+C, has setup save the agent's history inside the sandbox (`setup.sh --save`), copies it back out and deletes the sandbox. If the save fails, it warns you and stops the sandbox instead, so the next run can retry.

## History store

`%LOCALAPPDATA%\agent-sandbox\history\` on Windows (shared by PowerShell and Git Bash), or `~/.local/share/agent-sandbox/history/` on Linux/macOS (under `$XDG_DATA_HOME` instead, if you set it). There's one folder per agent, then one per project (`claude/<folder>-<hash>/`). Claude's hold session files (`projects/`) and prompt history (`history.jsonl`); OpenCode's hold one exported file per session (`<session-id>.json`). Delete a project's folder to forget its history.

## Good to know

- Several windows on one folder never lose sessions, because session files have unique names. Only the up-arrow prompt history keeps whichever window closed last.
- Anything the agent installs inside the sandbox (apt packages, global npm/pip tools) is gone next run. Files in your project folder are kept.
- Sandboxes are microVMs, not Docker containers, so `docker ps` won't show them. Use `sbx ls`.

## Earlier sessions

Every agent can look things up in earlier chats, including ones from other projects and other agents. Each sandbox gets two read-only mounts, and `sandbox/setup.sh` adds a note to the agent's guidance file (such as `~/.claude/CLAUDE.md` or `~/.config/opencode/AGENTS.md`; Cursor has none, so it gets no note) saying where they are:

| Path in the sandbox | Contents |
|---|---|
| `/agent-sandbox-history` | The history store: sessions run in sandboxes, for every agent and project (`claude/<project>/`, `opencode/<project>/`) |
| `/claude-history-host` | The host's `~/.claude/projects`: Claude sessions run directly on the host (mounted only if the folder exists) |

Ask naturally, such as "check how we fixed this in the blog project". Other limits:

- **Reading, not resuming:** `--resume` still only finds the current folder's sessions, so run it from the project the session belongs to.
- **Open windows:** a sandbox's sessions reach the store when it exits, so a chat in a window that's still open isn't visible yet.
- **Privacy:** transcripts hold everything from those sessions, including file contents, command output and anything you pasted, so any sandboxed agent can read all of it. To keep them out, set `AGENT_SANDBOX_SHARE_HISTORY` to `0`. Sessions from the current folder are still restored, because `--resume` needs them.

## Skills

The first run of an agent installs the skills into `sbx` if the install couldn't. If that fails, you'll see a message, and it's retried on the next run. If `sbx` has lost all its skills (say, after reinstalling it), the next run installs them again. Installed skills are refreshed at most once a day, which also installs skills added to `mookeyj79/Skills`. A skill added to `mattpocock/skills` after the first install isn't picked up by the refresh, so run `sbx skills add mattpocock/skills` to get it.

To remove one of the installed skills, run `sbx skills rm <name>`. One from `mattpocock/skills` stays removed, because the wrapper installs that repo only once. One from `mookeyj79/Skills` comes back with the next daily refresh, which also overwrites a skill of your own with the same name. A skill deleted or renamed in `mookeyj79/Skills` stays installed until you remove it.

To also copy in skills you already have locally (`~/.claude/skills`, `~/.agents/skills`, ...), run `sbx skills import`. Add `--dry-run` first to preview. List the installed skills with `sbx skills ls`.

## Updating

- **Skills** update automatically: the wrapper runs `sbx skills update` in the background at most once a day. To update now: `sbx skills update`.
- **Claude Code** updates inside each sandbox before it starts, so a new session is already on the latest version. The start that finds a new version downloads it, then rebuilds the agent's template with it in the background (at most once a day), so later starts don't download it again. OpenCode works the same way. If the update fails, Claude starts on the image's version.
- **OpenCode** updates inside each sandbox before it starts, to the newest 2.x (never to a new major version). If the update fails, OpenCode starts on the image's version.
- **`sbx`:**
  - Windows: `winget upgrade Docker.sbx`
  - Ubuntu: `sudo apt update && sudo apt upgrade docker-sbx`
  - Debian, Fedora, RHEL, tarball: these installs have no repository to update from, so run the same [install command](setup.md#2-install-sbx) again. It downloads the latest release.
  - macOS: `brew upgrade sbx`
- **These scripts** update themselves. Once a day, the first `<id>`, `<id>-local` or `agent-sandbox` command checks GitHub. If there's something new, it fast-forwards the folder you cloned, prints `[*] Updated Agent-Sandbox <old> -> <new>`, and runs the command on the new version. It updates only a clone on its default branch (`main`) with no changes or commits of your own. With changes or commits, it says so and leaves the clone alone. On any other branch it does nothing. If GitHub can't be reached, it warns once and tries again the next day. To update now: `git pull` in the folder you cloned, or [Nowhere](https://github.com/mookeyj79/Nowhere)'s `update-system`, which the install adds Agent-Sandbox to when it finds Nowhere. Terminals that are already open load the new version at their next command. To turn it off: `AGENT_SANDBOX_NO_UPDATE=1`.
