# How sbx runs OpenCode

Research for #51 (map #50). Researched 2026-12-04, without `sbx`: the sources are Docker's docs and the published `sbx/opencode` kit, read straight from Docker Hub. Each fact cites its source. Facts that only real `sbx` output can settle are listed under [To confirm on the host](#to-confirm-on-the-host). None of this goes into `docs/sbx-cli.md` until it has been captured from real output.

Sources:

- **[agents]** Supported agents: https://docs.docker.com/ai/sandboxes/agents/
- **[oc-page]** OpenCode agent page: https://docs.docker.com/ai/sandboxes/agents/opencode/
- **[cc-page]** Claude Code agent page: https://docs.docker.com/ai/sandboxes/agents/claude-code/
- **[run]** / **[create]** / **[exec]**: https://docs.docker.com/reference/cli/sbx/run/, `.../create/`, `.../exec/`
- **[usage]** Usage, "Pass arguments to an agent": https://docs.docker.com/ai/sandboxes/usage/
- **[skills]** Share agent skills: https://docs.docker.com/ai/sandboxes/workflows/agent-skills/
- **[creds]** Manage credentials: https://docs.docker.com/ai/sandboxes/configuration/credentials/
- **[base]** Base images: https://docs.docker.com/ai/sandboxes/customize/author/base-images/
- **[hub]** `sbx/opencode` on Docker Hub: https://hub.docker.com/r/sbx/opencode (README)
- **[kit]** The `docker.io/sbx/opencode:latest` kit itself (version 2.4.4, pushed 2026-12-04): its OCI image config, its `vnd.docker.sandbox.kit.descriptor` annotation and the `kit.yaml` it ships at `/usr/share/sandbox/kit/opencode/`. Fetched with the registry API; the image is not run.
- **[claude-kit]** `docker.io/sbx/claude:latest`, read the same way, for comparison.
- **[oc-docs]** OpenCode docs: https://opencode.ai/docs/skills/, https://opencode.ai/docs/config/

## Answer in short

- The agent id is `opencode`. sbx resolves it to the kit `docker.io/sbx/opencode` (OpenCode 2.4.4 on Docker Hardened Images, Debian 13). Docs still name the older `docker/sandbox-templates:opencode`.
- `sbx create … opencode <path> [mounts]` takes the same arguments as for `claude`. Its image entrypoint is `opencode` with no default args. `sbx exec <name> opencode [args]` runs the binary directly.
- The shared skills store mounts read-only at `/home/agent/.config/opencode/skills` (Claude: `/home/agent/.claude/skills`).
- Authentication uses proxy-managed host secrets (`sbx secret set anthropic|openai|google|groq|openrouter|xai|github`). OAuth exists only for OpenAI (ChatGPT, `sbx secret set openai --oauth`). A `github` secret also seeds the GitHub Copilot provider. OpenCode Zen needs a custom secret and a policy rule.
- **Permissions are bypassed by an environment variable, not a flag.** The image sets `OPENCODE_CONFIG_CONTENT={"permission":{"*":"allow"}}`. So `sbx exec` most likely does *not* avoid the bypass for OpenCode, unlike Claude, whose bypass is in the image's `CMD`.
- sbx's built-in agents are `claude, codex, copilot, cursor, devin, docker-agent, droid, kiro, opencode, shell`.

## Agents sbx supports

`sbx run`/`sbx create --help`: "Available agents: claude, codex, copilot, cursor, devin, docker-agent, droid, kiro, opencode, shell" [run][create]. The docs list the same set, with `shell` as an "agent-less sandbox for manual setup or testing" [agents]. Gemini no longer appears as an agent, though `gemini` template images still exist [base].

## Agent id and image

