# OpenCode: where it keeps state, and what can match Claude's features

Research for #52 (map #50). Answers, for OpenCode on Linux: where sessions, config, skills and
credentials live; how sessions are keyed and resumed; which instruction files load; and what
OpenCode offers in place of each Claude feature this repo relies on (history store, earlier
sessions, statusline, `guard-rm.py` hook, skills, user-level CLAUDE.md guidance).

**Sources.** The sst/opencode repo at commit `39ae459` (2026-12-04, `package.json` version
**2.4.4**, i.e. OpenCode V2), both its source and the opencode.ai docs it builds
(`services/site/src/docs/content/`). Paths below are in that repo. Anything marked
**unverified** wasn't checked against a running OpenCode or a real sbx `opencode` sandbox.

> **Version caveat.** V2 changed storage, plugins and TUI config from V1 (`migrate-v1.mdx`,
> "Breaking changes"). Everything here is V2. Which version sbx's `opencode` agent image
> ships is unknown: check `opencode --version` in a real sandbox (HITL, since sbx can't run in
> here) before building on these facts.

## Short answer

| Question | Answer |
|---|---|
| Sessions and history | One SQLite database, `~/.local/share/opencode/opencode.db` (+ `-wal`/`-shm`), holding **every project's** sessions, messages and parts. Not per-project files. |
| Credentials | **In the same database** (`credential` table). A legacy `~/.local/share/opencode/auth.json` is imported into it once. |
| Config | `~/.config/opencode/opencode.json(c)` (global), `/etc/opencode/` (system, wins), project `opencode.json(c)` and `.opencode/` walking up from cwd; TUI-only settings in `~/.config/opencode/cli.json`. |
| Skills | `~/.config/opencode/skills`, **`~/.claude/skills`**, `~/.agents/skills`, and project `.opencode/skills`, `.claude/skills`, `.agents/skills`. Reads Claude's `SKILL.md` format. |
| Session key | A **project ID** (hash of the git remote URL, else root commit, else directory path) plus each session's absolute **directory**. |
| Resume | `opencode -c/--continue` (latest top-level session whose directory equals cwd), `opencode -s/--session <id>` (resume, or create with that id), `--fork` (with `run`/`mini`), `opencode session list/export/import`. |
| Instructions | `~/.config/opencode/AGENTS.md`, else **`~/.claude/CLAUDE.md`**; then per directory from cwd up to the project root (or home), `AGENTS.md`, else `CLAUDE.md`; plus `instructions` in config. |
| Pre-tool hook | Server plugin hook `ctx.tool.hook("execute.before", …)`; throwing rejects the call. TypeScript, not a shell command. |
| Statusline | No shell-command statusline. A TUI plugin can claim the `prompt.footer.status` slot; the built-in sidebar already shows context % used and usage limits. |
| Architecture | Client/server: the TUI talks to a **shared background service** that owns sessions and the database and outlives the TUI. |

## On-disk locations (Linux)

All global paths come from XDG base dirs with app name `opencode`
(`packages/util/src/global-roots.ts`, `packages/util/src/global.ts`):

| Root | Default | Holds |
|---|---|---|
| data | `$XDG_DATA_HOME/opencode` = `~/.local/share/opencode` | `opencode.db`, `log/opencode.log`, `repos/`, legacy `auth.json` |
| config | `$XDG_CONFIG_HOME/opencode` = `~/.config/opencode` (override: `OPENCODE_CONFIG_DIR`) | `opencode.json(c)`, `AGENTS.md`, `skills/`, `plugins/`, `agents/`, `commands/`, `cli.json`, `service.json`, `project/<projectID>/` overlay |
| state | `~/.local/state/opencode` | `service.json` (running service registration), locks, legacy `kv.json` |
| cache | `~/.cache/opencode` | `bin/`, remote skill catalogs (`skills/<hash>`) |
| tmp | `$TMPDIR/opencode` | scratch |

`opencode debug paths [db|data|config|…]` prints each one (`packages/cli/src/commands/commands.ts`).

### Sessions and prompt history

- One database: `data/opencode.db`; `OPENCODE_DB` overrides the file (relative names resolve
  under data). Non-release channels use `opencode-<channel>.db`
  (`packages/cli/src/database-path.ts`; docs `troubleshooting.mdx`, "Service files").
