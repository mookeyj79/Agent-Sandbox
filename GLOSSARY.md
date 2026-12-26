# Agent Sandbox

Running a coding agent (Claude Code, OpenCode) in a throwaway Docker Sandbox per launch, while keeping session history and skills as if it ran on the host.

## Language

**Agent**:
A coding agent a sandbox runs, named by its sbx agent id (`claude`, `opencode`). Each sandbox runs one agent.
_Avoid_: environment, tool, harness, `code` (for Claude Code)

**Chosen agents**:
The agents whose `<id>` and `<id>-local` commands the wrapper defines, picked at install. Choosing an agent only adds its commands: any agent can still be run with `agent-sandbox --agent <id>`.
_Avoid_: installed agents, enabled agents

**Wrapper**:
The shell functions a user's shell loads (bash/zsh or PowerShell): `agent-sandbox`, plus `<id>` and `<id>-local` for each chosen agent. They replace running an agent on the host with running it in a fresh sandbox. There are two, and they must behave the same.
_Avoid_: launcher, script

**Install**:
The re-runnable `install.sh` / `install.ps1` that readies a machine to run the wrapper: tools, sign-ins, sandbox settings, the clone, and loading the wrapper in new shells.
_Avoid_: setup (that's `sandbox/setup.sh`), bootstrap (Nowhere's), installer

**Clone**:
The git clone of this repo that a shell loads the wrapper from. The install creates it (at `~/.agent-sandbox` unless told otherwise) or keeps the one already loaded.
_Avoid_: install folder, checkout

**Project**:
The host folder an agent was launched from. Sessions, history and sandbox names all belong to a project.
_Avoid_: workspace, repo

**Project key**:
The name of a project in the history store, derived from its folder path with symlinks resolved, so one folder reached by two paths has one key. It doesn't depend on the agent. Both wrappers must give the same key for the same folder.
_Avoid_: base, base name, hash

**History store**:
The host folder holding each project's saved sessions and prompt history, so `--resume` works across throwaway sandboxes.
_Avoid_: backup, cache

**Earlier sessions**:
Read-only views of the history store (and the host's own sessions) mounted into a sandbox so the agent can look things up in past chats.
_Avoid_: shared history

**Prepare (a sandbox)**:
Copy this repo's `sandbox/` folder and the project's history into a new sandbox, then run `sandbox/setup.sh` once. If any step fails, the agent isn't started.
_Avoid_: setup (that's the script), init, bootstrap

**Template**:
An agent's sandbox from its kit with the tooling installed and the agent updated, saved as an image (`agent-sandbox-<agent>:<kit digest>-<tooling hash>-<date>`), that later sandboxes for that agent start from. The wrapper builds it in a separate prep sandbox that never runs the agent, so it holds nothing private, and rebuilds it when the kit or the tooling (`sandbox/tools.sh`) changes, or, at most once a day, when the agent has a newer version.
_Avoid_: snapshot, base image, cache

**Staging folder**:
`/tmp/agent-sandbox` inside a sandbox, where prepare puts `sandbox/` and the project's history (`history/`), and close's save step writes the history to copy out (`out/`). It's the only path the wrappers and `sandbox/setup.sh` both know.

**Close (a sandbox)**:
Save a sandbox's history to the history store (the agent's save step writes it to `out/`, which is copied to the store), then delete it. If the save step or the copy fails, the sandbox is kept, stopped, instead.
_Avoid_: cleanup, remove, release

**Leftover sandbox**:
A stopped sandbox of ours that was never closed, because its window was killed or its save failed.
_Avoid_: orphan, stale sandbox

**Sweep**:
Closing every leftover sandbox at the start of a launch.

**Skill sync**:
Making sure every skill repo the wrappers list (`mookeyj79/Skills`, `mattpocock/skills`) is installed in sbx, installing them again when sbx has lost them all, and refreshing installed skills at most once a day. The refresh reinstalls `mookeyj79/Skills` whole, so its new skills arrive too.
_Avoid_: skill install, skill update

**Self-update**:
Fast-forwarding the clone to its remote's default branch, at most once a day, when it's on that branch with nothing of its own (no local changes or commits). When it can't, it says so and leaves the clone alone; on any other branch it does nothing. It updates this repo only: agents, skills and `sbx` are updated elsewhere.
_Avoid_: auto-update, upgrade

**Share (a sandbox)**:
Make a running OpenCode sandbox's server reachable from other devices, at one address of the user's machine, until it's stopped or the sandbox closes. The command is `opencode-remote-control`; Claude's own `/remote-control` is something else.
_Avoid_: remote control (for the state), expose, publish (that's the port)

**Ollama server**:
The Ollama server whose models an agent is offered beside its own providers: the one the user names, else one **detected** on the user's machine. The user can also turn it off.
_Avoid_: Ollama instance, local model server

**Detected (Ollama server)**:
An **Ollama server** found answering at Ollama's default address on the user's machine when the user named none. Finding none is normal and goes unremarked.
_Avoid_: discovered, auto-configured
