# What each other sbx agent needs to run out of the box

Research for #65 (map #50). Researched 2026-12-05, without `sbx`. It covers the seven agents beyond `claude` and `opencode` (see `research/sbx-opencode.md` on branch `research/sbx-opencode` for those two): `codex`, `copilot`, `cursor`, `devin`, `docker-agent`, `droid` and `kiro`. Each fact cites its source. What only real `sbx` can settle is under [Host checks](#host-checks). None of this goes into `docs/sbx-cli.md` until it has been captured from real output.

"Basic level" means the agent gets its own sandbox, the shared skills and tooling, `<id>` (the sandbox) and `<id>-local` (the host binary).

## Sources

- **[kit:X]**: the published kit `docker.io/sbx/X:latest` (linux/amd64), read with the registry API and not run. That means its OCI image config (`Entrypoint`, `Cmd`, `Env`), its `vnd.docker.sandbox.kit.descriptor` annotation (capabilities, lifecycle hooks, credentials), and the `kit.yaml` / `kit.dockerfile` it ships at `/usr/share/sandbox/kit/X/`. Versions read: codex 0.174.0, copilot 1.0.121, cursor 2026.12.02-8b70b6c, devin 3000.16.16, docker-agent 1.170.1, droid 1.27.0, kiro 3.8.2. All are DHI Debian 13, user `agent` (1000), `HOME=/home/agent`, `WorkingDir /home/agent/workspace`, `BASH_ENV=/etc/sandbox-persistent.sh`.
- **[sess:X]**: the session mixin `docker.io/sbx/X-sessions:latest`, whose install hook names the agent's session files. It exists for every agent here except kiro (Docker Hub returns 404 for `sbx/kiro-sessions`).
- **[sbx:X]**: Docker's agent page for X, `https://docs.docker.com/ai/sandboxes/agents/X/`.
- **[sbx-skills]**: https://docs.docker.com/ai/sandboxes/workflows/agent-skills/
- **[sbx-creds]**: https://docs.docker.com/ai/sandboxes/configuration/credentials/
- **[sbx-secret-set]**: https://docs.docker.com/reference/cli/sbx/secret/set/
- **[sbx-usage]**: https://docs.docker.com/ai/sandboxes/usage/
- **[spec]**: the kit spec, https://github.com/docker/sandbox-kit-spec: `docs/spec/capabilities/com.docker.sandbox/agent-skills@1.md`, `agent-context@2.md` and `docs/agent-context-placement.md`.
- Vendor docs:
  - **[codex]**: https://github.com/openai/codex (README), https://developers.openai.com/codex/guides/agents-md, `/codex/skills` and `/codex/cli/reference`.
  - **[copilot]**: https://docs.github.com/en/copilot/how-tos/set-up/install-copilot-cli and `/reference/cli-command-reference`.
  - **[cursor]**: none. `cursor.com/docs/cli/*` now redirects to xAI's Grok Build docs (`docs.grok.com/build/...`). Cursor facts come from the kit and from the installer at `https://cursor.com/install`, which still serves `cursor-agent` 2026.12.04.
  - **[devin]**: https://docs.devin.ai/work-with-devin/devin-cli and `/cli/extensibility/rules`, `/cli/extensibility/skills/overview`, `/cli/essential-commands`, `/cli/reference/commands`, `/cli/reference/permissions` and `/cli/reference/configuration/config-file`.
  - **[dagent]**: https://github.com/docker/docker-agent (README) and https://docker.github.io/docker-agent/ (`features/cli`, `features/skills`, `configuration/overview`).
  - **[droid]**: https://docs.factory.ai/cli/getting-started/quickstart and `/cli/configuration/settings`, `/cli/configuration/agents-md`, `/cli/configuration/skills` and `/reference/cli-reference`.
  - **[kiro]**: https://kiro.dev/docs/getting-started/installation and `/docs/steering`, `/docs/skills`, `/docs/permissions`, `/docs/reference/cli-commands` and `/docs/cli/chat/session-management`.

## Answer in short

