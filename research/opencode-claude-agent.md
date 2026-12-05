# What makes OpenCode offer the `claude-agent` provider

Research for "What makes OpenCode offer the claude-agent provider?" (#75, map #50), following "Can a Claude subscription drive OpenCode in a sandbox?" (#72). Researched 2026-12-05 without `sbx`. Every fact cites its source. Anything that needs the real sandbox is marked **unverified** and listed under [To confirm on the host](#to-confirm-on-the-host).

Sources:

- **[oc]** OpenCode source, tag `v2.4.4` of https://github.com/anomalyco/opencode. Paths are relative to it. The `claude-agent` provider first shipped in `v2.2.3` (commit `f29e281322`, "feat(core): add Claude Agent provider (#58782)"). Nothing under `packages/core/src/plugin/provider/claude-agent/` changed between `v2.4.4`, `v2.4.5` and `dev` as of 2026-12-04, so everything below holds for later releases too.
- **[oc-spec]** `specs/v2/claude-agent-provider.md` in that tree (the design spec).
- **[oc-docs]** `services/site/src/docs/content/claude-agent.mdx` in that tree (the user docs page, marked `noindex`).
- **[cc-auth]** Claude Code authentication docs: https://code.claude.com/docs/en/authentication.md, "Authentication precedence".
- **[sdk]** Claude Agent SDK TypeScript reference: https://code.claude.com/docs/en/agent-sdk/typescript.md, "Options". **[sdk-ov]** https://code.claude.com/docs/en/agent-sdk/overview.md

## Answer in short

1. **A connection, not a binary check.** The provider is built in and always loaded, but it lists models only after the `claude-agent` **integration is connected**: `/connect` → Claude Agent in the TUI, or `opencode auth login claude-agent`. Connecting stores an "external" credential that only records the choice, then OpenCode starts `claude` once to read its login and model list, and saves that list. Without a connection it never runs `claude`, so `opencode models` shows nothing, whatever is on `PATH`. That is why the host run in #72 saw no `claude-agent/*` models: nobody connected it. No env var or feature flag gates it. Claude Code 2.1.248 or later is required, but only checked when a chat starts. It is in 2.4.4.
2. **It runs `OPENCODE_CLAUDE_PATH` or `claude` on the service's `PATH`, with the service's whole environment.** The background service inherits the environment of the `opencode` command that first started it. OpenCode passes that environment to `claude`, adds its own variables and clears only `CLAUDE_CODE_SIMPLE`, `CLAUDE_CODE_EFFORT_LEVEL` and `MCP_TOOL_TIMEOUT`. **`ANTHROPIC_API_KEY` passes through, and Claude Code uses it over the OAuth login, so `claude-agent` would bill the API key** (OpenCode would also show Anthropic prices). Neither OpenCode config nor a provider option can unset it. Prepare can: start the service without the variable, or point `OPENCODE_CLAUDE_PATH` at a wrapper that unsets it.
3. Host check: see [To confirm on the host](#to-confirm-on-the-host).

## Q1: What makes the provider available

### The provider is always loaded

- `ClaudeAgentPlugin` is in the built-in provider plugin list (`packages/core/src/plugin/provider.ts`, import at line 11, list entry at line 67) [oc].
- Its setup returns early only when OpenCode can't start local processes: "Claude Agent runs the local `claude` binary, so skip it where opencode cannot start local programs" (`claude-agent/index.ts` lines 24–27). An sbx sandbox runs the service locally, so this doesn't apply [oc].
- There are no plugin options and no feature flag: "There are no plugin options. `OPENCODE_CLAUDE_PATH` picks which `claude` to run" [oc-spec, "Shipping"].

### It is offered only with a connection

- It registers the provider as `{ id: "claude-agent", name: "Claude Agent", activation: "auto" }` (`claude-agent/provider.ts` lines 53–65) [oc].
- The provider catalog keeps an `auto` provider only if its integration has a connection: `if (record.provider.activation === "enabled") return true; if (integration?.connections.length) return true; return record.provider.integrationID === undefined && !integration` (`packages/core/src/provider.ts` lines 487–498, comment "Connection presence decides availability") [oc].
- The plugin adds a `claude-agent` integration with one method, `{ id: "claude-login", type: "external", label: "Claude Code login (claude auth login)" }`. The comment says: "The login method only records that the user chose Claude Code. The login itself belongs to `claude`, and the plugin never sees a token" (`claude-agent/integration.ts` lines 11–26) [oc]. The spec says the same: "opencode never reads Claude Code's saved login. Users sign in with `claude` in their terminal. `/connect` only records that they chose this login method" [oc-spec, "Login"].
- The CLI connects it with `opencode auth login [target] [--method <id>]` (`packages/cli/src/commands/commands.ts` lines 60–70). For an external method it calls `client.integration.connect.external` (`packages/cli/src/commands/handlers/auth/login.ts` lines 139–155). The docs: "Then connect **Claude Agent** and choose a model … You can also connect from the CLI with `auth login claude-agent`" [oc-docs, lines 14–23]. The integration has one method, so `--method` can be left out (`login.ts`, `chooseMethod`) [oc].

### The model list comes from running `claude`, and only once connected

- The models come from a saved catalog in plugin storage, which starts empty: "The model list we keep between starts, so opencode can list models without running `claude`" (`claude-agent/provider.ts` lines 16–31, 50–51) [oc].
- At startup the plugin fills an empty catalog only when connected: `if (current.catalog.models.length === 0 && (yield* ctx.integration.connection.active(ID))) yield* status.refresh()` (`provider.ts` lines 95–98, comment "Without a saved list there is no model to pick") [oc].
- Connecting creates and activates a credential, which publishes `Credential.Event.Switched` (`packages/core/src/credential.ts` lines 237–242). The plugin runs `status.refresh()` on that event (`integration.ts` line 47, through `ProviderRefresh.onSwitch` in `plugin/provider/refresh.ts`). So the check runs when you connect, not when the service starts [oc]. The spec: "The model list is refreshed whenever Claude reports it: on `/connect`, when the login changes, and each time a new Claude process starts" [oc-spec, "Errors and Usage"].
- `status.refresh()` looks for the binary first. If there is none, the state is `missing` and the connection gets "Claude Code is not installed. Install it, then run `claude auth login`." (`claude/status.ts` lines 35–37, `integration.ts` lines 50–56) [oc].
- Otherwise it starts `claude` through the Agent SDK with a prompt that never sends a message, reads `initializationResult()` (version, `account`, `models`) and closes it. It waits up to 30 s for the start and 30 s more for context-window discovery (`claude/probe.ts`, `run`) [oc]. A ready result is saved as the catalog and the providers reload (`provider.ts` lines 68–93) [oc].
- The login check is `account.tokenSource !== "none" || account.apiKeySource !== undefined` (`probe.ts`, `isLoggedIn`). An `ANTHROPIC_API_KEY` alone counts as signed in. If neither is set, the connection shows "Claude Code is not logged in. Run `claude auth login` in a terminal." [oc].

### Other gates

- **Version:** `MINIMUM_VERSION = "2.1.248"` (`probe.ts` line 22). The probe doesn't enforce it ("The version is checked when a chat starts"). An older `claude` lists models, then each chat fails with "Claude Code X is too old; 2.1.248 or later is required. Run `claude update`." (`claude/session.ts` line 34) [oc]. The kit run's 2.1.337 passes.
- **Config:** listing `claude-agent` under `providers` in `opencode.jsonc` sets its `activation` to `"enabled"` (`packages/core/src/config/plugin/provider.ts`, `overlayProvider`, line 195), so the provider shows up without a connection [oc]. It still has no models until a probe has run, and the probe runs only on connect or at a chat start. A model declared in config could in theory start the first chat and fill the list. **Unverified**, and connecting is the documented route.

### What #72 saw

The host run installed `claude`, ran `claude auth login`, then ran `opencode models`, but never connected Claude Agent in OpenCode. That matches the code: no connection, no probe, empty catalog, no `claude-agent/*` models. Having `claude` on `PATH` before the service started is necessary but not enough.

## Q2: How it starts `claude`, and which credential it uses

### Which binary

- `which: () => process.env.OPENCODE_CLAUDE_PATH || which("claude") || undefined` (`claude-agent/claude/io.ts` line 23) [oc]. It runs in the **service** process, so it reads the service's `OPENCODE_CLAUDE_PATH` and `PATH`. It is checked at each probe (`status.ts` line 36) and each time a chat starts a new process (`claude/sessions.ts`, `open`) [oc].
- It passes the path as the SDK's `pathToClaudeCodeExecutable` (`claude/query-options.ts`, `base`) [oc]. The SDK's own bundled `claude` is never run: "Installing the SDK also downloads its own copy of `claude` … We never run it" [oc-spec, "Shipping"].
- The docs set it on the service: `opencode service set env OPENCODE_CLAUDE_PATH /opt/claude/bin/claude` [oc-docs, lines 25–29].

### Which environment

- The V2 background service is spawned with `env: { ...process.env, ...appImageEnv, ...env }` (`packages/client/src/service-contender.ts` line 25), where `env` is the `env` map from the service config (`packages/cli/src/services/service-config.ts`, `options` and `processEnv`, lines 138–156) [oc]. The service therefore keeps the environment of the `opencode` command that first started it, plus `opencode service set env` values (strings only). It keeps that environment until it restarts. **Unverified** in sbx: which command started the service, and whether the kit's `ANTHROPIC_API_KEY` is in that environment. It is in the login-shell environment that `claude auth status` reported in #72.
- Each `claude` gets `env: { ...io.env(), ...input.connection, ...ISOLATION_ENV }`, where `io.env()` is the service's `process.env` (`query-options.ts`, `base`; `io.ts` line 24) [oc]. The SDK says `env` "replaces the subprocess environment instead of merging with `process.env`" [sdk, "Options"]. OpenCode passes the full service environment in that slot.
- `ISOLATION_ENV` (`query-options.ts` lines 13–35) sets the isolation variables and clears only three: `CLAUDE_CODE_SIMPLE` ("Skips OAuth, so the subscription would not be used"), `CLAUDE_CODE_EFFORT_LEVEL` and `MCP_TOOL_TIMEOUT` [oc]. The spec lists the same three [oc-spec, "Turned Off"]. **`ANTHROPIC_API_KEY` and `ANTHROPIC_AUTH_TOKEN` are not cleared.**
- Provider config adds variables but can't remove them: `connectionEnv` sets `ANTHROPIC_API_KEY` only `if (typeof settings.apiKey === "string")` (`query-options.ts` line 45). The order is "the user's shell, then opencode config, then the settings we turn off" [oc-spec, "User Config"]. A JSON config can't express `undefined`, so there's no config route to unset the key.

### Would it bill the API key? Yes

- Claude Code's precedence puts `ANTHROPIC_API_KEY` (3) above subscription OAuth from `/login` (7). "In non-interactive mode (`-p`), the key is always used when present." "Run `unset ANTHROPIC_API_KEY` to fall back to your subscription" [cc-auth]. An SDK-driven `claude` is non-interactive, so the key wins. #72 already saw `apiKeySource: ANTHROPIC_API_KEY` from `claude auth status`.
- OpenCode reads the same signal. `priceSource` returns no price, which means a subscription, only when `account.apiProvider === "firstParty" && account.apiKeySource === undefined`. Otherwise it uses Anthropic's prices (`provider.ts` lines 151–157). With the kit's key, the `claude-agent` models would show Anthropic prices, not $0 [oc]. The docs' cost table says the same [oc-docs, "Cost"].
- What the key actually is in the kit (a proxy sentinel the sbx proxy swaps for a stored Anthropic secret, or something else) decides whether the requests bill a real API key or fail with an auth error. Either way they don't use the subscription. **Unverified.**

### Can prepare make it use the subscription? Yes, outside OpenCode

OpenCode has no option to clear the variable for the child. Prepare has three routes, in order of preference:

1. **Start the service without the key.** Stop the service, then start it from a shell without the variable: `opencode service stop; env -u ANTHROPIC_API_KEY opencode service start`. `claude` inherits the service's environment, so it falls back to the OAuth login. The service keeps the environment it was started with (`service-contender.ts` line 25). The catch: any later `opencode` command that has to start the service again (after a crash or upgrade) brings the key back, and the kit's own OpenCode `anthropic` provider loses the key too, if it reads it from the environment. **Unverified.**
2. **Wrapper as `OPENCODE_CLAUDE_PATH`.** A script such as `#!/bin/sh\nexec env -u ANTHROPIC_API_KEY -u ANTHROPIC_AUTH_TOKEN /usr/local/bin/claude "$@"`, set with `opencode service set env OPENCODE_CLAUDE_PATH /usr/local/bin/claude-sub`, then `opencode service restart`. This touches only `claude-agent`'s child and survives restarts, because the service config keeps it. The SDK runs `pathToClaudeCodeExecutable` as given [sdk]. **Unverified** that the SDK starts a shell script there as it does the native binary.
3. `settings.apiKey: ""` in config sets the variable to an empty string. Whether Claude Code treats an empty `ANTHROPIC_API_KEY` as unset isn't documented [cc-auth]. Don't rely on it.

Route 2 is the narrowest change. Note also the SDK overview: "Unless previously approved, Anthropic does not allow third party developers to offer claude.ai login or rate limits for their products, including agents built on the Claude Agent SDK" [sdk-ov]. OpenCode's own spec lists the same question under "Open Questions" [oc-spec, lines 186–194]. Here the user runs their own `claude` with their own login, and OpenCode never reads the token, but the kit choosing that route for the user is a policy question, not a technical one.

## Q3: Where `native.rateLimit` comes from

- The stream converter keeps the latest `rate_limit_event`: `if (message.type === "rate_limit_event") rateLimit = message.rate_limit_info`. It attaches it to the step's finish as `{ "claude-agent": { rateLimit } }` (`claude-agent/language-model/convert-claude-stream.ts` lines 19–26) [oc]. The runner publishes it as `native` on `session.step.ended` (`packages/schema/src/session-event.ts`, `native` fields) [oc]. See `research/opencode-plan-usage.md` (branch `research/opencode-plan-usage`) for the event shape.
- It is absent on a step where Claude Code sent no `rate_limit_event`. How often that event comes on a subscription is **unverified**. With an API key, it would describe the key's limits, if anything, not the plan's, so a check on the subscription has to clear the key first.

## To confirm on the host

All in one OpenCode sandbox with `claude` 2.1.248+ installed and `claude auth login` done (as in #72). `<name>` is the sandbox.

1. **Reproduce the gap, then connect.**
   ```
   sbx exec <name> bash -lc 'opencode auth list; opencode models | grep -c ^claude-agent/'
   sbx exec <name> bash -lc 'opencode auth login claude-agent --method claude-login'
   sbx exec <name> bash -lc 'for i in $(seq 1 12); do opencode models | grep ^claude-agent/ && break; sleep 5; done; opencode auth list'
   ```
   Expect `0` before. After connecting, expect `claude-agent/*` rows within about a minute (the probe can take 30 s + 30 s). If none show, `opencode auth list` should show the connection's problem text ("not installed", "not logged in" or the probe error).
2. **See which credential the service's `claude` gets.**
   ```
   sbx exec <name> bash -lc 'opencode service status; tr "\0" "\n" < /proc/$(pgrep -o -f "serve --service")/environ | grep -E "^(ANTHROPIC_|OPENCODE_CLAUDE_PATH|PATH=)" | sed "s/=.\{8\}.*/=…/"'
   ```
   If `ANTHROPIC_API_KEY` is there, `claude-agent` uses the key. That confirms Q2.
3. **Clear the key for `claude` only (route 2).**
   ```
   sbx exec <name> bash -lc 'printf "#!/bin/sh\nexec env -u ANTHROPIC_API_KEY -u ANTHROPIC_AUTH_TOKEN /usr/local/bin/claude \"\$@\"\n" | sudo tee /usr/local/bin/claude-sub >/dev/null; sudo chmod +x /usr/local/bin/claude-sub; env -u ANTHROPIC_API_KEY claude-sub auth status'
   sbx exec <name> bash -lc 'opencode service set env OPENCODE_CLAUDE_PATH /usr/local/bin/claude-sub; opencode service restart; opencode auth login claude-agent --method claude-login'
   ```
   `claude-sub auth status` should report `authMethod: claude.ai` (or similar) with no `apiKeySource`. After the reconnect, the probe should save a catalog whose models show **no cost**, which means a subscription (`provider.ts`, `priceSource`).
4. **Run one turn and read `native.rateLimit`.**
   ```
   sbx exec <name> bash -lc 'm=$(opencode models | grep ^claude-agent/ | grep -m1 -E "sonnet|haiku"); opencode run -m "$m" "Reply with the word ok."'
   sbx exec <name> bash -lc 's=$(opencode session list | grep -o "ses_[A-Za-z0-9]*" | head -1); opencode session export "$s" | jq -c ".. | objects | select(has(\"rateLimit\")) | .rateLimit"'
   ```
   Expect the answer `ok` and a cost of $0 in the session. The export should show `rateLimit` with `status`, `resetsAt`, `rateLimitType` and possibly `utilization`. Record whether `utilization` is 0–1 or 0–100, and which `rateLimitType` values show up. **Unverified:** that `session export` includes step `native` metadata. If it doesn't, read `session.step.ended` events with a throwaway TUI plugin instead (see `research/opencode-plan-usage.md`).
5. **Cross-check the bill.** Compare `oauth/usage` (`five_hour.utilization`) before and after step 4, as in #72. It should rise on the subscription. The Anthropic Console's usage for the kit's key should not.
6. **Route 1 instead, if route 2 fails:** `opencode service unset env OPENCODE_CLAUDE_PATH`, `opencode service stop`, `env -u ANTHROPIC_API_KEY opencode service start`, then repeat steps 2–4.
