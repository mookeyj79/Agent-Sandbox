# What makes OpenCode offer the `claude-agent` provider

Research for "What makes OpenCode offer the claude-agent provider?" (#75, map #50), following "Can a Claude subscription drive OpenCode in a sandbox?" (#72). Researched 2026-12-05 without `sbx`. Every fact cites its source. Anything that needs the real sandbox is marked **unverified** and listed under [To confirm on the host](#to-confirm-on-the-host).

Sources:

- **[oc]** OpenCode source, tag `v2.4.4` of https://github.com/anomalyco/opencode (commit `5b84793fac`). Paths are relative to it. The `claude-agent` provider first shipped in `v2.2.3` (commit `f29e281322`, "feat(core): add Claude Agent provider (#58782)"). Nothing under `packages/core/src/plugin/provider/claude-agent/` changed between `v2.4.4`, `v2.4.5` and `dev` as of 2026-12-04, so everything below holds for later releases too.
- **[oc-spec]** `specs/v2/claude-agent-provider.md` in that tree (the design spec).
- **[oc-docs]** `services/site/src/docs/content/claude-agent.mdx` in that tree (the user docs page, marked `noindex`).
- **[sdk-src]** `@anthropic-ai/claude-agent-sdk` 0.3.301, the version pinned in `packages/core/package.json`, read from its npm tarball (`sdk.d.ts`, `sdk.mjs`; not run).
- **[cc-auth]** Claude Code authentication docs: https://code.claude.com/docs/en/authentication.md, "Authentication precedence".
- **[sdk]** Claude Agent SDK TypeScript reference: https://code.claude.com/docs/en/agent-sdk/typescript.md, "Options". **[sdk-ov]** https://code.claude.com/docs/en/agent-sdk/overview.md
- **[kit]** The `docker.io/sbx/opencode:latest` kit (index digest `sha256:6d197ab2…`, the one #72 used), its `vnd.docker.sandbox.kit.descriptor` annotation read with the registry API.
- **[local]** Claude Code 2.1.337 (the version #72 installed) run in this research sandbox (a `claude` kit, signed in with a subscription), `claude auth status` only. No model request was made.

## Answer in short

1. **A connection, not a binary check.** The provider is built in and always loaded, but it lists models only after the `claude-agent` **integration is connected**: `/connect` → Claude Agent in the TUI, or `opencode auth login claude-agent`. Connecting stores an "external" credential that only records the choice, then OpenCode starts `claude` once to read its login and model list, and saves that list. Without a connection it never runs `claude`, so `opencode models` shows nothing, whatever is on `PATH`. That is why the host run in #72 saw no `claude-agent/*` models: nobody connected it. No env var or feature flag gates it. Claude Code 2.1.248 or later is required, but only checked when a chat starts. It is in 2.4.4.
2. **It runs `OPENCODE_CLAUDE_PATH` or `claude` on the service's `PATH` (never the SDK's bundled copy), with the service's whole environment.** The background service inherits the environment of the `opencode` command that first started it. OpenCode passes that environment to `claude`, adds its own variables and clears only `CLAUDE_CODE_SIMPLE`, `CLAUDE_CODE_EFFORT_LEVEL` and `MCP_TOOL_TIMEOUT`. **`ANTHROPIC_API_KEY` passes through, and Claude Code uses it over the OAuth login, so `claude-agent` would use the kit's key, not the subscription** (OpenCode would also show Anthropic prices). Whether that bills a real key or just fails depends on whether an `anthropic` sbx secret is stored (**unverified**). `CLAUDE_CODE_OAUTH_TOKEN` can't help: it ranks below the API key. Two fixes: **`"providers": {"claude-agent": {"settings": {"apiKey": ""}}}`** in OpenCode config sets the variable to an empty string for `claude` only, and Claude Code 2.1.337 then reports the claude.ai login [local]. Or point `OPENCODE_CLAUDE_PATH` at a wrapper that unsets the key; the SDK runs a non-`.js` path directly [sdk-src].
3. Host check: see [To confirm on the host](#to-confirm-on-the-host). `opencode session export <id>` (without `--sanitize`) includes each assistant message's `native`, so it shows `native.rateLimit`. `opencode run --format json` does not.

## Q1: What makes the provider available

### The provider is always loaded

- `ClaudeAgentPlugin` is in the built-in provider plugin list (`packages/core/src/plugin/provider.ts`, import at line 11, list entry at line 67) [oc].
- Its setup returns early only when OpenCode can't start local processes: "Claude Agent runs the local `claude` binary, so skip it where opencode cannot start local processes" (`claude-agent/index.ts` lines 24–27). An sbx sandbox runs the service locally, so this doesn't apply [oc].
- There are no plugin options and no feature flag: "There are no plugin options. `OPENCODE_CLAUDE_PATH` picks which `claude` to run" [oc-spec, "Shipping"]. The Agent SDK is an optional dependency loaded on first use; a missing SDK fails at that point with "Claude Agent SDK isn't installed" (`claude/sdk.ts`), not by hiding the provider [oc]. The released binary bundles the SDK's code ("The opencode binary only includes the SDK's code") [oc-spec, "Shipping"].

### It is offered only with a connection

- It registers the provider as `{ id: "claude-agent", name: "Claude Agent", activation: "auto" }` (`claude-agent/provider.ts` lines 53–65) [oc].
- The provider catalog keeps an `auto` provider only if its integration has a connection: `if (record.provider.activation === "enabled") return true; if (integration?.connections.length) return true; return record.provider.integrationID === undefined && !integration` (`packages/core/src/provider.ts` lines 487–498, comment "Connection presence decides availability") [oc].
- The plugin adds a `claude-agent` integration with one method, `{ id: "claude-login", type: "external", label: "Claude Code login (claude auth login)" }`. The comment says: "The login method only records that the user chose Claude Code. The login itself belongs to `claude`, and the plugin never sees a token" (`claude-agent/integration.ts` lines 11–26) [oc]. The spec says the same: "opencode never reads Claude Code's saved login. Users sign in with `claude` in their terminal. `/connect` only records that they chose this login method" [oc-spec, "Login"].
- The CLI connects it with `opencode auth login [target] [--method <id>]` (`packages/cli/src/commands/commands.ts` lines 60–70). For an external method it calls `client.integration.connect.external` (`packages/cli/src/commands/handlers/auth/login.ts` lines 139–155), which stores a credential of type `external` (`packages/core/src/integration.ts` lines 750–768). The docs: "Then connect **Claude Agent** and choose a model … You can also connect from the CLI with `auth login claude-agent`" [oc-docs]. With a target given and one method, it needs no TTY (`login.ts`, `login` and `chooseMethod`) [oc].

### The model list comes from running `claude`, and only once connected

- The models come from a saved catalog in plugin storage, which starts empty: "The model list we keep between starts, so opencode can list models without running `claude`" (`claude-agent/provider.ts` lines 16–31, 50–51) [oc].
- At startup the plugin fills an empty catalog only when connected: `if (current.catalog.models.length === 0 && (yield* ctx.integration.connection.active(ID))) yield* status.refresh()` (`provider.ts` lines 95–98, comment "Without a saved list there is no model to pick") [oc].
- Connecting creates and activates a credential, which publishes `Credential.Event.Switched` (`packages/core/src/credential.ts` lines 237–242). The plugin runs `status.refresh()` on that event (`integration.ts` line 47, through `ProviderRefresh.onSwitch` in `plugin/provider/refresh.ts`). So the check runs when you connect, not when the service starts [oc]. The spec: "The model list is refreshed whenever Claude reports it: on `/connect`, when the login changes, and each time a new Claude process starts" [oc-spec, "Errors and Usage"].
- `status.refresh()` looks for the binary first, on every refresh. If there is none, the state is `missing` and the connection gets "Claude Code is not installed. Install it, then run `claude auth login`." (`claude/status.ts` lines 35–37, `integration.ts` lines 50–56) [oc]. So a service started before `claude` was installed still finds it later, **if** the service's `PATH` holds it (`/usr/local/bin` via the #72 symlink; `~/.local/bin` may not be on it).
- Otherwise it starts `claude` through the Agent SDK with a prompt that never sends a message, reads `initializationResult()` (version, `account`, `models`) and closes it. It waits up to 30 s for the start and 30 s more for context-window discovery (`claude/probe.ts`, `run`) [oc]. A ready result is saved as the catalog and the providers reload (`provider.ts` lines 68–93) [oc]. `opencode models` waits for plugins to start, not for this probe (`packages/cli/src/commands/handlers/models.ts`), so the list can lag a connect by up to a minute.
- The login check is `account.tokenSource !== "none" || account.apiKeySource !== undefined` (`probe.ts`, `isLoggedIn`). An `ANTHROPIC_API_KEY` alone counts as signed in. If neither is set, the connection shows "Claude Code is not logged in. Run `claude auth login` in a terminal." [oc].

### Other gates

- **Version:** `MINIMUM_VERSION = "2.1.248"` (`probe.ts` line 22). The probe doesn't enforce it ("The version is checked when a chat starts"). An older `claude` lists models, then each chat fails with "Claude Code X is too old; 2.1.248 or later is required. Run `claude update`." (`claude/session.ts` line 34) [oc]. The kit run's 2.1.337 passes.
- **Config:** listing `claude-agent` under `providers` in `opencode.jsonc` sets its `activation` to `"enabled"` (`packages/core/src/config/plugin/provider.ts`, `overlayProvider`, line 195), so the provider shows up without a connection [oc]. It still has no models until a probe has run, and the probe runs only on connect or at a chat start. Connecting is the documented route.

### What #72 saw

The host run installed `claude`, ran `claude auth login`, then ran `opencode models`, but never connected Claude Agent in OpenCode. That matches the code: no connection, no probe, empty catalog, no `claude-agent/*` models. Having `claude` on `PATH` before the service started is necessary but not enough.

## Q2: How it starts `claude`, and which credential it uses

### Which binary

- `which: () => process.env.OPENCODE_CLAUDE_PATH || which("claude") || undefined` (`claude-agent/claude/io.ts` line 23) [oc]. It runs in the **service** process, so it reads the service's `OPENCODE_CLAUDE_PATH` and `PATH`. It is checked at each probe (`status.ts` line 36) and each time a chat starts a new process (`claude/sessions.ts`, `open`) [oc].
- It passes the path as the SDK's `pathToClaudeCodeExecutable` (`claude/query-options.ts`, `base`) [oc]. The SDK's own bundled `claude` is never run: "Installing the SDK also downloads its own copy of `claude` … We never run it" [oc-spec, "Shipping"].
- The SDK runs that path directly as the command unless it ends in `.js`, `.mjs`, `.ts`, `.tsx` or `.jsx`, in which case it runs it with a JS runtime (`sdk.mjs`, `function Gqe` and the spawn just after `CLAUDE_CODE_ENTRYPOINT="sdk-ts"`) [sdk-src]. So a shell-script wrapper works as `OPENCODE_CLAUDE_PATH`.
- The docs set it on the service: `opencode service set env OPENCODE_CLAUDE_PATH /opt/claude/bin/claude` [oc-docs].

### Which environment

- The V2 background service is spawned detached with `env: { ...process.env, ...appImageEnv, ...env }` (`packages/client/src/service-contender.ts` lines 21–25), where `env` is the `env` map from the service config (`packages/cli/src/services/service-config.ts`, `options` and `processEnv`, lines 138–156). The service also applies that map at start (`packages/cli/src/server-process.ts` line 80) [oc]. The service therefore keeps the environment of the `opencode` command that first started it, plus `opencode service set env` values (strings only). It keeps that environment until it restarts. **Unverified** in sbx: which command started the service. The kit declares `ANTHROPIC_API_KEY` as a `proxyManaged` credential variable [kit], and #72 saw it in the `sbx exec … bash -lc` environment, so any `opencode` started that way passes it on.
- Each `claude` gets `env: { ...io.env(), ...input.connection, ...ISOLATION_ENV }`, where `io.env()` is the service's `process.env` and `input.connection` comes from the provider config (`query-options.ts`, `base`; `io.ts` line 24) [oc]. The SDK says `env` replaces the subprocess environment; "When omitted, the subprocess inherits `process.env`" [sdk-src, `sdk.d.ts` `Options.env`]. OpenCode passes the full service environment in that slot.
- `ISOLATION_ENV` (`query-options.ts` lines 13–35) sets the isolation variables and clears only three, by setting them to `undefined`: `CLAUDE_CODE_SIMPLE` ("Skips OAuth, so the subscription would not be used"), `CLAUDE_CODE_EFFORT_LEVEL` and `MCP_TOOL_TIMEOUT` [oc]. The spec lists the same three [oc-spec, "Turned Off"]. **`ANTHROPIC_API_KEY` and `ANTHROPIC_AUTH_TOKEN` are not cleared.**
- Provider config can override the variable but not delete it: `connectionEnv` sets `env.ANTHROPIC_API_KEY = settings.apiKey` whenever `typeof settings.apiKey === "string"` (`query-options.ts` line 45), and `""` is a string. The order is "the user's shell, then opencode config, then the settings we turn off" [oc-spec, "User Config"]. The same env feeds the login probe (`status.ts` line 38, `ClaudeProvider.connection`) [oc].
- Claude Code settings files can't help either: OpenCode passes `settingSources: []` (`query-options.ts`, `base`), so no `settings.json` `env` block is read [oc].

### Would it bill the API key? Yes, or fail

- Claude Code's precedence: (2) `ANTHROPIC_AUTH_TOKEN`, (3) `ANTHROPIC_API_KEY`, (4) `apiKeyHelper`, (5) `CLAUDE_CODE_OAUTH_TOKEN`, …, (7) subscription OAuth from `/login`. "In non-interactive mode (`-p`), the key is always used when present." "Run `unset ANTHROPIC_API_KEY` to fall back to your subscription" [cc-auth]. An SDK-driven `claude` is non-interactive, so the key wins. #72 already saw `apiKeySource: ANTHROPIC_API_KEY` from `claude auth status`. **`CLAUDE_CODE_OAUTH_TOKEN` (5) can't override the key (3)**, so that route is out.
- OpenCode reads the same signal. `priceSource` returns no price, which means a subscription, only when `account.apiProvider === "firstParty" && account.apiKeySource === undefined`. Otherwise it uses Anthropic's prices (`provider.ts` lines 151–157). With the kit's key, the `claude-agent` models would show Anthropic prices, not $0 [oc]. The docs' cost table says the same [oc-docs, "Cost"].
- The kit's `anthropic` credential injects `x-api-key` at `api.anthropic.com`, `claude.ai` and `console.anthropic.com` [kit]. With an `anthropic` sbx secret stored, the requests would bill that key. Without one (as in #72, where `sbx create` listed only OpenAI), the sentinel would reach Anthropic and fail with an auth error. Either way they don't use the subscription. **Unverified.**

### Can we make it use the subscription? Yes

1. **Config: `settings.apiKey: ""`.** In `~/.config/opencode/opencode.json` (the file the kit already writes for the MCP gateway [kit]):
   ```json
   { "providers": { "claude-agent": { "settings": { "apiKey": "" } } } }
   ```
   OpenCode then starts `claude` (probe and chats) with `ANTHROPIC_API_KEY=""` (see above). Claude Code 2.1.337 treats an empty key as no key: `ANTHROPIC_API_KEY= claude auth status` reports `"authMethod": "claude.ai"` with no `apiKeySource`, the same as with the variable unset, while `ANTHROPIC_API_KEY=proxy-managed` reports `"authMethod": "api_key"`, `"apiKeySource": "ANTHROPIC_API_KEY"` [local]. Claude Code's docs don't say how an empty key is treated [cc-auth], so this rests on observed behaviour. **Unverified** for a real model request. It only touches `claude-agent`'s child; OpenCode's own `anthropic` provider keeps its key. Side effects: the entry also sets the provider's activation to `enabled` (Q1), and an empty string is falsy, so `configDir` account rotation still works (`claude/accounts.ts` line 31) [oc].
2. **Wrapper as `OPENCODE_CLAUDE_PATH`.** A script such as `#!/bin/sh` + `exec env -u ANTHROPIC_API_KEY -u ANTHROPIC_AUTH_TOKEN /usr/local/bin/claude "$@"`, set with `opencode service set env OPENCODE_CLAUDE_PATH /usr/local/bin/claude-sub`, then `opencode service restart`. This touches only `claude-agent`'s child, survives service restarts because the service config keeps it, and doesn't depend on how Claude Code reads an empty variable. The SDK runs a script path directly [sdk-src]. Use `sh`, not `bash`: the kit sets `BASH_ENV=/etc/sandbox-persistent.sh` (from `research/sbx-opencode.md`), which a bash script would source first.
3. **Start the service without the key:** `opencode service stop; env -u ANTHROPIC_API_KEY opencode service start`. It works for the same reason, but any later `opencode` command that restarts the service brings the key back, and OpenCode's own `anthropic` provider loses the key too. Fragile; last resort.

Route 1 is the simplest for prepare (one JSON merge, no binary). Route 2 is the fallback if the host check shows an empty key still counts as a key.

Note also the SDK overview: "Unless previously approved, Anthropic does not allow third party developers to offer claude.ai login or rate limits for their products, including agents built on the Claude Agent SDK" [sdk-ov]. OpenCode's own spec lists the same question under "Open Questions" [oc-spec]. Here the user runs their own `claude` with their own login, and OpenCode never reads the token, but the kit setting that up by default is a policy question, not a technical one.

## Q3: Where `native.rateLimit` comes from

- The stream converter keeps the latest `rate_limit_event`: `if (message.type === "rate_limit_event") rateLimit = message.rate_limit_info`. It attaches it to the step's finish as `{ "claude-agent": { rateLimit } }`, commented "Plugins read plan usage from step metadata instead of polling Anthropic for it" (`claude-agent/language-model/convert-claude-stream.ts` lines 18–26) [oc]. The runner publishes `native` on `session.step.ended` (`packages/core/src/session/runner/step.ts` line 325), and the message projector stores it on the assistant message (`packages/core/src/session/message-updater.ts` lines 274–283) [oc]. See `research/opencode-plan-usage.md` (branch `research/opencode-plan-usage`) for the event shape.
- `opencode session export <ses…>` prints `{ info, messages }` with every settled message (`packages/core/src/session/transfer.ts` lines 61–66), so assistant messages carry `native.rateLimit`. `--sanitize` replaces `native` with a placeholder (`transfer.ts`, `sanitizeMessage`), so leave it off [oc].
- `opencode run --format json` prints `step_finish` with only `reason`, `snapshot`, `cost` and `tokens`, not `native` (`packages/cli/src/run/noninteractive.ts` lines 507–511) [oc]. It does show `cost`, which tells subscription ($0) from key.
- It is absent on a step where Claude Code sent no `rate_limit_event`. How often that event comes on a subscription is **unverified**. With an API key, it would describe the key's limits, if anything, not the plan's, so a check on the subscription has to clear the key first. #72 found `oauth/usage` `utilization` is a percent; whether the SDK event's `utilization` is too is **unverified**.

## To confirm on the host

Run in a fresh `opencode` sandbox on sbx 0.55, from the project folder. Each command prints no token. If `claude-agent/sonnet` isn't in step 4's list, use another `claude-agent/*` model from it.

```
sbx create --no-input --name cc-oc opencode "$PWD"
sbx exec cc-oc bash -lc 'curl -fsSL https://claude.ai/install.sh | bash; sudo ln -sf ~/.local/bin/claude /usr/local/bin/claude; claude --version'
sbx exec -it cc-oc bash -lc 'claude auth login'
```

1. **Which credential each environment picks** (expect `api_key` with the kit's key, `claude.ai` with it empty):
   ```
   sbx exec cc-oc bash -lc 'echo "key set: ${ANTHROPIC_API_KEY:+yes}"; claude auth status | grep -E "authMethod|apiKeySource"; echo "-- empty key:"; ANTHROPIC_API_KEY= claude auth status | grep -E "authMethod|apiKeySource"'
   ```
2. **Reproduce the gap** (expect `0`, and no `claude-agent` connection):
   ```
   sbx exec cc-oc bash -lc 'opencode auth list; opencode models | grep -c ^claude-agent/'
   ```
3. **Set the config fix, restart the service so it starts clean, connect:**
   ```
   sbx exec cc-oc bash -lc 'f=~/.config/opencode/opencode.json; mkdir -p ~/.config/opencode; [ -s $f ] || echo {} > $f; jq ".providers[\"claude-agent\"].settings.apiKey = \"\"" $f > $f.tmp && mv $f.tmp $f; jq .providers $f'
   sbx exec cc-oc bash -lc 'opencode service restart; opencode auth login claude-agent'
   ```
4. **Models appear** (within about a minute; the probe can take 30 s + 30 s):
   ```
   sbx exec cc-oc bash -lc 'for i in $(seq 1 12); do opencode models | grep ^claude-agent/ && break; sleep 5; done; opencode auth list'
   ```
   If none show, `opencode auth list` should show the connection's problem ("not installed", "not logged in" or the probe error).
5. **One turn, then its cost and `native.rateLimit`:**
   ```
   sbx exec cc-oc bash -lc 'opencode run -m claude-agent/sonnet --format json "Reply with the single word: pong" | jq -c "select(.type==\"text\" or .type==\"step_finish\" or .type==\"error\") | {type, text: .part.text, cost: .part.cost, error}"'
   sbx exec cc-oc bash -lc 'id=$(opencode session list --format json | jq -r ".[0].id"); echo $id; opencode session export $id | jq -c "[.. | objects | select(.native? | type == \"object\" and has(\"rateLimit\")) | {cost, rateLimit: .native.rateLimit}]"'
   ```
   Expect `pong`, `cost: 0` (subscription) and a `rateLimit` with `status`, `resetsAt`, `rateLimitType` and maybe `utilization`. Record whether `utilization` is 0–1 or 0–100, and which `rateLimitType` values show up. An empty `[]` means no `rate_limit_event` arrived on that turn.
6. **Cross-check the bill:** run the #72 `oauth/usage` command before and after step 5. `five_hour.utilization` should rise (it may move by less than its rounding on one short turn).
7. **The key's effect, for the record** (expect a nonzero cost or an auth error, which confirms Q2):
   ```
   sbx exec cc-oc bash -lc 'f=~/.config/opencode/opencode.json; jq "del(.providers[\"claude-agent\"])" $f > $f.tmp && mv $f.tmp $f; opencode service restart; opencode run -m claude-agent/sonnet --format json "Reply with the single word: pong" | jq -c "select(.type==\"text\" or .type==\"step_finish\" or .type==\"error\") | {type, text: .part.text, cost: .part.cost, error}"'
   ```
8. **Only if step 5 still shows a cost or an auth error** (an empty key still counts as a key), try route 2: put the config back as in step 3 without the `apiKey` line, then:
   ```
   sbx exec cc-oc bash -lc 'printf "#!/bin/sh\nexec env -u ANTHROPIC_API_KEY -u ANTHROPIC_AUTH_TOKEN /usr/local/bin/claude \"\$@\"\n" | sudo tee /usr/local/bin/claude-sub >/dev/null; sudo chmod +x /usr/local/bin/claude-sub; claude-sub auth status | grep -E "authMethod|apiKeySource"; opencode service set env OPENCODE_CLAUDE_PATH /usr/local/bin/claude-sub; opencode service restart'
   ```
   then repeat step 5.

**Unverified** in these steps: that `opencode service restart` starts a service when none is running (its code stops, then ensures one: `packages/cli/src/commands/handlers/service/restart.ts`), and that `opencode auth login claude-agent` runs cleanly without a TTY (the code needs none with a target and a single method).