- Every agent resolves to a kit `docker.io/sbx/<id>`, takes the same `sbx create … <id> <path> [mounts]` shape, and ships gh, git, jq, curl, sudo, apt and Docker. **Only `claude` and `codex` ship Python.** The other six kits don't.
- **Only codex keeps its approval bypass under `sbx exec`**: the kit writes `approval_policy = "never"` into `~/.codex/config.toml`. Copilot, cursor, devin, kiro and docker-agent put the bypass in the image **`Entrypoint`** (not `Cmd`), which `sbx exec <name> <binary>` doesn't use. Droid has no bypass at all in the kit, though Docker's page says it has one. docker-agent and kiro also need a subcommand (`run`, `chat`) that lives in the Entrypoint. So `<id>` needs, per agent, the exec argv: binary + prefix args.
- **Skills**: only codex (`~/.agents/skills`) and cursor (`~/.cursor/skills`) declare the `agent-skills` capability. Docker's skills page also lists mount targets for copilot, devin and droid, and the spec lets sbx keep its own table for agents it ships, so whether they get a mount is a host check. docker-agent and kiro get none. Every agent except cursor (whose docs are gone) reads `~/.agents/skills`, so one fallback works for all: mount the store there ourselves.
- **Sign-in**: the install's `github` secret is enough for **copilot**. Codex needs an OpenAI secret (`sbx secret set openai --oauth` for a ChatGPT plan). Cursor and droid need an API key or an in-sandbox OAuth login. Devin needs one in-sandbox login, after which sbx keeps the credential on the host. docker-agent needs a provider **API key** (a Claude subscription won't work, as with OpenCode). **Kiro has no sbx credential at all**: it uses a device-flow login stored inside the sandbox, so a throwaway sandbox means logging in on every launch.
- **Global guidance**: codex is the only agent whose kit file sits where the agent reads it (`~/.codex/AGENTS.md`). For the rest, the kit's file is in a place the agent may not read, and each agent has its own global file (table below). Cursor has no known global file.
- **The current launch flow breaks for every non-Claude agent at close**: `_claude_sandbox_save_history` fails when `~/.claude/projects` is missing, so each sandbox is kept stopped and the sweep retries it forever. `sandbox/setup.sh` is also Claude-specific: it runs `claude update`, writes `~/.claude/*`, and its guidance says Python is installed.
- Command-name clashes: on the host, `cursor` and probably `kiro` are the IDE launchers, and the CLIs are `cursor-agent`/`agent` and `kiro-cli`.

## Comparison

