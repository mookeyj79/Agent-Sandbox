<picture>
  <source media="(prefers-color-scheme: dark)" srcset=".github/assets/header-dark.png">
  <img alt="Agent Sandbox: your agent runs in a fresh sandbox, not on your machine" src=".github/assets/header-light.png">
</picture>

**Type `claude`, `opencode` or another agent's command as usual: the agent runs in a fresh Docker Sandbox, not on your machine.**

[Install](#-install) ·
[Agents](#-agents) ·
[Settings](#-settings) ·
[Setup by hand](docs/setup.md) ·
[How it works](docs/how-it-works.md) ·
[Troubleshooting](docs/troubleshooting.md) ·
[Network policy](NETWORK-POLICY.md) ·
[License](LICENSE)

[![Lint](https://github.com/mookeyj79/Agent-Sandbox/actions/workflows/lint.yml/badge.svg)](https://github.com/mookeyj79/Agent-Sandbox/actions/workflows/lint.yml)
[![Test](https://github.com/mookeyj79/Agent-Sandbox/actions/workflows/test.yml/badge.svg)](https://github.com/mookeyj79/Agent-Sandbox/actions/workflows/test.yml)
[![License: MIT](https://img.shields.io/badge/license-MIT-blue.svg)](LICENSE)

Coding agents install packages, run scripts and start processes as they work. Agent Sandbox gives every run of an agent its own [Docker Sandbox](https://docs.docker.com/ai/sandboxes/) (`sbx`), a microVM that's deleted when the agent exits. Your project folder is mounted in, the same skills, tools and working rules are there every time, and nothing the agent installs touches your machine. It runs [Claude Code](https://claude.com/claude-code), [OpenCode](https://opencode.ai), Codex, GitHub Copilot CLI, Cursor CLI, Devin, Docker Agent, Droid and Kiro CLI; you choose which at install.

It works the same from PowerShell on Windows and from bash or zsh on Linux and macOS.

## <img src=".github/assets/icon-install.png" width="40" alt=""> Install

You need Windows 11 with Windows Hypervisor Platform turned on, or Linux with KVM. See [Requirements](docs/setup.md#1-requirements) to check.

**Windows** (Windows PowerShell 5.1 or PowerShell 7):

```powershell
& ([scriptblock]::Create((irm https://raw.githubusercontent.com/mookeyj79/Agent-Sandbox/main/install.ps1)))
```

**Ubuntu 24.04+ or Debian 13+**, or a distro built on them such as Linux Mint 22+:

```bash
curl -fsSL https://raw.githubusercontent.com/mookeyj79/Agent-Sandbox/main/install.sh | bash
```

The install does every step in [Setup](docs/setup.md) for you:

- First it asks which [agents](#-agents) you want, from a numbered list; agents it finds on your machine are ticked, and Claude is ticked on a first install. Enter keeps the ticked ones. Your choice is saved as `AGENT_SANDBOX_AGENTS` in your shell profile. When you choose both `claude` and `opencode`, it also asks whether OpenCode should use your Claude subscription (see [Claude subscription in OpenCode](docs/opencode.md#claude-subscription); `--opencode-claude-subscription` or `--no-opencode-claude-subscription` answer it without asking, `-OpenCodeClaudeSubscription` or `-NoOpenCodeClaudeSubscription` in PowerShell).
- It installs sbx, Git and the GitHub CLI (with winget, or apt), and PowerShell 7 on Windows. On Linux it adds you to the `kvm` group.
- It signs you in to GitHub and Docker, each in your browser, and sets the network policy and GitHub access for sandboxes. It doesn't sign you in to any agent: see [Signing in](#signing-in).
- It turns on three `sbx` settings for every sandbox on your machine: copying text to your clipboard, pasting images from it, and Claude's `/remote-control`. With them on, anything running in a sandbox can write text to your clipboard and read images from it. To leave the settings as they are, pass `--no-sbx-settings` (`-NoSbxSettings` in PowerShell), on re-runs too. Turn one off with `sbx settings set <name> false`: `clipboard.textCopy`, `clipboard.imagePaste` or `claude.remoteControl`.
- It installs the [skills](#-skills) every sandbox gets.
- It clones this repo to `~/.agent-sandbox` and loads the wrapper from there in every new terminal. Set `AGENT_SANDBOX_DIR` to put the clone elsewhere. Running the install from a clone you already have doesn't make that clone the install: set `AGENT_SANDBOX_DIR` to it if that's what you want. A re-run keeps the clone your terminals already load, as long as it's still there.

To choose the agents without being asked, pass them, separated by commas:

```powershell
& ([scriptblock]::Create((irm https://raw.githubusercontent.com/mookeyj79/Agent-Sandbox/main/install.ps1))) -Agents claude,opencode
```

```bash
curl -fsSL https://raw.githubusercontent.com/mookeyj79/Agent-Sandbox/main/install.sh | bash -s -- --agents claude,opencode
```

The list replaces your current choice. With no terminal to ask in and no list, the install keeps your current choice (Claude on a first install).

It's safe to run again: anything already done is left alone, and the agent list starts from your current choice. If you use [Nowhere](https://github.com/mookeyj79/Nowhere), the wrapper is loaded from Nowhere's local override, `goto as` takes you to the clone, and `update-system` updates Agent-Sandbox too. Anything the install couldn't do, such as a sign-in with no terminal to ask in, is listed at the end, under `Left to do:`, with the command to run.

The install prints one line for each thing it does and [logs](docs/troubleshooting.md#logs) the rest. To see everything on screen, pass `--debug` (`-Debug` in PowerShell).

On Fedora, RHEL, macOS or another distro, or to do it by hand, follow [Setup by hand](docs/setup.md#by-hand).

### Try it

In a new terminal (on Windows, PowerShell 7: `pwsh`):

```text
cd <some project>
claude          # first run downloads the sandbox image (~430 MB)
/login          # inside Claude, once. Later sandboxes start signed in.
```

<img alt="Claude Code open in the sandbox on Opus 5.5 with auto mode on" src=".github/assets/try-it-claude.png">

The launch prints `[*] Starting claude-<folder>-<hash>-<id>...`. Inside Claude, check where you are:

```text
! echo $SANDBOX_NAME
claude-my-project-1a2b3c4d-x7k2
```

Outside a sandbox that prints nothing. OpenCode works the same way: run `opencode`, and its sandbox is named `opencode-<folder>-<hash>-<id>`. More ways to tell:

| Check | Sandboxed | Not sandboxed |
|---|---|---|
| `Get-Command claude` (PowerShell) / `type claude` (bash) | `Function` / `claude is a function` | `Application` / a file path |
| On launch | `[*] Starting claude-<folder>-<hash>-<id>...` | nothing |
| `! echo $SANDBOX_NAME` inside Claude | `claude-my-project-1a2b3c4d-x7k2` | empty |
| `! whoami` inside Claude | `agent` | your username |
| `sbx ls` in another terminal | sandbox listed as `● running` | nothing |

## <img src=".github/assets/icon-agents.png" width="40" alt=""> Agents

| Agent | Id | Runs as | What it keeps between sandboxes |
|---|---|---|---|
| [Claude Code](https://claude.com/claude-code) | `claude` | `claude`, with your [defaults](#-settings) | Sessions and prompt history, so `--resume` works |
| [OpenCode](https://opencode.ai) | `opencode` | `opencode`, with a model [judging each action](docs/opencode.md#approval-mode) | Sessions, so `opencode -c` works |
| Codex | `codex` | `codex`, without approval prompts (set in the sbx kit's config) | Nothing: each sandbox starts with no sessions |
| GitHub Copilot CLI | `copilot` | `copilot --yolo` | Nothing |
| Cursor CLI | `cursor` | `cursor-agent --yolo` | Nothing |
| Devin | `devin` | `devin --permission-mode dangerous --respect-workspace-trust=false` | Nothing |
| Docker Agent | `docker-agent` | `docker-agent run --yolo` | Nothing |
| Droid | `droid` | `droid --auto high` | Nothing |
| Kiro CLI | `kiro` | `kiro-cli chat --trust-all-tools` | Nothing, not even the sign-in |

Every agent gets the same sandbox: the same [skills](#-skills), the same [tools](#-what-you-get) (Chromium, Node.js, Bun, Python 3, PowerShell, linters and test runners), the sandbox's working rules in its own guidance file, and read-only access to [earlier sessions](#earlier-sessions). Cursor has no guidance file to put the rules in. sbx doesn't give Docker Agent and Kiro the skills, so the wrapper copies them in at each start.

`cursor` and `kiro` are the Cursor and Kiro IDE launchers on your machine, so they're left alone: run those agents with `agent-sandbox --agent cursor` or `--agent kiro`, or `cursor-local` / `kiro-local` on the host. `cursor-local` runs `cursor-agent`, or `agent` if that's what you have, and `docker-agent-local` falls back to `docker agent` when Docker's Docker Agent plugin is installed.

### Signing in

The install signs you in to no agent. Each agent signs in once, and sbx keeps the sign-in for every later sandbox:

| Agent | How it signs in |
|---|---|
| Claude Code | Run `/login` inside Claude in the first sandbox. To use an API key instead, run `sbx secret set anthropic` on the host. |
| OpenCode | On the host, before the first `opencode` run: `sbx secret set openai --oauth` to sign in with ChatGPT, or `sbx secret set openai` for an OpenAI API key. Other providers need an API key stored the same way (`sbx secret set anthropic`, `google`, `groq`, `openrouter`, `xai`); a Claude subscription works only [through `claude-agent`](docs/opencode.md#claude-subscription). Without any, OpenCode starts on its free `opencode/*` models. |
| Codex | On the host: `sbx secret set openai --oauth` for a ChatGPT plan, or `sbx secret set openai` for an API key. |
| Copilot | It uses the GitHub sign-in the install stored. Your GitHub account needs Copilot access. |
| Cursor | On the host: `sbx secret set cursor` with a Cursor API key, or sign in when Cursor asks in the first sandbox. |
| Devin | Sign in when Devin asks in the first sandbox, by opening the URL it prints. Later sandboxes fail to sign in, because of [a bug in `sbx`](https://github.com/mookeyj79/Agent-Sandbox/issues/126). As a workaround, run `sbx secret rm devin` on the host and sign in again, each time it fails. |
| Docker Agent | On the host, an API key for the model provider, such as `sbx secret set anthropic` or `sbx secret set openai`. A Claude subscription doesn't work. |
| Droid | On the host: `sbx secret set droid` with a Factory API key, or sign in when Droid asks in the first sandbox. |
| Kiro | A device sign-in inside the sandbox (`kiro-cli login`). sbx keeps no Kiro sign-in, and the sandbox is deleted on exit, so expect to sign in at every start. |

The Cursor, Devin, Docker Agent, Droid and Kiro sign-ins haven't been tried on a real install yet. If one doesn't work as described, please [open an issue](https://github.com/mookeyj79/Agent-Sandbox/issues).

### Choosing agents

Each **chosen agent** gets two commands, `<id>` and `<id>-local`. Any agent, chosen or not, also runs with `agent-sandbox --agent <id>`. An agent you don't choose keeps its plain command, so `opencode` still runs the OpenCode on your machine until you choose it.

To change your choice, run the install again, or edit `AGENT_SANDBOX_AGENTS` in your shell profile and open a new terminal. If you set up by hand, set it yourself; unset means `claude`:

```powershell
$env:AGENT_SANDBOX_AGENTS = 'claude,opencode'    # bash: export AGENT_SANDBOX_AGENTS=claude,opencode
```

Removing an agent only removes its commands in new terminals. Its saved history and any sandboxes it left are kept.

## <img src=".github/assets/icon-what-you-get.png" width="40" alt=""> What you get

- **Same commands:** `claude`, `claude --resume`, `claude -c`, `claude "fix the bug"`, `opencode`, `opencode run "fix the bug"`, ...
- **Host agents still there:** `claude-local` and `opencode-local` run the agent installed on your machine, with the same arguments.
- **A fresh sandbox every run,** deleted when the agent exits. Packages, binaries and stray processes never touch your machine.
- **History is kept:** sessions are saved on your machine and restored into the next sandbox, so `claude --resume` and `opencode -c` work.
- **Old chats are searchable:** any agent can read earlier sessions from your other projects and from host Claude, read-only.
- **Any number of windows,** with the same agent or different ones, in the same folder or different ones. Each gets its own sandbox.
- **Your Claude defaults:** Opus, medium effort, auto permission mode.
- **An auto approval mode for OpenCode:** a model judges each action, so routine work runs, risky actions ask you first and destructive ones are refused.
- **A guard on `rm -r`:** a hook in Claude, and a plugin in OpenCode, stops the agent from recursively deleting the project folder, a folder at its top, or a git repo inside it.
- **Plan usage in view:** Claude's status line and OpenCode's prompt footer show how much of your plan's 5-hour and weekly windows is used and when each resets (`5h 42% (1h20m) 7d 18% (3d4h)`). It's hidden for API keys and models with no plan.
- **Commits as your GitHub noreply address**, so a push is never rejected for publishing a private email. Setup reads the account with `gh api user` and leaves an identity you already set.
- **Common tools installed** before the agent starts: Chromium, Node.js with npm, Bun, Python 3, PowerShell with Pester and PSScriptAnalyzer, bats, ShellCheck, gitleaks, ffmpeg, [resvg](https://github.com/linebender/resvg) and [prek](https://github.com/j178/prek). The first start of each agent installs them (about a minute and a half); later starts reuse a saved template.
- **Skills installed for you:** [Matt Pocock's and my own](#-skills), in every agent.

## <img src=".github/assets/icon-usage.png" width="40" alt=""> Usage

| Command | What happens |
|---|---|
| `<id>`, such as `claude` or `opencode` | Fresh sandbox for this folder, history restored, the agent starts. Deleted on exit. Defined for each chosen agent. |
| `claude --resume` / `claude -c` | Resume an earlier Claude session from this folder. |
| `opencode -c` | Continue the newest OpenCode session from this folder. |
| `claude "do X"` | Start with a prompt. Every argument goes to the agent unchanged. |
| `agent-sandbox --agent <id> ...` | The same as `<id> ...`, for scripts, and for any agent, chosen or not: every argument after the agent id goes to the agent unchanged. Without `--agent` it lists the agents, with the chosen ones marked. |
| `agent-sandbox --allow-all-network [sandbox]` | Approve every blocked network request waiting now, in all sandboxes or only the named one (`sbx ls` shows names). Run it in a second terminal, then have the agent retry. Each approval stays for that site and sandbox; new sites still ask, unless you [allow them all](#network-access). |
| `opencode-claude-login [sandbox]` | Log Claude in for the OpenCode session that's running. Only there with the [Claude subscription](docs/opencode.md#claude-subscription) setting on. |
| `opencode-remote-control [sandbox]` | Open the OpenCode session that's running on another device, in its browser. `--stop` ends it. Only there when OpenCode is a chosen agent. See [Remote control](docs/opencode.md#remote-control). |
| `<id>-local ...` | Run the agent installed on the host, with the same arguments. An error if it isn't installed there. Defined for each chosen agent. |
| `claude.exe ...` (PowerShell) / `command claude ...` (bash) | The same, without the wrapper. |
| `$env:AGENT_SANDBOX_NO_SANDBOX='1'` / `export AGENT_SANDBOX_NO_SANDBOX=1` | Make every `<id>` command use the host for the rest of this shell session. |

## <img src=".github/assets/icon-settings.png" width="40" alt=""> Settings

Set these in your profile (bash: `export NAME=value`), then open a new terminal. The install writes `AGENT_SANDBOX_AGENTS` for you.

| Setting | Default | What it does |
|---|---|---|
| `AGENT_SANDBOX_AGENTS` | `claude` | The [chosen agents](#choosing-agents), separated by commas. |
| `AGENT_SANDBOX_SHARE_HISTORY` | `1` | `0` keeps [earlier sessions](#earlier-sessions) out of every agent's sandbox. |
| `AGENT_SANDBOX_CPUS` | `4` | CPUs each new sandbox gets, at most the host's. `unset` leaves it to sbx, which gives every host CPU. |
| `AGENT_SANDBOX_MEMORY` | `4g` | Memory each new sandbox gets, like `6g` or `6144m`. `unset` leaves it to sbx, which gives half the host's RAM. Keep all the sandboxes you run at once, plus any local model, inside the host's RAM. |
| `AGENT_SANDBOX_CLAUDE_MODEL` | `opus` | Claude's model: any model alias or ID. |
| `AGENT_SANDBOX_CLAUDE_EFFORT` | `medium` | Claude's effort: `low`, `medium`, `high`, ... |
| `AGENT_SANDBOX_CLAUDE_PERMISSION_MODE` | `auto` | Claude's permission mode: `auto`, `bypassPermissions`, `default`, `acceptEdits` or `plan`. |
| `AGENT_SANDBOX_OPENCODE_PERMISSION_MODE` | `auto` | OpenCode's [approval mode](docs/opencode.md#approval-mode): `auto` or `allow`. |
| `AGENT_SANDBOX_OPENCODE_MODEL` | picked | OpenCode's [default model](docs/opencode.md#model-and-providers), as `provider/model`. |
| `AGENT_SANDBOX_OLLAMA` | detect `localhost:11434` | OpenCode, Codex, Copilot and Docker Agent: an [Ollama](docs/ollama.md) server's `host:port` whose models the agent can use. `unset` turns Ollama off. |
| `AGENT_SANDBOX_OLLAMA_CONTEXT` | unset | OpenCode only: the [context](docs/ollama.md#context) your Ollama server gives its models, in tokens, like `32768`. |
| `AGENT_SANDBOX_OPENCODE_CLAUDE_SUBSCRIPTION` | unset | OpenCode only: `1` runs OpenCode on your [Claude subscription](docs/opencode.md#claude-subscription). |
| `AGENT_SANDBOX_NO_SANDBOX` | unset | `1` makes every `<id>` command run the host agent instead. |
| `AGENT_SANDBOX_NO_UPDATE` | unset | `1` stops the wrapper [updating itself](#-updating). |
| `AGENT_SANDBOX_DEBUG` | unset | `1` shows on screen what a launch otherwise only [logs](docs/troubleshooting.md#logs). |
| `AGENT_SANDBOX_DIR` | `~/.agent-sandbox` | Install only: where to clone this repo. Unset, a re-run keeps the clone already loaded. |
| `AGENT_SANDBOX_REPO` | `https://github.com/mookeyj79/Agent-Sandbox.git` | Install only: the repo to clone. |

### Claude's defaults

New Claude sandboxes start with **Opus, medium effort, auto mode**, and compact the conversation only as it nears the full 1M-token window, not at Claude Code's default of about 400k. `/autocompact` changes that for a session. A flag overrides these for one run (`claude --model sonnet`), and so do in-session changes (`/model`, Shift+Tab). Claude Code's experimental Code Mode is also on (`CLAUDE_CODE_EXPERIMENTAL_CODE_MODE=1` in the sandbox's user settings). To change the defaults:

```powershell
$env:AGENT_SANDBOX_CLAUDE_MODEL           = 'opus'      # any model alias or ID
$env:AGENT_SANDBOX_CLAUDE_EFFORT          = 'medium'    # low | medium | high | ...
$env:AGENT_SANDBOX_CLAUDE_PERMISSION_MODE = 'auto'      # auto | bypassPermissions | default | acceptEdits | plan
```

`unset` keeps the sandbox's own default (bash also accepts an empty string). For the permission mode, that default is `bypassPermissions`. The defaults themselves are at the top of `sandbox/setup.sh`.

**Why auto and not bypass?** The sandbox protects your machine, but your project folder is mounted read-write and GitHub is reachable. Auto mode runs routine work without prompts and still blocks risky actions like deleting the project or force-pushing. Choose `bypassPermissions` only if your work is always committed and pushed.

### Network access

By default a sandbox reaches only a standard list of sites (AI APIs, package managers, code hosts), and any other site waits for your approval. `agent-sandbox --allow-all-network` approves what's waiting now.

To allow every public site without asking, run this on your host. It's optional, and the install doesn't do it:

```bash
sbx policy allow network "**"
```

It applies to every sandbox, including new ones. With it on, an agent misled by a malicious page could send your project's files to any site. Add the deny rules in [`NETWORK-POLICY.md`](NETWORK-POLICY.md#3-apply-the-rules) as well, to keep sandboxes off the rest of your local network. UDP needs two more settings: see [Allow UDP too](NETWORK-POLICY.md#allow-udp-too). To go back to approving sites:

```bash
sbx policy rm network --resource "**"
```

### Earlier sessions

Every agent can read earlier chats, read-only, including ones from your other projects, other agents and Claude on your machine. Ask naturally, such as "check how we fixed this in the blog project". Transcripts hold everything from those sessions, including file contents and anything you pasted; set `AGENT_SANDBOX_SHARE_HISTORY` to `0` to keep them out. See [where they are and their limits](docs/how-it-works.md#earlier-sessions).

### OpenCode and Ollama

- [OpenCode](docs/opencode.md): its approval mode, which providers and default model it gets, and running it on your Claude subscription.
- [Ollama](docs/ollama.md): using local models from OpenCode, Codex, Copilot and Docker Agent, the network rule they need, and server settings that suit a coding agent.

## <img src=".github/assets/icon-skills.png" width="40" alt=""> Skills

Every sandbox gets these, whichever agent it runs. There's nothing to set up, and they're refreshed at most once a day:

- **All of [Matt Pocock's skills](https://github.com/mattpocock/skills)**, including drafts that the Claude plugin leaves out.
- **[My own skills](https://github.com/mookeyj79/Skills)**, which land a change and tidy git, files and docs. That repo describes each one.

List them with `sbx skills ls`. To copy in skills you already have on your machine, run `sbx skills import` (`--dry-run` previews it). See [removing and updating skills](docs/how-it-works.md#skills).

## <img src=".github/assets/icon-how-it-works.png" width="40" alt=""> How it works

<picture>
  <source media="(prefers-color-scheme: dark)" srcset=".github/assets/run-cycle-dark.png">
  <img alt="Each run: 1 clean up leftovers, 2 create sandbox, 3 prepare history, tools and guidance, 4 agent runs, 5 save history and delete sandbox, then the next run starts again at 1" src=".github/assets/run-cycle-light.png">
</picture>

Each run cleans up what earlier runs left, creates a sandbox for the folder, restores its history, starts the agent, then saves the history and deletes the sandbox. If the save fails, the sandbox is kept and the next run retries.

History is kept on your machine, in `%LOCALAPPDATA%\agent-sandbox\history\` on Windows or `~/.local/share/agent-sandbox/history/` on Linux and macOS. [How it works](docs/how-it-works.md) has each step, the store's layout and how disk space is reclaimed.

## <img src=".github/assets/icon-updating.png" width="40" alt=""> Updating

The wrapper, the skills, Claude Code and OpenCode [update themselves](docs/how-it-works.md#updating). Update `sbx` yourself:

- Windows: `winget upgrade Docker.sbx`
- Ubuntu: `sudo apt update && sudo apt upgrade docker-sbx`
- macOS: `brew upgrade sbx`
- Debian, Fedora, RHEL, tarball: run the same [install command](docs/setup.md#2-install-sbx) again.

## <img src=".github/assets/icon-limitations.png" width="40" alt=""> Limitations

- **Host agent config isn't used:** your host's `~/.claude` (global settings, status line, plugins, MCP servers, memory) and OpenCode config stay on the host. Project-level config in the repo (`.claude/`, `CLAUDE.md`, `AGENTS.md`, `.mcp.json`) *is* used.
- **Separate history:** `--resume` doesn't mix host and sandboxed sessions, or sessions from different folders. Agents can still [read them](#earlier-sessions).
- **Clipboard:** copying text out and pasting images in work only with `clipboard.textCopy` and `clipboard.imagePaste` on. The install turns them on; by hand, run `sbx settings set <name> true`. Text pastes in through your terminal (Ctrl+Shift+V on Linux), not the agent's own paste key.
- **Linux only inside:** Windows tools (`powershell.exe`, host `.exe` files) aren't available. PowerShell 7 for Linux (`pwsh`) is.
- **Blocked traffic:** local-network UDP (mDNS/SSDP) and ICMP (`ping`).

## <img src=".github/assets/icon-contributing.png" width="40" alt=""> Contributing

Report bugs and requests in [GitHub Issues](https://github.com/mookeyj79/Agent-Sandbox/issues). [CONTRIBUTING.md](CONTRIBUTING.md) says what each file is for and how to run the checks.

<picture>
  <source media="(prefers-color-scheme: dark)" srcset=".github/assets/divider-dark.png">
  <img alt="" src=".github/assets/divider-light.png">
</picture>

[Setup by hand](docs/setup.md) · [Troubleshooting](docs/troubleshooting.md) · [Network policy](NETWORK-POLICY.md) · [Issues](https://github.com/mookeyj79/Agent-Sandbox/issues)

## License

[MIT](LICENSE)
