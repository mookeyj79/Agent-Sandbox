# Where an OpenCode plugin can read plan usage limits

Research for "Where can an OpenCode plugin read plan usage limits?" (#68, map #50). Researched 2026-12-05 without `sbx` or any provider account. Every fact cites its source; anything that needs a real account or the host is marked **unverified** and listed under [To confirm on the host](#to-confirm-on-the-host).

Sources:

- **[oc]** OpenCode v2.4.4 source, tag `v2.4.4` of https://github.com/anomalyco/opencode. Paths below are relative to it.
- **[oc-server]**, **[oc-tui]**, **[oc-rpc]** OpenCode plugin docs in that tree: `services/site/src/docs/content/build/plugins/server.mdx`, `cli.mdx`, `rpc.mdx`.
- **[codex]** OpenAI Codex CLI source, tag `rust-v0.174.0` of https://github.com/openai/codex (latest release on 2026-12-05).
- **[cc-status]** Claude Code status line docs: https://code.claude.com/docs/en/statusline.md
- **[sdk]** Claude Agent SDK TypeScript reference: https://code.claude.com/docs/en/agent-sdk/typescript.md
- **[a-rl]** Claude API rate limits: https://platform.claude.com/docs/en/api/rate-limits.md
- **[o-rl]** OpenAI API rate limits: https://developers.openai.com/api/docs/guides/rate-limits.md
- **[g-rl]** Gemini API rate limits: https://ai.google.dev/gemini-api/docs/rate-limits ; **[g-plans]** Google AI plans: https://aistudio.google.com/docs/google-ai-plans.md
- **[kit]** The `docker.io/sbx/opencode:latest` kit (OpenCode 2.4.4, index digest `sha256:6d197ab2…`, the one the host run in "Run OpenCode in a sandbox by hand and capture the output" (#59) used), its `vnd.docker.sandbox.kit.descriptor` annotation read with the registry API; **[claude-kit]** `docker.io/sbx/claude:latest` the same way.
- **[cred-spec]** Kit credential capability spec: https://github.com/docker/sandbox-kit-spec/blob/main/docs/spec/capabilities/com.docker.sandbox/credential@1.md ; **[creds]** https://docs.docker.com/ai/sandboxes/configuration/credentials/
- **[npm]** Published packages, read from their npm tarballs (not run): `@slkiser/opencode-quota` 6.3.0, `@npv12/opencode-quota` 2.6.0, `@tuzelko/opencode-quota` 0.5.2, `@mynameistito/opencode-usage-limits` 1.3.9, `opencode-codex-usage-tui` 1.4.2, `opencode-usage-report` 0.6.4.

## Answer in short

| Sign-in | Where the numbers are | Documented? | Works in sbx? | Plugin part |
|---|---|---|---|---|
| **ChatGPT** (OpenAI OAuth) | `GET https://chatgpt.com/backend-api/wham/usage`: `primary_window` / `secondary_window`, each with `used_percent`, `limit_window_seconds`, `reset_at`. Also `x-codex-primary-*` / `x-codex-secondary-*` response headers and `codex.rate_limits` WebSocket frames on model calls. | No: internal ChatGPT backend, known only from Codex CLI source. Codex itself has two fallbacks, so it moves. | Very likely: the kit swaps the OAuth sentinel on **every** request to `chatgpt.com`, no path filter. **Unverified** on the host. | Server part polls with OpenCode's stored credential and hands the result to the TUI over plugin RPC. |
| **Claude** via `claude-agent` | **No request needed.** OpenCode 2.4.4 copies the Agent SDK's `rate_limit_event` into each step's `native` metadata, so `session.step.ended` carries `native.rateLimit` (`status`, `utilization`, `resetsAt`, `rateLimitType`). | The SDK event is documented. OpenCode's pass-through is in its source with the comment "Plugins read plan usage from step metadata instead of polling Anthropic for it", but not in its docs. | Yes wherever `claude-agent` works, since it rides on the model call. Whether `claude-agent` works in the kit at all is still open from "How does install choose agents and sign in to them?" (#58). | TUI part alone: `context.data.on("session.step.ended", …)`. |
| **Gemini** via Google AI plan | **Nothing.** OpenCode only rewrites quota 429s into a one-time message, with the reset from `Retry-After`. Google documents no read endpoint and no usage headers. | n/a | n/a | Nothing to show beyond the 429 message OpenCode already shows. |
| OpenAI API key | `x-ratelimit-{limit,remaining,reset}-{requests,tokens}` response headers. | Yes [o-rl]. | Yes (the headers come back on model calls). | Server `http.response` hook. Per-minute limits only: not worth a status line. |
| Anthropic API key | `anthropic-ratelimit-*` response headers. | Yes [a-rl]. | Yes. | Same as above, same verdict. |
| Gemini API key | Nothing to read. Limits are shown only in AI Studio. | [g-rl] | n/a | n/a |

Q3, generally: a TUI plugin can't make the plan request itself in a way that holds up (it has no credential API, and the TUI may talk to a remote server). The server part fetches, and the TUI reads it through plugin RPC. `prompt.footer.status` fits a one-line `5h N% 7d N%` like `sandbox/statusline.sh`; `sidebar.content` fits the detail and sits next to OpenCode's own "Limit".

Q4: yes. **`@slkiser/opencode-quota`** (OpenCode V2, about 3,500 downloads a week) already does ChatGPT through `wham/usage` and Claude through the undocumented `api.anthropic.com/api/oauth/usage`, in the shape above (server part + RPC + TUI slots). It doesn't support the Google AI plan and doesn't use the `claude-agent` step metadata.

This changes one input to "Which Claude features does OpenCode get, and how?" (#57). That ticket kept the statusline Claude-only partly because "the 5h/7d fields have no OpenCode source". For ChatGPT and `claude-agent`, they now have one.

## OpenCode's own usage limits

- `packages/core/src/usage-limits.ts` reads only the OpenCode Console: `GET {server}/api/policies/current-budgets` (dollar budgets) and `GET {origin}/zen/go/v1/usage` (the Go allowance: `rolling`, `weekly`, `monthly` meters with `percent` and `resetsAt`). It returns nothing unless the `opencode` integration is connected [oc].
- `packages/tui/src/feature-plugins/sidebar/limit.tsx` is the only display: a TUI plugin `opencode.sidebar.limit` that appends "Limit / $X remaining" to `sidebar.content` [oc].
- Nothing in OpenCode reads ChatGPT, Claude or Google plan windows from an API. The one built-in source is the `claude-agent` step metadata below.

## ChatGPT (OpenAI OAuth)

### Where the numbers are (Q1)

How Codex CLI's `/status` gets them [codex]:

- The app-server's `get_account_rate_limits` calls `BackendClient::get_rate_limits_with_reset_credits` (`codex-rs/app-server/src/request_processors/account_processor.rs`). That issues `GET {base}/wham/usage` when the base URL contains `/backend-api`, or `GET {base}/api/codex/usage` otherwise (`codex-rs/backend-client/src/client/rate_limit_resets.rs`, `rate_limit_status_url`). The default base is `https://chatgpt.com/backend-api/` (`codex-rs/model-provider/src/chatgpt_base_url.rs`), so the URL is **`https://chatgpt.com/backend-api/wham/usage`**.
- It authenticates with `Authorization: Bearer <access token>` and a `ChatGPT-Account-Id` header when the account id is known (`codex-rs/backend-client/src/client.rs`, `headers_with`).
- The response is `RateLimitStatusPayload` (`codex-rs/codex-backend-openapi-models/src/models/`): `plan_type`, `rate_limit.{allowed, limit_reached, primary_window, secondary_window}`, where each window has `used_percent` (integer), `limit_window_seconds`, `reset_after_seconds` and `reset_at` (epoch seconds). It also has `credits`, `spend_control`, `additional_rate_limits` (per-model meters) and `rate_limit_reached_type`. The window length comes from `limit_window_seconds`, so a plugin should label each window from that rather than assume primary is 5 hours.
- Passive alternatives on every model call: HTTP response headers `x-codex-primary-used-percent`, `-window-minutes`, `-reset-at`, and the same for `secondary`, plus `x-codex-credits-*` (`codex-rs/codex-api/src/rate_limits.rs`). Over a WebSocket, a `{"type":"codex.rate_limits", …}` frame (`parse_rate_limit_event`, used in `codex-rs/codex-api/src/endpoint/responses_websocket.rs`).
- **Status: internal and undocumented.** OpenAI publishes no doc for `wham` or the `x-codex-*` headers. The models are generated from an OpenAPI spec inside the Codex repo, so they are versioned there, but Codex itself keeps three paths (endpoint, headers, frames) and a `/api/codex/` path style. Treat it as stable only in the sense that the official CLI depends on it.

### In an sbx sandbox (Q2)

- OpenCode's ChatGPT login talks to `https://chatgpt.com/backend-api/codex` (`codexBaseURL` in `packages/core/src/plugin/provider/openai.ts`) [oc].
- The kit's `openai` credential declares `oauth.resourceHosts: ["chatgpt.com"]`, sentinels `oai-oat01-proxy-managed` / `oai-ort01-proxy-managed`, a token endpoint `auth.openai.com/oauth/token`, and writes the sentinels into `~/.local/share/opencode/auth.json` [kit]. The spec says the proxy substitutes the real credential "on outbound requests matching the `inject` rules or `resourceHosts`", where `resourceHosts` is "API hosts where the bearer is used": a host, with no path [cred-spec].
- So a `GET https://chatgpt.com/backend-api/wham/usage` with `Authorization: Bearer oai-oat01-proxy-managed` **should** reach OpenAI with the real token. The ChatGPT model calls on that same host already work in the sandbox ("Check whether OpenCode in a sandbox asks before running a command", #63). **Unverified:** that the swap really ignores the path.
- **Unverified:** the account id. OpenCode derives `accountID` from the token response (`extractAccountID` in `openai.ts`), and the kit's `auth.json` template has no account id field [kit]. With a sentinel, OpenCode may send no `chatgpt-account-id`. Whether `wham/usage` needs it for a single-workspace account is unknown.

### Plugin shape (Q3)

- The server part can get the stored credential: `ctx.integration.connection.active("openai")`, then `ctx.integration.connection.resolve(connection)` [oc-server, "Integrations"]. That is exactly what `@slkiser/opencode-quota` does (`dist/lib/opencode-auth.js`, `dist/lib/openai.js`) [npm]. In sbx it gets the sentinel, which is fine per Q2.
- Passive option: OpenAI defaults to `transport: "websocket"` (`openai.ts`) [oc], and the docs say "`http.request` and `http.response` never see that traffic" [oc-server, "Native WebSocket"]. `experimental.ws.receive` does see each inbound frame, so it could catch `codex.rate_limits` frames. **Unverified** that the backend sends them to OpenCode. With `"transport": "http"`, `http.response` would see the `x-codex-*` headers.

## Claude through `claude-agent`

### Where the numbers are (Q1)

- The Agent SDK emits `SDKRateLimitEvent` (`type: "rate_limit_event"`) with `rate_limit_info: { status: "allowed" | "allowed_warning" | "rejected", resetsAt?, utilization?, … }` [sdk]. OpenCode also reads a `rateLimitType` field from the SDK's types and prints it with `_` turned into spaces (`claude-agent/language-model/claude-agent-error.ts`) [oc]. The docs' type doesn't list it.
- OpenCode 2.4.4 keeps the latest event and attaches it to each step's finish as `providerMetadata["claude-agent"].rateLimit`, commented "Plugins read plan usage from step metadata instead of polling Anthropic for it" (`claude-agent/language-model/convert-claude-stream.ts`) [oc]. The runner stores that under the provider's key as the step's `native` (`session/runner/publish-stream-event.ts`). It publishes it on the durable event **`session.step.ended`**, whose schema has `native` (`session/runner/step.ts`, `packages/schema/src/session-event.ts`) [oc].
- So a plugin reads `event.data.native.rateLimit` after each step. **Limits:** it is the latest event only, so one window at a time, not a fixed 5h and 7d pair. The docs say the event is "Emitted when the session encounters a rate limit" [sdk], so how often an `allowed` event arrives, and whether `utilization` is 0–1 or 0–100, are **unverified**.
- What Claude Code's statusline shows (`rate_limits.five_hour` / `seven_day` with `used_percentage` and `resets_at`, Pro/Max/Ultra only) [cc-status] is the fuller picture. The SDK's `/usage` report (`SDKUsageReport.rate_limits.limits[]` with `kind`, `percent`, `resets_at`) also exists, but only to an SDK caller that sends `/usage` as a prompt [sdk]. OpenCode doesn't, and a plugin can't reach OpenCode's SDK session.
- The other route, `GET https://api.anthropic.com/api/oauth/usage` with `anthropic-beta: oauth-2025-04-20` and the Claude OAuth bearer, is what `@slkiser/opencode-quota` uses (`dist/lib/anthropic.js`, reading `~/.claude/.credentials.json` or the macOS Keychain) [npm]. **It is not in any Anthropic doc I found**, so treat it as internal.

### In an sbx sandbox (Q2)

- The step metadata needs no request, so it works whenever `claude-agent` works. That is still open from "How does install choose agents and sign in to them?" (#58): whether the `opencode` kit ships `claude`, and how Claude Code signs in there.
- The OAuth usage endpoint: the `opencode` kit's `anthropic` credential is API-key only, injecting `x-api-key` at `api.anthropic.com`, `claude.ai` and `console.anthropic.com`, with no OAuth block [kit]. Only the `claude` kit has the Claude OAuth sentinels (`sk-ant-oat01-proxy-managed`, file `~/.claude/.credentials.json`) [claude-kit]. In an OpenCode sandbox, a Claude login would have to be made inside the sandbox, with a real token on disk. **Unverified.**

### Plugin shape (Q3)

TUI part only: `context.data.on("session.step.ended", (e) => …e.data.native?.rateLimit…)` [oc-tui, "Events"]. Keep the last value per window type and drop it after `resetsAt`, as Claude Code does [cc-status].

## Gemini through a Google AI plan

- OpenCode's `google-ai-plan` provider (`packages/core/src/plugin/provider/google-ai-plan.ts`) signs in with Google OAuth plus DPoP. It asks for the `generative-language.peruserquota` scope and rewrites calls to `…/interactions:createPerUserQuota` [oc]. Its `http.response` hook turns 402s and daily-limit 429s into a one-time message, with the reset from `Retry-After` or the message text ("You've reached today's Google AI Ultra plan usage limit … It resets in …") [oc]. **No endpoint, header or file gives used % or a reset time ahead of the limit.**
- Google's docs describe plan quotas as daily allowances that "reset each day rather than using rolling windows". They say the plan's daily quota "applies only within the Google AI Studio web interface" [g-plans]. The per-user-quota route OpenCode uses isn't in Google's public docs.
- In sbx: the kit's `google` credential is API-key only (`x-goog-api-key` at `generativelanguage.googleapis.com` and others) [kit]. A Google AI plan sign-in would have to run inside the sandbox through OpenCode's loopback redirect. **Unverified** whether that works, and whether the proxy adds `x-goog-api-key` beside the plugin's bearer when a `google` secret is set.
- Verdict: nothing to build. The 429 message is all there is.

## API keys

- OpenAI: `x-ratelimit-limit-requests`, `x-ratelimit-remaining-requests`, `x-ratelimit-reset-requests`, the same for `tokens`, and `-project-tokens` [o-rl].
- Anthropic: `anthropic-ratelimit-requests-*`, `-tokens-*`, `-input-tokens-*`, `-output-tokens-*` (`limit`, `remaining`, `reset`) [a-rl].
- Gemini: none. Limits are viewed in AI Studio [g-rl].
- These are per-minute rate limits on pay-as-you-go keys, not plan windows. A server `http.response` hook can read them; OpenAI needs `"transport": "http"` for that. They aren't worth a status line.

## Plugin mechanics (Q3)

- **Server part** runs in the OpenCode server. It has the credentials (`ctx.integration.connection.resolve`), the HTTP and WebSocket hooks (`http.response`, `experimental.ws.receive`), and the event stream (`ctx.event.subscribe`) [oc-server]. It is ordinary server-side JavaScript, so it can make its own HTTP requests, as `usage-limits.ts` does for the Console.
- **TUI part** gets the OpenCode client, typed server events (`context.data.on` / `listen`), local storage and slots [oc-tui]. Its docs give it no credential API. `context.client` "can call the connected server, including a remote server", so anything the TUI reads from local disk could belong to a different machine than the server [oc-tui].
- **Hand-off:** the server part registers an RPC (`ctx.rpc.register(Def, {get})`, with `events.emit("updated", …)` when the numbers change). The TUI calls `context.client.rpc(Def).get({})` and subscribes with `events.on("updated", …)` [oc-rpc]. `@slkiser/opencode-quota` does it this way (`rpc.register` in the server, `client.rpc(QuotaRpc)` in the TUI) [npm].
- **Slots:** `app`, `home.footer`, `home.footer.status`, `prompt.footer`, `prompt.footer.status`, `prompt.footer.file`, `session.composer.top`, `sidebar.content`, `sidebar.footer` [oc-tui]. `prompt.footer.status` is the closest to Claude's always-visible statusline. `sidebar.content` is where OpenCode's own "Limit" sits. `@slkiser/opencode-quota` appends to `prompt.footer`, `sidebar.content`, `home.footer.status`, `session.composer.top` and `app` [npm].
- **Packaging:** one package with `exports["."]` (server) and `exports["./tui"]`. The TUI needs `@opentui/core`, `@opentui/solid` and `solid-js` peers [oc-tui, "Publish and load"]. This is the new TS/JSX toolchain that "Which Claude features does OpenCode get, and how?" (#57) flagged.

## Published plugins (Q4)

Plugins built on `@opencode/plugin` target OpenCode 2. Those on `@opencode-ai/plugin` target 1.x and won't load in the kit's 2.4.4 (from each package's `package.json`) [npm].

| Package | OpenCode | ChatGPT | Claude | Google AI plan | How |
|---|---|---|---|---|---|
| `@slkiser/opencode-quota` 6.3.0 (~3.5k/week) | 2 | `wham/usage` | `api.anthropic.com/api/oauth/usage`, or the `claude` CLI; covers the `claude-agent` provider id | no (Gemini CLI Code Assist / "Google AGY" only) | Server + RPC + TUI slots, `/quota` |
| `@npv12/opencode-quota` 2.6.0 | 2 | same (fork of the above) | same | no | same |
| `@mynameistito/opencode-usage-limits` 1.3.9 | 2 | `chatgpt.com/backend-api` | no | no | TUI sidebar |
| `@tuzelko/opencode-quota` 0.5.2 | 2 | no | no | no | Kimi, Z.ai, StepFun only |
| `opencode-codex-usage-tui` 1.4.2, `opencode-usage-report` 0.6.4 | 1.x | yes | — | — | Won't load in 2.4.4 |

None reads the `claude-agent` step metadata, and none is tested under sbx's sentinel credentials. **Unverified:** whether `@slkiser/opencode-quota` works in the sandbox as is. For Claude it looks for `~/.claude/.credentials.json`, which an OpenCode sandbox doesn't have.

## To confirm on the host

1. With `sbx secret set openai --oauth`, run this in an OpenCode sandbox: `curl -s -H 'Authorization: Bearer oai-oat01-proxy-managed' https://chatgpt.com/backend-api/wham/usage`. Does it return the JSON above, or does it need `ChatGPT-Account-Id`?
2. Run a ChatGPT session with a throwaway server plugin that logs `experimental.ws.receive` frames: does a `codex.rate_limits` frame arrive?
3. Once `claude-agent` runs in a sandbox (#58), log `session.step.ended` events: how often is `native.rateLimit` present, what are its `rateLimitType` values, and is `utilization` a fraction or a percent?
4. Install `@slkiser/opencode-quota` in an OpenCode sandbox with a ChatGPT sign-in: does its sidebar show the 5h and weekly windows?
