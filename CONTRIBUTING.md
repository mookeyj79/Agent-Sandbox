# Contributing

| File | Purpose |
|---|---|
| `install.ps1`, `install.sh` | The install for Windows and for Ubuntu/Debian (see [Install](README.md#-install)) |
| `agent-sandbox.ps1` | PowerShell wrapper (Windows) |
| `agent-sandbox.sh` | bash/zsh wrapper (Linux, macOS, Git Bash) |
| `sandbox/` | Everything that runs inside the sandbox. The wrappers copy it into each new sandbox. |
| `sandbox/tools.sh` | The tools `setup.sh` installs in every sandbox. Changing it rebuilds each agent's template |
| `sandbox/setup.sh` | Prepares each new sandbox: restores history, points the agent at earlier sessions, adds the sandbox's working rules to the agent's guidance file (`~/.claude/CLAUDE.md`; `~/.config/opencode/AGENTS.md`, `~/.codex/AGENTS.md`, `~/.copilot/copilot-instructions.md`, `~/.config/devin/AGENTS.md` or `~/.factory/AGENTS.md` for the other agents) and moves the image's rarely needed guidance (network, git auth, workspace mode) to `sbx-reference.md` beside it behind a pointer list, sets the git identity and a global ignore for sbx's `shim-start.lock`, installs a hook (for OpenCode, the `guard-rm.ts` plugin) that stops `rm -r` from deleting the project folder or a repo in it, installs the tooling, updates Claude Code (or OpenCode, to its newest 2.x), adds an Ollama server's models to OpenCode, Codex, Copilot or Docker Agent when one is set, installs OpenCode's approval plugin (`approval-judge.ts`) in auto mode, and applies defaults. The defaults are set here. On close (`--save`) it writes the history for the wrapper to copy out. |
| `sandbox/launch.sh` | Starts the agent in the sandbox with your arguments, once setup has prepared it |
| `sandbox/terminal-relay.py` | Runs the agent in a terminal of its own and drops ctrl-z, which would hang it; `launch.sh` starts it |
| `sandbox/share.sh`, `sandbox/relay.py` | The sandbox's half of `opencode-remote-control`: a relay from the published port to OpenCode's server |
| `sandbox/guard-rm.py`, `sandbox/guard-rm.ts` | The `rm -r` guard: the check itself, and the OpenCode plugin that runs it before each shell call |
| `sandbox/approval-judge.ts` | OpenCode's [approval mode](docs/opencode.md#approval-mode): the plugin that has a model judge each action |
| `sandbox/plan-usage/` | OpenCode's plan-usage plugin: the server part reads the numbers (Claude's from each reply, ChatGPT's from `chatgpt.com`, at most once a minute and only while a session runs), the TUI part shows them in the prompt footer |
| `sandbox/wayland-clipboard.py` | OpenCode's clipboard in the sandbox: its copies reach your clipboard through sbx |
| `sandbox/statusline.sh` | Status line (model, folder, branch, context %, tokens, rate limits), installed into each sandbox |
| `tests/` | Tests for both wrappers, run against a fake `sbx` (needs Python 3): `tests/check.sh` runs ShellCheck, bats and the OpenCode plugin tests (`bun test`, when Bun is installed) as CI does; `Invoke-Pester tests` (Pester 5) on Windows |
| `tests/agents.tsv` | The agent table both wrappers must match: each agent's id, host binary and the settings passed to setup |
| `docs/sbx-cli.md` | Real `sbx` output the wrappers depend on, for working on them from inside a sandbox, where `sbx` isn't available |
| `docs/setup.md`, `docs/troubleshooting.md` | Setup by hand, requirements and uninstall; fixes for common problems and managing sandboxes by hand |
| `docs/how-it-works.md`, `docs/opencode.md`, `docs/ollama.md` | What a run does and where history is kept; OpenCode's approval mode, models and Claude subscription; using Ollama models |
| `docs/adr/` | Decision records: why there are two wrappers, why setup, launch and close live in `sandbox/`, how the install treats Nowhere, why Ollama is detected, why output is short and logged, and why agents run behind our own terminal relay |
| `GLOSSARY.md` | The terms the code and docs use (agent, chosen agents, project key, history store, sweep, ...) |
| `CODING_STANDARDS.md` | What a review checks beyond the linters: both wrappers changed together, real `sbx` behavior, short messages with the rest in the log |
| `.githooks/` | Optional pre-commit lint, the same as CI's (ShellCheck is skipped where it isn't installed): `git config core.hooksPath .githooks` |

Keep these files together, as the clone leaves them: the wrappers look for the others next to themselves.

Run `tests/check.sh` before committing: it runs ShellCheck, the text checks, the bats tests and, when Bun is installed, the OpenCode plugin tests, as CI does. PowerShell is tested only in CI. [CODING_STANDARDS.md](CODING_STANDARDS.md) lists what a review checks beyond the linters. Report bugs and requests in [GitHub Issues](https://github.com/mookeyj79/Agent-Sandbox/issues).