| | codex | copilot | cursor | devin | docker-agent | droid | kiro |
|---|---|---|---|---|---|---|---|
| Kit image [kit] | `sbx/codex` | `sbx/copilot` | `sbx/cursor` | `sbx/devin` | `sbx/docker-agent` | `sbx/droid` | `sbx/kiro` |
| Image Entrypoint / Cmd [kit] | `codex` / `--dangerously-bypass-approvals-and-sandbox` | `copilot --yolo` / – | `cursor-agent --yolo` / – | `devin --permission-mode dangerous --respect-workspace-trust=false` / – | `docker-agent run --yolo` / `--agent-picker` | `droid` / – | `kiro-cli chat --trust-all-tools` / – |
| Bypass kept by `sbx exec <name> <bin>` | **yes** (config.toml) [kit] | no | no | no | no | n/a: none in kit | no |
| How to restore it under exec | – | `--yolo`, or env `COPILOT_ALLOW_ALL=true` [copilot] | `--yolo` (or `--force`, used by the kit's ACP command) [kit] | `--permission-mode dangerous`, env `DEVIN_PERMISSION_MODE`, or `permission_mode` in config [devin] | `run --yolo` (= `--safety autonomous`) [dagent] | `sessionDefaultSettings.autonomyLevel` in `~/.factory/settings.json` [droid] | `chat --trust-all-tools` (asks to confirm in the TUI), or `policies: [allow-all]` in `~/.kiro/settings/permissions.yaml` [kiro] |
| Binary to exec in the sandbox [kit] | `codex` | `copilot` | `cursor-agent` | `devin` (auth wrapper; real CLI is `devin-cli`) | `docker-agent run` | `droid` | `kiro-cli chat` |
| Host binary (`<id>-local`) | `codex` | `copilot` | `agent` or `cursor-agent` (not `cursor`, the IDE) | `devin` | `docker-agent`, or `docker agent` (Docker Desktop plugin) | `droid` | `kiro-cli` |
| Host install | `curl -fsSL https://chatgpt.com/codex/install.sh \| sh`; Windows `irm https://chatgpt.com/codex/install.ps1 \| iex`; `npm i -g @openai/codex`; `brew install --cask codex` [codex] | `npm install -g @github/copilot`; `winget install GitHub.Copilot`; Homebrew; script [copilot] | `curl https://cursor.com/install -fsS \| bash` (installs `agent` + legacy `cursor-agent` in `~/.local/bin`) [cursor installer]; Windows unknown | `curl -fsSL https://cli.devin.ai/install.sh \| bash`; `irm https://static.devin.ai/cli/setup.ps1 \| iex`; `brew install --cask devin-cli` [devin] | Docker Desktop 4.63+ (plugin), `brew install docker-agent`, GitHub releases [dagent] | `curl -fsSL https://app.factory.ai/cli \| sh`; `irm https://app.factory.ai/cli/windows \| iex`; `brew install --cask droid`; `npm install -g droid` [droid] | `curl -fsSL https://cli.kiro.dev/install \| bash`; `irm 'https://cli.kiro.dev/install.ps1' \| iex` (Windows 11); `brew install kiro-cli` [kiro] |
| sbx secret services [kit] | `openai` (API key or OAuth) | `github` (GH_TOKEN) + kit service `copilot` (COPILOT_GITHUB_TOKEN) | `cursor` (API key or OAuth) | `devin` (in-sandbox login, OAuth passthrough) | `anthropic`, `github`, `google`, `mistral`, `nebius`, `openai`, `openrouter`, `xai` (all API key) | `droid` (FACTORY_API_KEY or OAuth) | **none** |
| Carries over from install (`github`, `anthropic` sign-in) | `github` for gh only | **yes** (`github`) [sbx:copilot] | no | no | `github` (Copilot hosts); anthropic only as an API key | no | no |
| Skills mount declared by kit [kit] | `/home/agent/.agents/skills` | none (docs: `~/.copilot/skills`) | `/home/agent/.cursor/skills` | none (docs: `~/.agents/skills`) | none | none (docs: `~/.factory/skills`) | none |
| Agent reads `~/.agents/skills` | yes [codex] | yes [copilot] | unknown | yes [devin] | yes, if the agent config enables `skills` [dagent] | yes [droid] | yes, 3.7.1+ [kiro] |
| Global guidance file the agent reads | `~/.codex/AGENTS.md` [codex] | `~/.copilot/copilot-instructions.md` [copilot] | none known | `~/.config/devin/AGENTS.md`, also `~/.claude/CLAUDE.md` [devin] | `~/AGENTS.md` with `add_prompt_files` [spec] | `~/.factory/AGENTS.md` (also `~/.agents/`) [droid] | `~/.kiro/steering/*.md`, incl. `AGENTS.md` [kiro] |
| Guidance the kit writes [kit] | `~/.codex/AGENTS.md` ✓ | `AGENTS.md` beside the workspace ✗ | `/home/agent/workspace/AGENTS.md` ✗ | `/home/agent/AGENTS.md` (unverified) | `/home/agent/AGENTS.md` | `AGENTS.md` beside the workspace ✗ | `KIRO.md` beside the workspace ✗ |
| Session store | `~/.codex/sessions`, `archived_sessions` [sess] | `~/.copilot/session-state` [sess] | `~/.cursor/chats`, `acp-sessions` [sess] | `~/.local/share/devin/cli/sessions.db` [sess] | `~/.cagent/session.db` [sess][dagent] | `~/.factory/sessions` [sess] | database under `~/.kiro/` [kiro] |
| Resume | `codex resume [id]`, `resume --last` [kit][codex] | `--resume[=id]`, `--continue` [copilot] | `--resume <id>`, `--continue` [kit] | `devin -r [id]`, `-c` [devin] | `run --session <id>` / `--session -1` [dagent] | `droid --resume [id]` [droid] | `chat --resume`, `--resume-id <id>`, `--resume-picker` [kiro] |

"✗" means the agent's own docs don't list that location as one it reads. "Beside the workspace" is the spec's rule for an `agent-context@2` entry with no `directory`: "place the profile beside the workspace, outside the checkout" [spec]. Where that lands under our same-path workspace mount is a host check.

## Per agent

### codex

- **Image and create.** `sbx/codex` [kit]. Docker's page still names the old template `docker/sandbox-templates:codex` [sbx:codex]. For `sbx run`, "prompts you to authenticate on your host if you haven't stored an OpenAI credential" [sbx:codex]. Whether `create --no-input` fails or only warns without that credential: host check.
- **Sign-in.** `openai` service: an API key, or `sbx secret set openai --oauth` (ChatGPT plan; the flow runs on the host) [sbx:codex][sbx-secret-set]. `--oauth` works locally for `openai` only [sbx-secret-set]. The kit's install hook reads `SBX_CRED_OPENAI_MODE`. For OAuth it points Codex at a `sandboxd` provider with a sentinel bearer token, and for an API key it writes `auth.json` holding `proxy-managed`. With nothing bound, "`codex` will ask you to log in" [kit]. The install's `github` secret serves gh only.
- **Approvals.** The kit's install hook writes `approval_policy = "never"`, `sandbox_mode = "danger-full-access"`, and a `trust_level = "trusted"` entry for `$WORKSPACE_DIR` into `~/.codex/config.toml` [kit]. So `sbx exec … codex` keeps the bypass, as OpenCode does.
- **Binary.** `/usr/local/bin/codex` [kit]. On the host it is also `codex`.
- **Skills.** `agent-skills@1` at `/home/agent/.agents/skills`, read-only [kit][sbx-skills]. Codex reads `$HOME/.agents/skills` [codex]. Works as is.
- **Guidance.** Codex reads `$CODEX_HOME/AGENTS.override.md`, else `AGENTS.md` (`CODEX_HOME=/home/agent/.codex` in the image) [codex][kit]. The kit writes `~/.codex/AGENTS.md` [kit], so it is the OpenCode case: append our rules to the kit's file, or use `AGENTS.override.md`, which would hide the kit's text.
- **Paths.** Config `~/.codex/config.toml`, credentials `~/.codex/auth.json` (sentinel only) [kit], sessions `~/.codex/sessions/YYYY/MM/DD/rollout-*.jsonl` and `~/.codex/archived_sessions` [kit][sess].
- **Extras.** Kit args `model` and `reasoningEffort` [kit]. The kit also registers the MCP gateway at startup and adds a `notify` hook.

### copilot

- **Image.** `sbx/copilot` [kit].
- **Sign-in.** "Copilot requires a GitHub token with Copilot access … `sbx secret set github --command 'gh auth token'`" [sbx:copilot]. That is exactly what our install already sets. The kit, though, injects `GH_TOKEN` (service `github`) only at `api.github.com`/`github.com`, and a separate `COPILOT_GITHUB_TOKEN` (service **`copilot`**) at the `*.githubcopilot.com` and `copilot.github.com` hosts [kit]. `copilot` isn't in sbx's built-in service list [sbx-secret-set], while the built-in `github` service's domains do include `copilot.github.com` and `api.githubcopilot.com` [sbx-creds]. Which secret the proxy uses for the Copilot hosts when only `github` is set: host check. Copilot CLI prefers `COPILOT_GITHUB_TOKEN` over `GH_TOKEN` over `GITHUB_TOKEN` [copilot].
- **Approvals.** `--yolo` is in the **Entrypoint** [kit], so `sbx exec … copilot` starts without it. `--yolo` = `--allow-all` (tools, paths, URLs). The env var `COPILOT_ALLOW_ALL=true` does the same and also trusts the working directory [copilot]. Either works with exec (`sbx exec -e`). The kit seeds `~/.copilot/config.json` with `trusted_folders: [$WORKSPACE_DIR]` [kit].
- **Binary.** `/usr/local/bin/copilot` [kit]. On the host it is `copilot`.
- **Skills.** No `agent-skills` capability in the kit [kit]. Docker's skills table says Copilot's mount target is `/home/agent/.copilot/skills` [sbx-skills]. Copilot reads `~/.copilot/skills`, `~/.agents/skills` and `COPILOT_SKILLS_DIRS` [copilot]. Whether sbx mounts the store: host check.
- **Guidance.** Copilot reads `$HOME/.copilot/copilot-instructions.md`, `$HOME/.copilot/instructions/**/*.instructions.md`, `COPILOT_CUSTOM_INSTRUCTIONS_DIRS`, and `AGENTS.md`/`CLAUDE.md`/`GEMINI.md` in the git root and cwd only [copilot]. The kit's `AGENTS.md` has no `directory` [kit], so it lands "beside the workspace", where Copilot doesn't look. Write our guidance to `~/.copilot/copilot-instructions.md`.
- **Paths.** `~/.copilot/` (`config.json`, `settings.json`, `mcp-config.json`, `logs/`), sessions in `~/.copilot/session-state` [kit][sess][copilot]. The token comes from the environment sentinels.

### cursor

- **Image.** `sbx/cursor` [kit]. It installs `cursor-agent` from `downloads.cursor.com` [kit]. Cursor's own CLI docs now redirect to xAI's Grok Build docs, so the CLI's future is unclear. Treat cursor as the least documented agent here.
- **Sign-in.** `cursor` service: an API key (`sbx secret set cursor`), or "if no API key is set, Cursor prompts you to sign in interactively on first run. The proxy intercepts the token exchange with `api2.cursor.sh/auth/poll`" [sbx:cursor][kit]. The image sets `AGENT_CLI_CREDENTIAL_STORE=memory` [kit]. "Authentication state is persisted across sandbox restarts" [sbx:cursor]. Whether it survives a **new** sandbox, which is our case: host check.
- **Approvals.** `--yolo` is in the Entrypoint [kit], so exec loses it. Pass `--yolo` (the kit's ACP command uses `--force`) [kit]. The kit pre-trusts `$WORKSPACE_DIR` via `~/.cursor/projects/<slug>/.workspace-trusted` [kit].
- **Binary.** `/usr/local/bin/cursor-agent` [kit]. On the host, the installer puts `agent` (primary) and `cursor-agent` (legacy) in `~/.local/bin` [cursor installer]. **A `cursor` wrapper function would shadow the Cursor IDE's `cursor` launcher**, and "an agent left out keeps its plain command as the host binary" doesn't fit, because the host's `cursor` isn't this agent.
- **Skills.** `agent-skills@1` at `/home/agent/.cursor/skills` [kit][sbx-skills]. Whether Cursor reads it isn't documented anywhere still reachable.
- **Guidance.** The kit writes `/home/agent/workspace/AGENTS.md` [kit]. The spec notes that Cursor discovers instructions at the project root only, and "a runtime using another checkout root needs to configure that destination" [spec]. Our project is mounted at its host path, not `/home/agent/workspace` [sbx-usage], so that file isn't read, and there is no global file to write instead. At the basic level, Cursor gets no sandbox guidance unless the user's project has an `AGENTS.md`.
- **Paths.** `~/.cursor/cli-config.json` (seeded with `useHttp1ForAgent`), sessions in `~/.cursor/chats` and `~/.cursor/acp-sessions` [kit][sess].

### devin

- **Image.** `sbx/devin` [kit].
- **Sign-in.** "On first run, Devin prompts you to sign in interactively inside the sandbox. After you sign in, Docker Sandboxes manages the reusable credential on the host and supplies it to future Devin sandboxes" [sbx:devin]. The `devin` binary is the kit's auth wrapper. It runs `devin-cli auth login --force-manual-token-flow` (prints a URL to open on the host), then replaces the key on disk with `devin-proxy-managed` [kit]. So the first launch needs a TTY and a manual login, and later ones shouldn't. Under exec, call `devin`, never `devin-cli`.
- **Approvals.** The Entrypoint holds `--permission-mode dangerous --respect-workspace-trust=false` [kit], so exec loses both. Restore them with the flags, `DEVIN_PERMISSION_MODE=dangerous`, or `"permission_mode": "dangerous"` in the config file [devin]. Without `--respect-workspace-trust=false`, the workspace-trust prompt probably appears.
- **Binary.** `/usr/local/bin/devin` (wrapper) → `devin-cli` [kit]. On the host it is `devin` [devin].
- **Skills.** No `agent-skills` capability [kit]. Docker's skills table lists "Codex and Devin → `/home/agent/.agents/skills`", and the Devin page says it "uses the shared agent skills store" [sbx-skills][sbx:devin]. Devin reads `~/.agents/skills`, `~/.config/devin/skills` and `~/.kiro/skills`, and by default imports Claude Code's skills and rules [devin]. Host check for whether sbx mounts the store.
- **Guidance.** Devin reads `~/.config/devin/AGENTS.md` (or `AGENT.md`) and also `~/.claude/CLAUDE.md` as a global rule [devin]. The kit writes `/home/agent/AGENTS.md`, which the spec says is unverified for Devin [kit][spec]. Our existing `~/.claude/CLAUDE.md` guidance may therefore already reach Devin.
- **Paths.** Config `~/.config/devin/config.json` (kit sets `auto_update: false`), MCP `~/.config/devin/mcp_config.json`, credentials `~/.local/share/devin/credentials.toml` (placeholder), sessions `~/.local/share/devin/cli/sessions.db` [kit][sess].
- **Network.** The kit allows only Devin's and Codeium's hosts plus apt; the kit's guidance says "npm, GitHub and the crash-reporting ingest host are deliberately unreachable" [kit]. Our global policy should still allow GitHub, but check that `gh`/`git push` work.

### docker-agent

- **Image.** `sbx/docker-agent` [kit].
- **Sign-in.** It is multi-provider, with every provider declared as an **API key** (Anthropic via the `x-api-key` header) [kit][sbx:docker-agent]. The install stores Anthropic as OAuth (`(oauth configured)` in `docs/sbx-cli.md`), which, as with OpenCode (#59), probably fails. The `github` secret is injected at the Copilot API hosts as `GITHUB_TOKEN` [kit], so a GitHub Copilot model may work with no new secret. Host check.
- **Approvals.** The Entrypoint is `docker-agent run --yolo` and the Cmd `--agent-picker` [kit]. `sbx exec … docker-agent` alone runs the top-level CLI, not a session, so `<id>` must exec `docker-agent run --yolo` (`--yolo` = `--safety autonomous`) [dagent]. A user-config default safety exists (`~/.config/cagent/config.yaml`) [dagent]; its key wasn't checked.
- **Binary.** `/usr/local/bin/docker-agent` [kit]. On the host it is `docker-agent` (Homebrew or release binary) or the `docker agent` CLI plugin that Docker Desktop 4.63+ pre-installs [dagent]. So `docker-agent-local` must fall back to `docker agent`.
- **Agent choice.** `run` with no file uses the built-in default agent, and `--agent-picker` lists the default, minimal and `~/.agents` configs [dagent]. Whether the default agent enables `skills` and `add_prompt_files` is unknown.
- **Skills.** No `agent-skills` capability, and docker-agent isn't in Docker's skills table [kit][sbx-skills]. docker-agent reads `~/.codex/skills`, `~/.claude/skills` and `~/.agents/skills`, but only for agents whose config sets `skills: true` [dagent].
- **Guidance.** The kit writes `/home/agent/AGENTS.md`; "the selected agent needs `add_prompt_files` enabled" [kit][spec].
- **Paths.** Sessions are in `~/.cagent/session.db` [dagent][sess] and the user config is in `~/.config/cagent/`.

### droid

- **Image.** `sbx/droid` [kit].
- **Sign-in.** `droid` service: `sbx secret set droid` (FACTORY_API_KEY), or "if no API key is set, Droid prompts you to authenticate interactively on first run. The proxy handles the OAuth flow" [sbx:droid][kit]. Local `--oauth` is OpenAI-only [sbx-secret-set], so this is an in-sandbox login. Whether it survives a new sandbox: host check. Docker's page says "Authentication state is persisted across sandbox restarts" [sbx:droid].
- **Approvals.** Docker's page says the template is "Preconfigured to run without approval prompts" [sbx:droid], but the kit has **no** flag, env or settings file for it: the Entrypoint is plain `droid`, and the only setup creates `~/.factory` [kit]. Droid's default `autonomyLevel` is `off` (manual approvals). `--skip-permissions-unsafe` and `--auto` are documented for `droid exec`, and for interactive sessions the setting is `sessionDefaultSettings.autonomyLevel` (`low|medium|high`) in `~/.factory/settings.json` [droid]. Check on the host whether droid asks.
- **Binary.** `/usr/local/bin/droid` → `~/.local/bin/droid` [kit]. On the host it is `droid` [droid].
- **Skills.** No `agent-skills` capability [kit]. Docker's skills table says `/home/agent/.factory/skills` [sbx-skills]. Droid reads `~/.factory/skills` and `~/.agents/skills` [droid].
- **Guidance.** Droid reads `~/.factory/AGENTS.md` (also `~/.agents/`, `~/.agent/`) [droid]. The kit's `AGENTS.md` has no `directory` [kit].
- **Paths.** Settings in `~/.factory/settings.json`, sessions in `~/.factory/sessions` [droid][sess].

### kiro

- **Image.** `sbx/kiro` [kit]. Its description reads "Run kiro-cli login before starting chat."
- **Sign-in.** The kit declares **no `credential` capability** [kit]. Kiro uses a device-flow login inside the sandbox, stored in `~/.local/share/kiro-cli/data.sqlite3`, which "persists as long as the sandbox exists. If you destroy the sandbox, you'll need to authenticate again" [sbx:kiro]. Our sandboxes are deleted on close, so **every launch would need a new device login**. The credential would only survive if it were kept somewhere outside the sandbox (for example a host folder mounted read-write). That puts a real token on the host disk and in every Kiro sandbox, outside sbx's proxy.
- **Approvals.** The Entrypoint is `kiro-cli chat --trust-all-tools` [kit]. In the TUI, `--trust-all-tools` "show[s] a confirmation warning before granting access. You must acknowledge the risk" [kiro], so even `sbx run` asks once. A config-file route that survives exec is `policies: [allow-all]` in `~/.kiro/settings/permissions.yaml` (the "disposable sandbox" preset) [kiro].
- **Binary.** `kiro-cli` in `~/.local/bin`, plus a `kiro` symlink that the kit creates [kit]. The host install gives `kiro-cli` [kiro]. Whether it also makes a `kiro` command, and whether the Kiro IDE owns `kiro` on the host, is unverified. If the IDE owns it, there is the same clash as `cursor`.
- **Skills.** No `agent-skills` capability, and Kiro isn't in Docker's skills table [kit][sbx-skills]. Kiro reads `~/.kiro/skills` and, from 3.7.1, `~/.agents/skills` (kit ships 3.8.2) [kiro].
- **Guidance.** Kiro reads `~/.kiro/steering/*.md`, including `AGENTS.md` [kiro]. The kit writes `KIRO.md` with no `directory` [kit], which isn't a documented Kiro location.
- **Paths.** `~/.kiro/settings/` (`mcp.json`, `permissions.yaml`), sessions in a local database under `~/.kiro/` [kiro][kit]. There is no session mixin [Docker Hub].

## Skills: one fallback for all

The store's host path appears in `sbx skills ls` (STORE column, `docs/sbx-cli.md`) and in [sbx-skills]. Every agent except cursor reads `~/.agents/skills`. Where sbx doesn't mount the store itself, the wrapper can add `<store>:/home/agent/.agents/skills:ro` as one more mount at create, beside the history mounts. Two things to confirm on the host: that a mount target under `/home/agent` works, and that the store's skill entries are links which resolve through a plain mount (the skills page says read-only sandboxes "link store entries at start"). Copilot also accepts `COPILOT_SKILLS_DIRS`. docker-agent additionally needs its agent config to enable skills.

## What breaks in today's launch flow

1. **Close always fails for non-Claude agents.** `_claude_sandbox_save_history` treats a missing `/home/agent/.claude/projects` as a failure, so `_claude_sandbox_close` stops the sandbox and keeps it. The next sweep retries and fails again, forever (`claude-sandbox.sh`). Basic-level agents need close to skip the history save (or save nothing and succeed).
2. **The exec argv is per agent.** Today it is `sbx exec -it <name> claude "$@"`. For the other agents the wrapper must prepend a subcommand (`docker-agent run`, `kiro-cli chat`), restore the bypass that lived in the Entrypoint (copilot, cursor, devin, kiro, docker-agent), and use a binary name that differs from the id (`cursor-agent`, `kiro-cli`). The agent table needs `exec_argv` and `host_bin`, not just the id.
3. **`sandbox/setup.sh` is Claude-only.** It runs `claude update` (missing binary: a warning, and `$(claude --version)` errors), restores history into `~/.claude`, writes `~/.claude/settings.json` and `guard-rm`, and puts all guidance into `~/.claude/CLAUDE.md`. Only Devin reads that file. The reusable parts are `set_git_identity`, `ignore_sbx_files` and `install_tools`. Split setup into a shared part and a per-agent part.
4. **No Python in six kits.** Copilot, cursor, devin, docker-agent, droid and kiro don't ship `python3` [kit]. The shared rules text claims "Python 3.14 with pip and uv", and skills with Python scripts would fail. `install_tools` should add `python3` (Debian trixie) where it's missing.
5. **Guidance placement.** Each agent needs its own guidance target (table above). Cursor has none.
6. **Sign-in at first run.** Devin, and cursor/droid without an API key, log in interactively on first exec. That works under `-it`, but not under the reserved no-TTY TaskMaster mode. Kiro logs in on every launch (see kiro).
7. **`--no-input` at create.** Whether `sbx create --no-input` refuses or warns when an agent's credential is missing (codex: "prompts you to authenticate on your host" under `run`) is unknown. A failure would be hidden by the wrappers' quiet create unless its output is shown.
8. **Name clashes.** `cursor` (and probably `kiro`) as wrapper functions would shadow the IDE launchers on the host. `cursor-local` must run `agent`/`cursor-agent`, and `kiro-local` must run `kiro-cli`.
9. The project key and sandbox-name prefix `claude-` and the hard-coded `claude` in `sbx create` are already covered by the rename (#54).

## Host checks

Run with sbx 0.55 or newer, for each agent `<id>` in codex, copilot, cursor, devin, docker-agent, droid, kiro, and add the output to `docs/sbx-cli.md`:

1. `sbx create --no-input --name t-<id> <id> "$PWD"` with no agent secret set: the full output (the `resolving docker.io/sbx/<id>` line, any credential prompt, warning or failure).
2. `sbx ls --json`: the `agent` value and **every mount**. In particular, is there a skills mount for copilot (`~/.copilot/skills`?), devin (`~/.agents/skills`?), droid (`~/.factory/skills`?), docker-agent and kiro?
3. Whether a create with an extra mount `<store>:/home/agent/.agents/skills:ro` works, and the skills appear (`ls -L`) inside.
4. `sbx exec -it t-<id> <exec argv>` without bypass flags: does the agent ask before running a shell command? Then with the restored bypass (table above). For droid, this tests whether it asks at all, given the docs/kit mismatch. For kiro, check whether `--trust-all-tools` shows its confirmation.
5. Where each kit's guidance file lands (`find / -name AGENTS.md -o -name KIRO.md 2>/dev/null` minus the project). For copilot, droid and kiro (no `directory`), check that nothing is written into the host project's parent folder.
6. Sign-in: copilot with only the install's `github` secret (and whether `sbx secret set copilot` is needed); codex with `sbx secret set openai --oauth`; docker-agent with the install's Anthropic OAuth secret, and with `github` only; cursor and droid OAuth in a first sandbox, then whether a **second, new** sandbox is still signed in; devin the same (the docs say yes); kiro the same (the docs say no).
7. `gh auth status` and `git push` from a devin sandbox, given its narrow kit network policy.
8. `docker-agent run --yolo` with no file: which default agent runs, and does it load `~/AGENTS.md` and skills?
9. On the host: does installing the Kiro IDE put `kiro` on the `PATH`? Does the kiro-cli installer create `kiro`? Which Windows installer exists for `cursor-agent`?
10. `sbx skills import --dry-run`: which host sources it lists (to confirm the docs' table).
