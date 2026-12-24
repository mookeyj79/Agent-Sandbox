# Keeping OpenCode current in an sbx OpenCode sandbox

Researched 2026-12-05. Sources: the kit image `docker.io/sbx/opencode@sha256:6d197ab2…d4c3`
(pulled and run here), OpenCode source at github.com/sst/opencode (redirects to anomalyco/opencode)
commit `bd37a06be2fd7e7db39cb9ca8cfb6512785d16d9`, the npm registry, GitHub releases, and the
OpenCode update API.

## 1. How the kit installs opencode

From `docker image inspect` and `docker run --entrypoint bash` (tested):

- Image labels: `com.docker.dhi.title=OpenCode 2.x (dev)`, `com.docker.dhi.definition=image/opencode/debian-13/opencode-dev`, created 2026-12-03T05:27Z. User 1000 (`agent`, groups sudo, docker), `Entrypoint ["opencode"]`.
- Env: `OPENCODE_DISABLE_AUTOUPDATE=1`, `OPENCODE_CONFIG_CONTENT={"permission":{"*":"allow"}}`. No node, npm, bun or brew on PATH; `jq` and `curl` exist, `python3` does not.
- `/usr/local/bin/opencode` (root-owned symlink) -> `/home/agent/.opencode/bin/opencode`, a 266 MB standalone binary owned by `agent:agent`. That is exactly the layout of OpenCode's curl installer (`INSTALL_DIR=$HOME/.opencode/bin`, `https://opencode.ai/v2/install` lines 69-70). Not an npm global, not a dpkg file.
- So `agent` can replace it without sudo, and the symlink keeps pointing at the new binary.

## 2. Update mechanisms in V2 (packages/cli/src/services/updater.ts)

### `opencode upgrade [target] [--method curl|npm|pnpm|bun|yarn|vp|brew|winget]` (alias `update`)

- Method detection (`method()`): if the real path of the running binary equals `~/.opencode/bin/opencode` -> `curl`; path under `Cellar/opencode*` -> `brew`; WinGet package dir -> `winget`; otherwise if the binary sits in an `@opencode/cli` package it probes `npm list -g`, `pnpm list -g`, `bun pm ls -g`, `yarn global list`, `vp list -g`. Volta/mise-managed copies are refused with instructions.
- Latest version: `GET https://opencode.ai/update/api/<channel>/<artifact>/npm?current=<ver>` (Homebrew Core uses formulae.brew.sh). Release builds have channel `latest` (packages/script/src/index.ts). Today it returns `2.4.5`, package `@opencode/cli`. `/update/api/v2/...` returns "Artifact not found": there is no major-pinned channel.
- curl method: downloads `https://opencode.ai/v2/install` to a temp dir and runs `bash install --version <v> --no-modify-path`; the script fetches `@opencode/cli-<target>-<v>.tgz` from registry.npmjs.org and replaces `~/.opencode/bin/opencode` (also writes an `opencode2` shim). npm: `npm install --global [--prefix] <pkg>@<v>`; bun/pnpm/yarn/vp equivalents; brew: `brew upgrade`; winget: `winget upgrade --version`.
- Target must be an exact semver (`parseReleaseVersion`); no ranges or "latest 2.x". The installer also takes only an exact `--version`.
- Serialised with a file lock `cli-upgrade` (15 min wait), so concurrent upgrades are safe.
- If target equals current version it prints "skipped" and exits 0 immediately.

Tested in the kit container as `agent`, with `OPENCODE_DISABLE_AUTOUPDATE=1` still set:
`opencode upgrade` -> "Using method: curl", 2.4.4 -> 2.4.5, exit 0, 17-18 s, `opencode --version` then reports v2.4.5. No-op rerun: 0 s. Bad target `9.9.9`: exit 1. Empty target: exit 1. The env var does not block a manual upgrade.

### Background check / `update` config

