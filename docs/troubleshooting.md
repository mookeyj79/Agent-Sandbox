# Troubleshooting

| Problem | Fix |
|---|---|
| `sbx: command not found` after installing | Close **all** terminal windows and open a new one. With the Linux tarball, check that `~/.docker/sbx/bin` is on your `PATH`. |
| Linux: sandbox won't start, with an error about `/dev/kvm` or permission denied | Check [KVM](setup.md#1-requirements): `/dev/kvm` must exist, and `id -nG` must list `kvm`. After `usermod -aG kvm`, log out and back in. |
| Ubuntu/Debian: `gh` fails with API errors | It's the distro's `gh` 2.45/2.46. Install it from GitHub's repository, as in [By hand](setup.md#by-hand); the install does this for you. |
| A fix you pulled doesn't seem to apply | Each launch in the [log](#logs) starts with the wrapper's commit, as in `agent-sandbox (3fd4520): --agent claude`. If that commit is old, run `git pull` in the folder you cloned; the next command loads the new version, in terminals that are already open too. A terminal still on a version from before December 24, 2026 has to be reopened once. |
| `claude` or `opencode` starts the agent on your machine | The wrapper isn't loaded, or that agent isn't chosen: `Get-Command <id>` shows `Application`, or `type <id>` shows a file path. Check the profile line, including the leading `. ` (PowerShell), or the `source` line in `~/.bashrc` / `~/.zshrc`, and that `AGENT_SANDBOX_AGENTS` lists the agent (unset means `claude` only). Then open a new terminal. `agent-sandbox --agent <id>` runs any agent in a sandbox, chosen or not. |
| `claude-local` or `opencode-local` isn't recognized | The wrapper isn't loaded, or that agent isn't chosen: `AGENT_SANDBOX_AGENTS` must list it (unset means `claude` only). Then open a new terminal. |
| `opencode-local` says OpenCode isn't installed on this machine | `<id>-local` runs the agent installed on the host, and there's none on your `PATH`. Check with `Get-Command <id> -All` (PowerShell) or `type -a <id>` (bash): there should be an `Application` row or a file path besides the function. If not, install the agent on the host (Claude Code on Windows: `winget install Anthropic.ClaudeCode`). Run `<id>` to use it in a sandbox instead. |
| `Your Docker sign-in is missing or has expired`, or `error: not signed in to Docker` | `sbx logout`, then `sbx login`. `sbx login` alone, and `sbx diagnose`, can say you're signed in when the saved sign-in has expired ([sbx #958](https://github.com/docker/sbx-releases/issues/958)), and `sbx daemon restart` doesn't help then. Signing out stops any sandboxes that are open. |
| OpenCode starts signed out | On the host, run `sbx secret set openai --oauth` (ChatGPT) or `sbx secret set openai` (API key), then start `opencode` again. See [Signing in](../README.md#signing-in). |
| `GitHub rejected this sandbox's token`, or `git push` fails: `could not read Username` | On the host, check `gh auth status` (run `gh auth login` if it's signed out), then `sbx secret set github --command 'gh auth token' -f`. Exit the agent and start it again. `sbx secret ls` must list a `github` secret: without one, the sandbox's `GH_TOKEN` is only a placeholder, which GitHub rejects. Your own git name and email don't reach a sandbox, so setting them on the host doesn't help. |
| Requests to a site fail or hang | `sbx policy approval ls`, then `agent-sandbox --allow-all-network` to approve what it lists, or `sbx policy allow network <host>`. Then retry the request. |
| Copying from the agent says it worked, but nothing is on your clipboard | `sbx settings set clipboard.textCopy true`. In a Linux terminal, paste text with Ctrl+Shift+V. |
| Ctrl-z does nothing in an agent | That's on purpose: in a sandbox, a suspended agent has no shell to bring it back with `fg`. |
| Ctrl-z hung an agent started with an older version | In another terminal: `sbx exec <name> pkill -CONT -x claude` (`sbx ls` lists the names; for another agent, use its command instead of `claude`). |
| "not a tty" errors in Git Bash | Use Git Bash inside Windows Terminal, not the old mintty window. |
| `Couldn't mount earlier sessions` on startup | `sbx` rejected the read-only mounts, so the agent started without them and the rest works as normal. The message includes the reason. These mounts need `sbx` 0.51.0 or newer, so check `sbx version` first and [upgrade](../README.md#-updating) if it's older. |
| `Couldn't save history from <name>` | The sandbox was kept so its sessions aren't lost, and each run of an agent retries the save. If it keeps failing and you don't need those sessions, run `sbx rm --force <name>`. |
| `Couldn't remove image <id>` | The agent still starts. Run the command printed in the message; `sbx df --verbose` shows what's installed. |
| `sbx` uses a lot of disk space | Look in `%LOCALAPPDATA%\DockerSandboxes\sandboxes\state\sandboxd` (Windows). The wrapper deletes unused images at every start, keeping only the newest image and current template (`agent-sandbox-<agent>`, about 1.5 GB each) of each agent started in the last 7 days. `sbx df --verbose` lists images, and `sbx template rm <image id>` deletes one that has 0 containers. Each open sandbox's disk files show as 30 GB in Explorer but are sparse: check "Size on disk" or WizTree's Allocated column. They are deleted when the sandbox closes. |
| `Couldn't install skill <name>, will retry next run` | The agent still starts without that skill, and the next run tries again. To install it now, run the `sbx skills add ...` command printed in the message. If it keeps failing, check `sbx login` and that GitHub is reachable. |
| `Couldn't build <id>'s template` or `Couldn't rebuild <id>'s template` | The agent still works: without a template its tooling is installed at every start, which is slower, and with an earlier one nothing changes. The message says which step or tools failed. When it was the tooling, the full output is in `templates/<id>.failed.log` in `~/.local/share/agent-sandbox/` (Windows: `%LOCALAPPDATA%\agent-sandbox\`). |
| `--resume` (or `opencode -c`) shows no sessions | Check that the history store has a folder for this project (`claude/<folder>-<hash>/`, or `opencode/<folder>-<hash>/`) and that the `sandbox/` folder is next to the wrapper. |
| `Setting up <name> failed` or `Couldn't copy setup files` | The agent wasn't started, because the sandbox wasn't fully prepared. The lines around the message, and the [log](#logs), say what failed. Run it again; if it keeps failing, check that `sandbox/` is next to the wrapper (`git pull` brings it back). |
| Anything else | `sbx diagnose`. As a last resort, `sbx reset` deletes all sandboxes **and your stored login**. Saved history isn't affected. |

## Logs

A launch shows little on screen: that it starts, anything slow or wrong, and that it saves the history. The rest is in a log only you can read:

| | Linux, macOS, Git Bash | Windows |
|---|---|---|
| Launches | `~/.local/state/agent-sandbox/launch.log` | `%LOCALAPPDATA%\agent-sandbox\launch.log` |
| The install | `~/.local/state/agent-sandbox/install.log` | `%LOCALAPPDATA%\agent-sandbox\install.log` |

A line starts with `[*]` for progress, `[!]` for something worth knowing, `[X]` for a failure, or `[D]` for a detail that isn't on screen. When something fails, the last lines of its output and the log's path are often on screen too. The install always ends with the path. Each log becomes `.1` at 5 MB, and the last five are kept. To see everything on screen, set `AGENT_SANDBOX_DEBUG=1` for a launch (`$env:AGENT_SANDBOX_DEBUG = '1'` in PowerShell), or pass `--debug` (`-Debug`) to the install. The install's log names the agents you chose, but holds no password and nothing from the sign-ins.

## Managing sandboxes

Normally there's nothing to manage. If something gets stuck:

```
sbx ls                       # list sandboxes (normally only the ones open right now)
sbx exec -it <name> bash     # shell into a running sandbox
sbx stop <name>              # stop it; the next run of any agent saves its history and removes it
sbx rm --force <name>        # delete immediately (history is NOT saved)
```

The cleanup step leaves **running** sandboxes alone, since they may belong to another open window. A sandbox can stay running after its window closes if an agent's background session is still alive in it. Stop it with `sbx stop <name>`.