- It runs in WAL mode (`packages/core/src/database/database.ts`), so a plain file copy while the
  service runs can miss recent writes in `opencode.db-wal`. Files are chmod 0600.
- Tables include `project`, `session` (with `project_id` and `directory`), `session_message`,
  `session_part`, instruction state and blobs (`packages/core/src/project/sql.ts`,
  `packages/core/src/session/sql.ts`). There's no separate prompt-history file; history is
  the messages in the DB. (TUI preferences once lived in `state/kv.json`; V2 migrates them into
  `cli.json`, `packages/cli/src/config/migrate.ts`.)
- The docs warn not to edit the DB or service files by hand; use the service commands
  (`troubleshooting.mdx`).

### Credentials

- `credential` table in the same `opencode.db` (`packages/core/src/credential/sql.ts`). On first
  open of a file database, migration `20260805200742_import_legacy_credentials` imports
  `data/auth.json` (`packages/core/src/database/migration/…`).
- `opencode auth list|login|logout|export|import|switch`; `auth export` prints secrets as JSON,
  `auth import` takes it back (`commands.ts`).
- Providers can also take keys from env vars (`{env:ANTHROPIC_API_KEY}` substitution, or the
  provider's `env` list), `{file:…}`, AWS/GCP credential chains (`providers.mdx`, `config.mdx`).

**Consequence:** copying `opencode.db` to the history store copies credentials with it.

### Config

From `packages/core/src/config/discovery.ts` and `config.mdx` "Locations":

1. `~/.config/opencode/opencode.json(c)` (global; `update` setting only honoured here).
2. Direct `opencode.json(c)` files from the farthest ancestor of cwd to the closest.
3. `.opencode/opencode.json(c)` in the same order (every `.opencode` beats every direct file).
4. `~/.config/opencode/project/<projectID>/` personal overlay (`ConfigDiscovery.overlay`).
5. `/etc/opencode/` (system; highest precedence; also loads its `agents/ commands/ skills/ plugins/`).

The terminal client has its own global `~/.config/opencode/cli.json` (keybinds, TUI plugins),
which the service doesn't read (`migrate-v1.mdx`, "Terminal client configuration").

## How sessions are keyed

`packages/core/src/project.ts` (`gitDiscover`, `resolve`, `directoryID`):

- **Project ID** for a git repo = first of: `Hash.fast("git-remote:" + host/path)` of the
  `origin` remote; an ID cached in `<git common dir>/opencode`; the repo's root commit SHA;
  else `Hash.fast("directory:" + canonical path)`. Non-git folders use the directory hash.
  Worktrees of one repo share the main worktree's project.
- **Session** rows carry `project_id` **and** `directory` (absolute path).
- `opencode session list` lists top-level sessions **in the current project**.
- `--continue` picks the newest top-level, unarchived session whose `directory` **exactly
  equals** the resolved cwd (`latestSession` in `packages/cli/src/session-target.ts`).

So unlike Claude (one `~/.claude/projects/<encoded-path>/` folder per path), the key is a
DB-wide project ID plus a directory column. The sandbox must mount the project at the same
absolute path every time for `--continue` to find it; a git remote makes the project ID
stable even if the path changes.

## How sessions are resumed

Root command flags (`packages/cli/src/commands/commands.ts`, `Root`):

| Flag | Effect |
|---|---|
| `-c, --continue` | Continue the last session in this directory. |
| `-s, --session <id>` | Continue that session, **or create one with that id** if it doesn't exist. |
| `-p, --prompt <text>` | Initial prompt. |
| `[directory]` | Start in another directory. |

`opencode run` and `opencode mini` take `--continue`, `--session` and `--fork` (fork the chosen
session instead of appending). `opencode session list|delete|export [--sanitize]|import <file|url>
[--directory]` manage sessions as JSON. There's no `--resume` picker flag; the TUI has its own
session list.

## Instruction files

`packages/core/src/config/plugin/instruction.ts`, `packages/core/src/instruction-discovery.ts`,
docs `instructions.mdx`:

- **Global**: `~/.config/opencode/AGENTS.md`; if it's missing, **`~/.claude/CLAUDE.md`**. Only one
  of the two loads.
- **Project**: every directory from cwd up to home (if cwd is under home) or the project root
  (otherwise), `AGENTS.md`, or `CLAUDE.md` where that directory has no `AGENTS.md`. Global loads
  first, then nearest to farthest.
- **Nested**: `AGENTS.md`/`CLAUDE.md` below cwd load lazily when the agent reads that area.
- **Configured**: the `instructions` array (paths, globs, `~/` paths, URLs) loads after those.
- **Live updates**: edits to global or upward files are picked up before the next model request.
- **Switches**: `OPENCODE_DISABLE_CLAUDE_CODE_PROMPT=1` skips every `CLAUDE.md`;
  `OPENCODE_DISABLE_CLAUDE_CODE=1` also skips `.claude` skills; `OPENCODE_DISABLE_PROJECT_CONFIG=1`
  skips project discovery. These are read by the **server** at start; for the background service
  set them with `opencode service set env` + `opencode service restart`.

## Skills

`packages/core/src/config/plugin/skill.ts` (`Plugin`, `CompatibilityPlugin`), docs `skills.mdx`:

| Scope | Sources |
|---|---|
| Global | `~/.config/opencode/skills` (also `skill/`), `/etc/opencode/skills` |
| Global compatibility | **`~/.claude/skills`**, `~/.agents/skills` |
| Project (cwd up to `/`) | `.opencode/skills` |
| Project compatibility | `.claude/skills`, `.agents/skills` |
| Configured | `skills` array: local dirs or HTTP catalogs |

Format: `<id>/SKILL.md` with `name`/`description` front matter (Claude's format), or a flat
`skills/<name>.md`. Hidden dirs and `node_modules` skipped; depth limit 6. Directories are
watched and rescanned on change. The agent loads a skill on demand with the `skill` tool.

## Hooks and plugins

Docs `plugins.mdx`, `build/plugins/server.mdx`; `packages/plugin/src/promise/tool.ts`,
`packages/plugin/src/promise/adapter.ts`:

- Server plugins load from the `plugins` array in any `opencode.json(c)`, and from `.ts`/`.js`
  files or package dirs in `~/.config/opencode/plugins/` (also `plugin/`) and every discovered
  `.opencode/plugins/` (`packages/core/src/plugin/source-directory.ts`).
- `ctx.tool.hook("execute.before", event => …)` runs before every tool call with `event.tool`,
  `event.input`, `sessionID`, `agent`. It can rewrite `tool`/`input`; **throwing rejects that
  call** ("Only execute.before may reject a call", `adapter.ts`). `execute.after` can edit results.
- The shell tool's name is `shell` and its input is `{ command, workdir? }`
  (`packages/core/src/tool/plugin/shell.ts`).
- There's no config-level "run this shell command as a hook" like Claude's `settings.json`
  hooks. V1 plugins (`"tool.execute.before"`) don't run in V2.
- Other hook points include `session.hook("context" | "retry" | "experimental.idle")`.

## Statusline

- No equivalent of Claude's `statusLine` shell command; nothing in config or the CLI schema.
- TUI plugins (the `./tui` entry of a plugin package, configured in `cli.json` `plugins`) can
  insert or replace JSX in slots: `app`, `home.footer(.status)`, `prompt.footer(.status|.file)`,
  `session.composer.top`, `sidebar.content`, `sidebar.footer` (`packages/plugin/src/tui/context.ts`,
  `build/plugins/cli.mdx`). They get the OpenCode client, cached session data and theme.
- Built in already: the sidebar shows context "% used" and a usage-limit "Limit" line
  (`packages/tui/src/feature-plugins/sidebar/context.tsx`, `limit.tsx`).

## Earlier sessions

There's no transcript folder to mount. Options in V2:

- The agent can run `opencode session list` / `session export <id>` from its shell, or query a
  read-only copy of another DB with `sqlite3` (if installed).
- A built-in session search tool (`session.search`, scope `project` or `all`, plus
  `session.read`) exists, but its index build is behind the `sqlite_fts` flag
  (`packages/core/src/tool/plugin/session-search.ts`, `config/plugin/session-search.ts`), and it
  only searches the one database it runs on.

## Per-feature verdicts

| Claude feature (this repo) | OpenCode equivalent | Port? | How |
|---|---|---|---|
| History store: save `~/.claude/projects/<key>` on close, restore on prepare, so `--resume` works | `opencode.db` (all projects + credentials) | **Feasible, different shape** | Keep one DB per project key in the store. On close: `opencode service stop` (flushes WAL), then copy `opencode.db` (or `sqlite3 … ".backup"` / `VACUUM INTO` while running). On prepare: copy it back to `~/.local/share/opencode/` (or set `OPENCODE_DB`) **before** the first `opencode` starts the service. Each sandbox has one project, so a per-project DB stays small. Alternative: `opencode session export`/`import` per session as JSON (portable and carries no credentials, but more steps, and whether import round-trips everything is unverified). |
| `--resume` / `--continue` across sandboxes | `-c`, `-s <id>`, TUI session list | **Yes** | Works once the DB is restored, provided the project is mounted at the same absolute path (`--continue` matches `directory` exactly). |
| Credentials surviving sandboxes | `credential` table in the DB | **Decide** | Saving the DB saves secrets into the history store (0600 on disk inside; check host perms). Or strip them (`DELETE FROM credential` on the saved copy) and rely on env keys / sbx's own auth. How sbx's `opencode` agent authenticates is unknown (HITL). |
| Earlier sessions (read-only mounts of other projects' history) | none as files | **Partial** | Mount other projects' saved DBs read-only and tell the agent to query them with `sqlite3` (install it) or `opencode session export` against `OPENCODE_DB=<copy>` (unverified whether a read-only DB opens; WAL needs write access to the dir, so copy first). Native `session.search` covers only the live DB and is flag-gated. |
| `sandbox/statusline.sh` | TUI plugin slot; built-in context % and limits in sidebar | **Partial** | Built-ins already cover context % and limits. To match the one-line format, write a small TUI plugin (TS/JSX) claiming `prompt.footer.status`, installed via `cli.json`. Not a port of the bash script; Claude's 5h/7d rate-limit fields have no OpenCode source unless the provider exposes limits. |
| `sandbox/guard-rm.py` PreToolUse hook | `execute.before` server plugin | **Yes** | Drop a plugin in `~/.config/opencode/plugins/guard-rm.ts`: on `event.tool === "shell"`, spawn `python3 guard-rm.py` with Claude-shaped JSON (`{tool_input:{command}, cwd: workdir ?? project}`) and `CLAUDE_PROJECT_DIR` set; on exit 2 throw an Error with its stderr. Reuses the Python logic unchanged. Verify the thrown message reaches the model (unverified). |
| Skills (`sbx skills add`, repo `skills/`) | Reads `~/.claude/skills` and `~/.agents/skills` natively | **Yes, likely free** | If sbx installs skills into `~/.claude/skills` in an opencode sandbox too, OpenCode picks them up as is. Otherwise copy or symlink into `~/.config/opencode/skills`. Where `sbx skills add` puts files for the `opencode` agent is unknown (HITL). |
| User-level CLAUDE.md guidance (`setup.sh` appends sections, dedupes) | `~/.config/opencode/AGENTS.md`, else `~/.claude/CLAUDE.md` | **Yes** | Write the same guidance to `~/.config/opencode/AGENTS.md`. If the image already has one, append to it (it hides `~/.claude/CLAUDE.md`). If it doesn't, appending to `~/.claude/CLAUDE.md` also works but is fragile. Reword Claude-specific lines (`claude --resume`, `~/.claude/projects/`, the hook's `! rm -rf` advice: OpenCode's shell escape may differ, unverified). |
| `settings.json` env and flags `setup.sh` writes | `opencode.json(c)`; `opencode service set env` for env read by the server | **Yes** | Write `~/.config/opencode/opencode.jsonc` in prepare; set `"update": "disable"` or `"notify"` (Claude path runs `claude update`; OpenCode's auto-install doesn't restart a running server). |
| Close/sweep must capture everything | Background service outlives the TUI | **Needs care** | Before saving, stop the service (`opencode service stop`) so the DB is checkpointed and no writer remains. |

## Open questions (HITL, need a real sbx `opencode` sandbox)

1. Which OpenCode version the sbx image ships (V1 vs V2 changes everything above).
2. How sbx authenticates OpenCode (env keys, proxy-injected, or `opencode auth` into the DB).
3. Where `sbx skills add` installs skills for the `opencode` agent.
4. What the image already puts in `~/.config/opencode/` and `~/.claude/` (an existing global
   `AGENTS.md` hides `~/.claude/CLAUDE.md`).
5. Whether the project mounts at the same absolute path as for Claude (needed for `--continue`).
6. Whether the background service starts inside the sandbox on first `opencode` and how it
   behaves when the sandbox stops (WAL checkpoint).