- Id: `opencode` [run][oc-page].
- Image: the docs say "Template: `docker/sandbox-templates:opencode`" [oc-page]. The base-images page says those templates are "older Ubuntu-based images, separate from the built-in kits", and only some of them are still rebuilt (not `opencode`) [base]. Our captured output for Claude shows the agent name now resolving to a kit: `claude — now ships as a kit; resolving docker.io/sbx/claude:latest` (`docs/sbx-cli.md`). The matching kit `docker.io/sbx/opencode` exists. It is a "v3 workload Kit" whose annotation is `com.docker.dash.kit: opencode` [hub][kit]. That `sbx create opencode` resolves to `docker.io/sbx/opencode:latest` is an inference: confirm it on the host.
- What is in the kit [kit]: OpenCode 2.4.4 (`sourceUrl` https://github.com/anomalyco/opencode), Debian 13 DHI base, Docker engine (the `dockerd@1` capability), `gh`, git, jq, ripgrep, tmux, vim, sudo. It runs as user `1000` (`agent`), `HOME=/home/agent`, `WorkingDir /home/agent/workspace`, and `BASH_ENV=/etc/sandbox-persistent.sh`, the same as the Claude kit. `OPENCODE_DISABLE_AUTOUPDATE=1`, but "the agent owns the OpenCode install … run `opencode upgrade`" [hub].
- Kit args (`--kit-arg opencode.model=provider/model`, `opencode.reasoningEffort=…`) are written into `~/.config/opencode/opencode.json` at create time. `reasoningEffort` without `model` fails the create [hub][kit].
- Related kits: `sbx/opencode-mixin` and `sbx/opencode-sessions` exist on Docker Hub. The kit notes that "the optional sessions mixin also retains this data directory" (`~/.local/share/opencode`) [kit]. The docs describe session preservation only for Claude Code and Codex [cc-page].

## `sbx create` and `sbx exec`

- `sbx create AGENT|SANDBOX_KIT [PATH...] [flags]` is the same for every agent. Extra `PATH[:TARGET][:ro]` workspaces work the same way, so the wrappers' history mounts should carry over unchanged [create]. A create with no path is "mountless" [oc-page].
- Default startup: "The sandbox runs `opencode` with no implicit flags. Args after `--` are passed straight through" [oc-page]. The image has `Entrypoint ["opencode"]` and no `Cmd` [kit]. For comparison, Claude's image has `Entrypoint ["claude"]` and `Cmd ["--dangerously-skip-permissions"]` [claude-kit][cc-page].
- `sbx exec [-it] <sandbox> opencode [args]` runs the command exactly; the usage docs recommend it "to run a different subcommand without the agent's startup defaults" [usage][exec]. The kit README uses `sbx exec <sandbox> opencode run "…"` for one-shot prompts and `sbx exec -i <sandbox> opencode acp` for ACP clients [hub]. `exec` starts a stopped sandbox first and exits 125 when sbx can't run the command, 127 when the command is missing [exec].
- Kit session hooks for sbx's own session features: a prompt runs `opencode run <prompt>`, and the interactive session uses `--continue`, `--prompt=<p>` and `--session <id>` [kit]. sbx uses these, but plain `exec` does not.
- At each start, a kit startup hook registers sbx's MCP gateway in `~/.config/opencode/opencode.json` when `MCP_GATEWAY_URL` is set. Another startup hook seeds the Copilot provider (see below). The kit also writes an `AGENTS.md` into `~/.config/opencode/` that describes the sandbox (`agent-context` capability) [kit].
- `sbx ls --json` should show `"agent": "opencode"` and a skills mount ending `:/home/agent/.config/opencode/skills:ro`. This is inferred by analogy with the captured Claude output; confirm on the host.

## Shared agent-skills mount

- `/home/agent/.config/opencode/skills`, read-only by default [skills]. The kit declares `agent-skills@1` `{mode: readonly, path: /home/agent/.config/opencode/skills}`; Claude's kit declares `/home/agent/.claude/skills` [kit][claude-kit]. `--skills off|readonly|readwrite` and `skills.defaultMode` apply at create time [skills][create].
- The store is the same one for every agent, so the wrappers' `sbx skills add` sync needs no change. `sbx skills import` also scans `~/.config/opencode/skills` on the host [skills].
- OpenCode also discovers skills in `~/.claude/skills`, `~/.agents/skills` and project `.claude/skills`, `.agents/skills` and `.opencode/skills` [oc-docs]. The store is mounted only at the OpenCode path, so in an OpenCode sandbox it appears once.

## Authentication

- **Proxy-managed host secrets.** "Store keys for the providers you want to use with stored secrets: `sbx secret set openai|anthropic|google|xai|groq|aws|openrouter`." OpenCode "detects available credentials and offers those providers in the TUI" [oc-page]. For multi-provider agents, "the proxy selects credentials based on the API endpoint being called" [creds]. The kit declares optional credentials for `github`, `google`, `groq`, `openai`, `anthropic`, `openrouter` and `xai`, each injected only at that provider's API hosts. Inside the sandbox the agent sees sentinels such as `proxy-managed`, never the real key [kit][creds]. `aws` is on the docs page but not in the kit or the built-in services table [creds]: treat Bedrock as unsupported until it is confirmed.
- **OAuth.** Only OpenAI has it: `sbx secret set openai --oauth` (ChatGPT subscription). The kit renders sentinel tokens into `~/.local/share/opencode/auth.json` for OpenCode's codex auth plugin [hub][kit]. The `anthropic` credential is API-key only, with no OAuth block in the kit, so a Claude subscription can't drive OpenCode through sbx. The credentials page lists OAuth support for "Claude Code, Codex, Cursor, or Droid", not OpenCode [creds].
- **GitHub Copilot.** A host `github` secret (`sbx secret set github`, or the `--command 'gh auth token'` form our install already sets) both gives `gh` its token and, through a startup hook, seeds OpenCode's `github-copilot` provider in `auth.json` from the `GH_TOKEN` sentinel. No device login is needed. The account needs Copilot access [oc-page][hub][kit].
- **OpenCode Zen.** This is not a built-in service. Use `printf '%s' "$OPENCODE_API_KEY" | sbx secret set-custom --host opencode.ai --env OPENCODE_API_KEY --value-stdin` and `sbx policy allow network opencode.ai:443`. Recreate existing sandboxes after adding a global custom secret [oc-page]. The kit's own network policy does allow `opencode.ai:443` and `*.opencode.ai:443` [kit].
- **Local and hosted models.** `sbx run --model … [--provider …] opencode` configures the provider. `--model` is experimental, and thinking levels become OpenCode variants [oc-page], https://docs.docker.com/ai/sandboxes/configuration/models/. This is a `run` flag. The wrappers use `create` + `exec`.
- Kits shipped with sbx need no separate credential-binding approval [creds].
- Host user config (`~/.config/opencode`) is not carried in. Only project-level config in the workspace reaches the sandbox [oc-page].

## Permission flags

- `sbx run opencode` adds **no** command-line flag [oc-page][kit].
- Instead, the image sets `OPENCODE_CONFIG_CONTENT={"permission":{"*":"allow"}}` in its environment ("The kit configures OpenCode to allow tool execution without approval prompts") [hub][kit]. Container environment applies to every process, so **`sbx exec … opencode` almost certainly gets the bypass as well**. This differs from Claude, where the wrappers use `exec` precisely to avoid `run`'s `--dangerously-skip-permissions`.
- Consequences for Agent-Sandbox:
  - To give OpenCode its own permission settings, the wrapper would need to override or unset the variable, for example `sbx exec -e OPENCODE_CONFIG_CONTENT='{}' …` (`exec` supports `-e`) [exec].
  - Alternatively, it could accept the bypass as a per-agent difference.
  - Where inline config ranks against project `opencode.json` in OpenCode 2.x isn't stated in the current config docs [oc-docs]. A project file may or may not be able to tighten it.

## To confirm on the host

Capture these with sbx 0.55 or newer and add them to `docs/sbx-cli.md`:

1. `sbx create --name sbx-oc-test opencode "$PWD"` (with the two history mounts): the full output, especially the `○ opencode — … resolving docker.io/sbx/opencode:latest` line and the `Kit:` line.
2. `sbx ls` and `sbx ls --json`: the `agent` value (`opencode`?) and the skills mount string (`…agent-skills:/home/agent/.config/opencode/skills:ro`?).
3. `sbx exec sbx-oc-test sh -c 'echo "$OPENCODE_CONFIG_CONTENT"'`: does exec inherit the allow-all config? Then `sbx exec -e OPENCODE_CONFIG_CONTENT='{}' -it sbx-oc-test opencode`: does OpenCode then ask before a shell command?
4. `sbx exec -it sbx-oc-test opencode`: does the TUI start in `/home/agent/workspace` or in the mounted project path? The docs say exec defaults to the primary workspace [usage].
5. With `sbx secret set anthropic` on the host, check that OpenCode lists Anthropic and can complete a request. With the `github` `--command` secret, check that GitHub Copilot appears. Check what happens with no provider secret at all.
6. Does `ls /home/agent/.config/opencode/skills` show the store? Does OpenCode list our skills, and does it need a restart after a sync?
7. Is anything carried in from `sandbox/setup.sh` that assumes `~/.claude` (CLAUDE.md, settings.json, history paths)? This is out of scope here, but the `exec` run in step 3 shows it.
8. Does `sbx create --no-input … opencode` ask any first-run question (a credential binding, say) that `--no-input` would turn into a failure? The docs say kits shipped with sbx need no approval [creds].