- V2 config key is `update`: `"disable" | "notify" | "auto"`, default `"notify"`. V1 `autoupdate` (false/"notify"/true) is still accepted and mapped (docs content/config.mdx "Updates"; content/migrate-v1.mdx line 463; `decodePolicy`).
- Policy is read only from the global config dir files `config.json`, `opencode.json`, `opencode.jsonc` (`readPolicy`). Project config is ignored, and `OPENCODE_CONFIG_CONTENT` is not consulted.
- `OPENCODE_DISABLE_AUTOUPDATE` = `1` or `true` makes `inspect()` skip the check before the policy is read. Because the kit sets it to `1`, `"update": "auto"` does nothing unless we also unset that variable for the agent process.
- The check runs only in the default interactive command (`commands/handlers/default.ts`): at startup and then every 10 minutes, forked in the background, so the first session starts on the old version.
- Docs: "Automatic installation does not restart a running server. Restart it manually". The client resolves the background server with `mismatch: "replace"`: on next launch, a server whose version differs from the client is restarted ("Restarting background server (version mismatch)").
- Upgrading in prepare, before any opencode process has started, sidesteps all of this: the first client and server both start on the new binary.

## 3. Releases

- Latest: v2.4.5, published 2026-12-04T23:55Z (GitHub releases; npm `latest` dist-tag = 2.4.5).
- Cadence (npm `@opencode/cli` times): 25 stable releases from 2.0.30 (2026-10-15) to 2.4.5 (2026-12-04). A patch every 1-4 days, a new minor about every 1-2 weeks (2.1.0 10-20, 2.2.0 10-27, 2.3.0 11-13, 2.4.0 11-23). The kit image was rebuilt with 2.4.4 the same day 2.4.4 shipped.
- No V3 or announced breaking change found in the repo docs or recent release notes. Minor releases do change behaviour, though: 2.4.5 removed the `mcp_resilience` flag and changed default-model selection. The update API's `latest` channel would serve a 3.x as soon as it ships, with no cap.

## 4. Options

| Option | How | Cost | Risk |
|---|---|---|---|
| (a) `opencode upgrade` at prepare | `timeout 180 opencode upgrade </dev/null` as `agent` | ~18 s per new sandbox when an update exists, 0 s otherwise; needs opencode.ai and registry.npmjs.org | A future 3.x would be installed silently and could break our V2 assumptions (SQLite store, `execute.before` plugins, AGENTS.md path) |
| (b) Upgrade capped at major 2 | Resolve the newest `2.x.y` from the npm registry, then `opencode upgrade "$v"` (see below) | Same as (a) plus one registry request; ~5 lines | Low: stays in V2; minor-version changes still possible. Depends on the package name `@opencode/cli` |
| (c) Turn on autoupdate | Write `{"update":"auto"}` to `~/.config/opencode/opencode.json` and unset `OPENCODE_DISABLE_AUTOUPDATE` for the agent | No prepare cost | Runs after startup, so the first session is stale. Swaps the binary mid-session, the running server keeps the old version until restart, and there is no major cap. Worst fit |
| (d) Keep the kit pin | Do nothing | None | Version lags until Docker rebuilds the kit and we pull it, though the kit has tracked releases within a day |

Capped command, tested in the kit image (resolved 2.4.5, exit 0, 17 s):

```bash
v=$(curl -fsSL -H 'Accept: application/vnd.npm.install-v1+json' \
      https://registry.npmjs.org/@opencode%2fcli \
    | jq -r '.versions|keys[]|select(test("^2\\.[0-9]+\\.[0-9]+$"))' | sort -V | tail -1)
[ -n "$v" ] && timeout 180 opencode upgrade "$v" </dev/null >/dev/null 2>&1 \
  || echo "OpenCode upgrade skipped or failed; keeping $(opencode --version)" >&2
```

Recommendation: (b). It matches what `timeout 180 claude update` does for Claude Code, runs before any
opencode process so no restart is needed, uses OpenCode's own curl path as `agent` without sudo,
and keeps us on V2 until we choose to move to V3. Treat failure as non-fatal and keep the kit's version.
Moving the cap to a new major is a single edit in the regex.
