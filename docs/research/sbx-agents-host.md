# Other sbx agents: raw host output

Captured for "Check the other sbx agents on the host" (#66, map #50) on Windows with sbx v0.55.0, running `sbx-agents-host/run-tests.ps1 -ProbeOnly`: no sign-in, no agent sessions. Each agent got a throwaway project, a sandbox as sbx makes it (probed), then a second create adding `<store>:/home/agent/.agents/skills:ro`. The probe script is `sbx-agents-host/probe.sh`.


2026-12-04T19:40:30.7208229-06:00, Microsoft Windows 10.0.26200, PowerShell 7.7.0

## sbx itself

#### sbx version

```
> sbx version
sbx version v0.55.0 4e3a1998da25c1634f14e4c6ddc6ccefc9904449 (build 46438929366.1)
(exit 0)
```

#### sbx secret ls

```
> sbx secret ls
SCOPE                                   TYPE      NAME        SECRET
(global)                                service   github      (stored)
<a-sandbox>                               service   github      (stored)
(global)                                service   anthropic   (oauth configured)
(global)                                service   openai      (oauth configured)
(exit 0)
```

#### sbx create --help

```
> sbx create --help
Description:
  Create a sandbox with access to a host workspace for an agent.

  The first positional argument may be a built-in agent name or a sandbox kit
  reference. Sandbox kit references may be local directories, ZIP files, git
  repositories, or OCI references. Relative local references must be explicit
  paths such as ./my-kit or ../my-kit.zip. A kit.shortcuts.<agent> setting
  (sbx settings set kit.shortcuts.claude myorg/claude:latest) makes that agent name
  resolve to the configured kit reference instead for local sandboxes; cloud
  sandboxes ignore it.

  Omit the path to create a sandbox without a workspace bind mount: the agent
  then works in the container's own filesystem instead of on your files.

  Use "sbx run --name SANDBOX" to attach to the agent after creation.

  Available agents: claude, codex, copilot, cursor, devin, docker-agent, droid, kiro, opencode, shell

  With --cloud:
  Create a cloud sandbox for an agent.

  Cloud sandboxes have no host workspace, so no path follows the agent. Sizing
  comes from --cpus and --memory and must land on a billable shape; without them
  a cloud sandbox gets 2 CPUs and 4 GiB. A template named with -t / --template
  must already exist in the cloud registry.

  Cloud sandboxes use cloud network policies. Host network and HTTP policies
  do not apply. Set cloud account defaults with
  "sbx --cloud policy init <allow-all|balanced|deny-all>".

  After creation, use "sbx --cloud attach SANDBOX" with the sandbox ID printed
  by create to attach to the agent.

Usage:
  sbx create AGENT|SANDBOX_KIT [PATH...] [flags]

Examples:
  # Create a sandbox for Claude in the current directory
  sbx create claude .

  # Create a sandbox with a custom name
  sbx create --name my-project claude /path/to/project

  # Create with additional read-only workspaces
  sbx create claude . /path/to/docs:ro

  # Mount an additional workspace at a chosen path inside the sandbox
  sbx create claude . /path/to/data:/workspace/data

  # Create without a workspace bind mount
  sbx create claude

  # Create from a local sandbox kit
  sbx create ../path/to/my-agent/

  # Add a mixin from a local directory or ZIP file
  sbx create claude --kit ./my-mixin/
  sbx create claude --kit ./my-mixin.zip

  # Add a mixin from Docker Hub
  sbx create claude --kit org/my-mixin:latest

  # Add a mixin from an OCI reference
  sbx create claude --kit ghcr.io/org/my-mixin:latest

  # Add a mixin from a git repository (git+https:// or git+ssh://, optionally pinned to a ref and/or subdirectory)
  sbx create claude --kit "git+https://github.com/org/repo.git#ref=v1.0&dir=mixins/foo"

  # Run the agent on an in-container clone of the host repo; fetch its commits with git fetch sandbox-<name>
  sbx create --clone claude .

  # Create a cloud sandbox for claude
  sbx --cloud create claude

  # Create a named cloud sandbox with a mixin baked in
  sbx --cloud create --name my-project claude --kit ./my-mixin/

  # Create from a template that already exists in the cloud registry
  sbx --cloud create -t TEMPLATE

Flags:
      --allow-network strings       Network pattern to allow for cloud sandbox egress (cloud only; can be specified multiple times)
      --clone                       Run the agent on a private in-container clone of the host Git repository (mounted read-only) instead of bind-mounting the workspace; the agent's commits are accessible via the sandbox-<name> git remote on the host
      --cpus int                    Number of CPUs to allocate to the sandbox (0 = auto: all host CPUs, at most 16 on Linux arm64)
      --deny-network strings        Add a per-sandbox network deny rule at creation time. Can be specified multiple times. The rule applies only to the new sandbox and can be listed or removed later with 'sbx policy ls <NAME>' or 'sbx policy rm network --sandbox <NAME> --resource <HOST>'. Safe under centralized governance because a local deny can only narrow, never widen, egress.
  -e, --env stringArray             Set an environment variable in the sandbox (can be repeated): KEY=VALUE, or a bare KEY to take the value from the current environment
      --env-file stringArray        Read environment variables from a file (can be repeated). --env wins over any file; a later file wins over an earlier one
  -h, --help                        help for create
      --image-ref string            OCI image reference for inline-mode cloud create (mutually exclusive with --template; requires --cpus and --memory)
      --kit strings                 (Experimental) Additional kit reference (must be a mixin; directory, ZIP, git, or OCI). Can be specified multiple times
      --kit-arg stringArray         (Experimental) Value for an argument the kit declares, as name=value for every kit or kit.name=value for one (can be repeated)
      --kit-args-file stringArray   (Experimental) File of name=value kit arguments, one per line (can be repeated); --kit-arg overrides
  -m, --memory string               Memory limit in binary units (e.g., 512m, 8g). Minimum: 512 MiB. Default: 50% of host memory, clamped to 512 MiB–32 GiB. Maximum: host memory. Warns above 75% of host memory
      --mount stringArray           Bind a host directory to a kit host-mount@1 path (can be repeated): HOST:SANDBOX_PATH. Can only be used when creating a new sandbox.
      --name string                 Name for the sandbox (default: <agent>-<workdir>; 2–63 ASCII letters, numbers, hyphens or periods; each dot-separated part must start and end with a letter or number; periods are rejected with --cloud; 'default' is reserved; on Windows, device names such as 'con' are also reserved)
      --no-progress                 Suppress progress output
      --on-timeout string           What happens when --ttl lapses: 'stop' stops the sandbox in place so it can be started again later, 'restart' keeps it running by stopping and immediately starting it, or 'delete' removes it. Omit the flag and the server stops the sandbox when it can be started again later, and deletes it otherwise. With 'restart' a supplied --ttl must be at least 1h (cloud only).
      --page-size string            Guest kernel page size: 4k, 16k or 64k. Default: the host page size when that kernel is installed, else 4k
      --platform string             Target platform: linux/amd64 or linux/arm64 (cloud only). With --image-ref, omitting it lets the server resolve the platform from the image and the CLI sends the local CPU as a hint for multi-platform images. With --template, omitting it inherits the template platform. With a sandbox kit, the kit's template is built for this platform and cached apart from other platforms; omitting it keeps the server's choice.
      --profile string              Governance profile to assign to the sandbox
  -p, --publish stringArray         Publish a sandbox port to the host (can be repeated): [[HOST_IP:]HOST_PORT:]SANDBOX_PORT[/PROTOCOL]
      --pull string                 Image pull policy (always|missing|never; default: never for saved local snapshots, missing for v3 kit compositions, otherwise always)
      --skills string               Shared skills store mode for the agent's skills directory (e.g. ~/.claude/skills): off, readonly (store linked in read-only, directory stays writable), or readwrite (store mounted over it, writes are shared). Default: readonly, or the configured skills.defaultMode setting.
      --static-mcp strings          MCP server names that form the sandbox's fixed (static) MCP set. Accepts a comma-separated list (--static-mcp notion,atlassian), repeated flags (--static-mcp notion --static-mcp atlassian), or a mix; all forms accumulate into the same set. Use none for a static set with no servers, local sandboxes only. The set is chosen once at creation time. Local sandboxes take names registered with 'sbx mcp add'. Cloud sandboxes resolve names on the cloud MCP gateway.
  -t, --template string             Container image to use for the sandbox (default: agent-specific image)
      --ttl duration                Cloud sandbox time-to-live before it times out (e.g. 30m, 2h, 1h30m; units are case-insensitive), up to your account's maximum, or 'none' for a sandbox with no deadline. 'none' needs an account that allows it and --on-timeout stop, which it selects when the flag is omitted (cloud only; default: server-side)
  -v, --volume stringArray          (Experimental) Attach an existing persistent volume, NAME:MOUNTPATH (cloud only, experimental; repeatable)

Global Flags:
      --cloud      Dispatch to Docker Cloud Sandboxes API instead of local sandboxd (supported by a growing set of verbs — run 'sbx --cloud --help' for the current list)
  -D, --debug      Enable debug logging
      --no-input   Never prompt; commands that need an answer fail with the command to run instead
(exit 0)
```

#### sbx exec --help

```
> sbx exec --help
Description:
  Execute a command in a sandbox. If the sandbox is stopped, it is started first. Or — with --cloud — the cloud sandbox
  ID (sbx_*) or name from "sbx --cloud ls". --user and --no-progress are not supported with --cloud.
  Exec sessions cannot detach; --detach-keys is not supported.

  Exit status is that of the command. sbx exits 125 if it could not run the command,
  for example because the sandbox does not exist. A missing command exits 127,
  unless a cloud backend reports it as an error rather than a status, which exits 125.

Usage:
  sbx exec [flags] SANDBOX COMMAND [ARG...]

Examples:
  # Open a shell inside a sandbox
  sbx exec -it my-sandbox bash

  # Run as root
  sbx exec -u root my-sandbox apt-get update

  # Cloud: run a command in a cloud sandbox by ID or name
  sbx --cloud exec -it sbx_abc123 bash
  sbx --cloud exec -it claude/my-sandbox bash

Flags:
  -e, --env stringArray        Set environment variables
      --env-file stringArray   Read in a file of environment variables
  -h, --help                   help for exec
  -i, --interactive            Keep STDIN open even if not attached
      --no-progress            Suppress progress output
  -t, --tty                    Allocate a pseudo-TTY
  -u, --user string            Username or UID (format: <name|uid>[:<group|gid>])
  -w, --workdir string         Working directory inside the container

Global Flags:
      --cloud      Dispatch to Docker Cloud Sandboxes API instead of local sandboxd (supported by a growing set of verbs — run 'sbx --cloud --help' for the current list)
  -D, --debug      Enable debug logging
      --no-input   Never prompt; commands that need an answer fail with the command to run instead
(exit 0)
```

#### skills store

```
Store: C:\Users\<user>\AppData\Local\DockerSandboxes\sandboxes\state\agent-skills (exists: True)
Skills listed: 123 lines
```

## codex

Probe only, no sign-in.

#### codex 1. create, no extra mount

```
> sbx create --no-input --name t-codex-1 codex D:\Dev\AI-Environment\Claude-Sandbox\agent-test\ws\codex\project
  ○ codex — now ships as a kit; resolving docker.io/sbx/codex:latest

SANDBOX
  Name:       t-codex-1
  Agent:      codex
  Kit:        docker.io/sbx/codex@sha256:08ea28243369deca28fc2328a975ef3638605969ca4e2983f586ecc45434f7ed
  Workspace:  D:\Dev\AI-Environment\Claude-Sandbox\agent-test\ws\codex\project → /d/Dev/AI-Environment/Claude-Sandbox/agent-test/ws/codex/project (rw)
  Skills:     122 entries · read-only
    Source:   C:\Users\<user>\AppData\Local\DockerSandboxes\sandboxes\state\agent-skills
    Target:   /home/agent/.agents/skills
  Image:      docker.io/sbx/codex@sha256:08ea28243369deca28fc2328a975ef3638605969ca4e2983f586ecc45434f7ed
  CPU:        8
  Memory:     7.9 GiB

IMAGE
  ○ image — checking…
  ✓ image — ready
  ✓ OpenAI — using stored OAuth credentials

AGENT
  ✓ assembled kit image ready (cached)

  ✓ Created sandbox t-codex-1
(exit 0)
```

#### codex 2. sbx ls --json

```
{
  "name": "t-codex-1",
  "id": "56e6202f-84fb-421c-83bb-7afe06687ae5",
  "agent": "codex",
  "status": "running",
  "last_used_at": "2026-12-05T01:40:38.5643608Z",
  "mounts": [
    "D:\\Dev\\AI-Environment\\Claude-Sandbox\\agent-test\\ws\\codex\\project:/d/Dev/AI-Environment/Claude-Sandbox/agent-test/ws/codex/project",
    "C:\\Users\\<user>\\AppData\\Local\\DockerSandboxes\\sandboxes\\state\\agent-skills:/home/agent/.agents/skills:ro"
  ],
  "workspaces": [
    "D:\\Dev\\AI-Environment\\Claude-Sandbox\\agent-test\\ws\\codex\\project"
  ],
  "created_at": "2026-12-05T01:40:35Z"
}
```

#### codex probe (project at /d/Dev/AI-Environment/Claude-Sandbox/agent-test/ws/codex/project)

```
> sbx exec t-codex-1 bash /d/Dev/AI-Environment/Claude-Sandbox/agent-test/ws/codex/project/.t/probe.sh codex /d/Dev/AI-Environment/Claude-Sandbox/agent-test/ws/codex/project

### identity and paths
user=agent uid=1000 HOME=/home/agent
exec cwd=/d/Dev/AI-Environment/Claude-Sandbox/agent-test/ws/codex/project
project=/d/Dev/AI-Environment/Claude-Sandbox/agent-test/ws/codex/project
PATH=/home/agent/.local/bin:/opt/python/bin:/go/bin:/usr/local/go/bin:/usr/local/share/npm-global/bin:/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin

### binaries
codex          /home/agent/.local/bin/codex -> /home/agent/.codex/packages/standalone/releases/0.174.0-x86_64-unknown-linux-musl/bin/codex
copilot        -
cursor-agent   -
agent          -
cursor         -
devin          -
devin-cli      -
docker-agent   -
droid          -
kiro           -
kiro-cli       -
python3        /usr/bin/python3 -> /usr/bin/python3.14
python         /usr/bin/python -> /usr/bin/python3.14
pip            /usr/bin/pip
uv             /usr/bin/uv
gh             /usr/bin/gh
git            /usr/bin/git
jq             /usr/bin/jq
node           -

### versions
$ codex --version
codex-cli 0.174.0
$ python3 --version
Python 3.14.10

### codex --help
Codex CLI

If no subcommand is specified, options will be forwarded to the interactive CLI.

Usage: codex [OPTIONS] [PROMPT]
       codex [OPTIONS] <COMMAND> [ARGS]

Commands:
  agents            Open the agent command center to browse and switch sessions
  exec              Run Codex non-interactively [aliases: e]
  review            Run a code review non-interactively
  login             Manage login
  logout            Remove stored authentication credentials
  mcp               Manage external MCP servers for Codex
  plugin            Manage Codex plugins
  app-server        [experimental] Run the app server or related tooling
  remote-control    [experimental] Manage the app-server daemon with remote control enabled
  completion        Generate shell completion scripts
  update            Update Codex to the latest version
  doctor            Diagnose local Codex installation, config, auth, and runtime health
  sandbox           Run commands within a Codex-provided sandbox
  debug             Debugging tools
  apply             Apply the latest diff produced by Codex agent as a `git apply` to your local
                    working tree [aliases: a]
  resume            Resume a previous interactive session (picker by default; use --last to continue
                    the most recent)
  queue             Queue a message for an existing session
  archive           Archive a saved session by id or session name
  delete            Permanently delete a saved session by id or session name
  migrate-rollouts  Inspect or migrate legacy local sessions to paginated thread history
  migrate-nfs-db    [experimental] Migrate configured SQLite databases to DELETE mode in place
  unarchive         Unarchive a saved session by id or session name
  fork              Fork a previous interactive session (picker by default; use --last to fork the
                    most recent)
  cloud             [EXPERIMENTAL] Browse tasks from Codex Cloud and apply changes locally
  exec-server       [EXPERIMENTAL] Run the standalone exec-server service
  features          Inspect feature flags
  help              Print this message or the help of the given subcommand(s)

Arguments:
  [PROMPT]
          Optional user prompt to start the session

Options:
  -c, --config <key=value>
          Override a configuration value that would otherwise be loaded from `~/.codex/config.toml`.
          Use a dotted path (`foo.bar.baz`) to override nested values. The `value` portion is parsed
          as TOML. If it fails to parse as TOML, the raw string is used as a literal.
          
          Examples: - `-c model="o3"` - `-c 'sandbox_permissions=["disk-full-read-access"]'` - `-c
          shell_environment_policy.inherit=all`

      --enable <FEATURE>
          Enable a feature (repeatable). Equivalent to `-c features.<name>=true`

      --disable <FEATURE>
          Disable a feature (repeatable). Equivalent to `-c features.<name>=false`

      --remote <ADDR>
          Connect the TUI to a remote app server endpoint.
          
          Accepted forms: `ws://host:port`, `wss://host:port`, `unix://`, or `unix://PATH`.

      --remote-auth-token-env <ENV_VAR>
          Name of the environment variable containing the bearer token to send to a remote app
          server websocket

      --strict-config
          Error out when config.toml contains fields that are not recognized by this version of
          Codex

      --cloud
          Open the session on Codex Cloud

      --env <ENV_ID>
          Use this saved Cloud environment when starting a thread with --cloud

  -i, --image <FILE>...
          Optional image(s) to attach to the initial prompt


### environment (names only)
CODEX_HOME
CODEX_MODEL
CODEX_REASONING_EFFORT
GH_TOKEN
HTTPS_PROXY
HTTP_PROXY
NODE_USE_ENV_PROXY
NO_PROXY
OPENAI_API_KEY
PROXY_CA_CERT_B64
SBX_AGENT
SBX_CRED_OPENAI_MODE
WORKSPACE_DIR
http_proxy
https_proxy
no_proxy

### mounts under /home/agent and the project
/home/agent/.agents/skills virtiofs ro,nosuid,nodev,relatime
/d/Dev/AI-Environment/Claude-Sandbox/agent-test/ws/codex/project virtiofs rw,nosuid,nodev,relatime

### skills folders
/home/agent/.agents/skills: present, 122 entries, 122 SKILL.md readable (following links)
drwxr-xr-x 1 agent agent 49152 Dec  4 14:17 .
drwxr-xr-t 3 root  root   4096 Dec  5 01:40 ..
drwxr-xr-x 1 agent agent     0 Dec  4 14:17 ai-behavior-trees-utility-ai
/home/agent/.claude/skills: missing
/home/agent/.codex/skills: missing
/home/agent/.copilot/skills: missing
/home/agent/.cursor/skills: missing
/home/agent/.factory/skills: missing
/home/agent/.kiro/skills: missing
/home/agent/.config/devin/skills: missing
/home/agent/.config/opencode/skills: missing

### guidance files (AGENTS.md, KIRO.md, CLAUDE.md, copilot-instructions.md, steering)
== /home/agent/.codex/AGENTS.md (19768 bytes), first lines:
<!-- sbx:guidance start -->
## Environment Persistence


### project folder and its parent, as seen inside
total 9
drwxr-xr-x 1 agent agent    0 Dec  5 01:40 .
drwxr-xr-t 3 root  root  4096 Dec  5 01:40 ..
drwxr-xr-x 1 agent agent 4096 Dec  5 01:40 .git
drwxr-xr-x 1 agent agent    0 Dec  5 01:40 .t
-rwxrwxrwx 1 agent agent   45 Dec  5 01:40 README.md
total 8
drwxr-xr-t 3 root  root  4096 Dec  5 01:40 .
drwxr-xr-t 3 root  root  4096 Dec  5 01:40 ..
drwxr-xr-x 1 agent agent    0 Dec  5 01:40 project

### agent config files (no credentials)
== /home/agent/.codex/config.toml
approval_policy = "never"
sandbox_mode = "danger-full-access"
mcp_oauth_credentials_store = "file"
# Turn-complete hook for the desktop app (see /usr/local/bin/sbx-codex-hook):
# raises the desktop notification and forwards the session's model,
# effort, token usage and git state read from this thread's rollout
# file. `notify` is top-level and needs no hook trust; Codex spawns
# it fire-and-forget with the event JSON as the last argument, and
# the script is a silent no-op when no desktop server is loaded.
notify = ["/usr/local/bin/sbx-codex-hook", "codex"]
forced_login_method = "api"

model_provider = "sandboxd"

[model_providers.sandboxd]
name = "Sandbox Proxy"
base_url = "https://chatgpt.com/backend-api/codex"
experimental_bearer_token = "oai-oat01-proxy-managed"
requires_openai_auth = false

[projects."/d/Dev/AI-Environment/Claude-Sandbox/agent-test/ws/codex/project"]
trust_level = "trusted"

[mcp_servers.mcp-gateway]
url = "http://mcp-gateway.docker.internal/mcp"
http_headers = { Authorization = "Bearer proxy-managed" }

### agent state folders
== ls /home/agent/.codex
AGENTS.md
auth.json
config.toml
kits-agent-context
packages
tmp

### GitHub from inside
$ gh auth status
github.com
  ✓ Logged in to github.com account mookeyj79 (GH_TOKEN)
  - Active account: true
  - Git operations protocol: https
  - Token: gho_************************************
  - Token scopes: 'gist', 'read:org', 'repo', 'workflow'
$ git config --get-regexp credential
$ curl api.github.com
200
$ git ls-remote (read)
e3cdfb0c8dbd67715eccfe49524b0699b9cb35e2	HEAD
$ git push --dry-run (authenticates, changes nothing)
To https://github.com/mookeyj79/Claude-Sandbox
 * [new branch]      HEAD -> agent-test-dry-run
(exit 0)
```

#### codex 5. host: written beside the project

```
New in D:\Dev\AI-Environment\Claude-Sandbox\agent-test\ws\codex outside project: nothing
Project top level: .git, .t, README.md
```

#### codex 3. create with the store at ~/.agents/skills

```
> sbx create --no-input --name t-codex-2 codex D:\Dev\AI-Environment\Claude-Sandbox\agent-test\ws\codex\project C:\Users\<user>\AppData\Local\DockerSandboxes\sandboxes\state\agent-skills:/home/agent/.agents/skills:ro
  ○ codex — now ships as a kit; resolving docker.io/sbx/codex:latest

SANDBOX
  Name:       t-codex-2
  Agent:      codex
  Kit:        docker.io/sbx/codex@sha256:08ea28243369deca28fc2328a975ef3638605969ca4e2983f586ecc45434f7ed
  Workspace:  D:\Dev\AI-Environment\Claude-Sandbox\agent-test\ws\codex\project → /d/Dev/AI-Environment/Claude-Sandbox/agent-test/ws/codex/project (rw)
              C:\Users\<user>\AppData\Local\DockerSandboxes\sandboxes\state\agent-skills → /home/agent/.agents/skills (ro)
  Skills:     122 entries · read-only
    Source:   C:\Users\<user>\AppData\Local\DockerSandboxes\sandboxes\state\agent-skills
    Target:   /home/agent/.agents/skills
  Image:      docker.io/sbx/codex@sha256:08ea28243369deca28fc2328a975ef3638605969ca4e2983f586ecc45434f7ed
  CPU:        8
  Memory:     7.9 GiB

IMAGE
  ○ image — checking…
  ✓ image — ready
  ✓ OpenAI — using stored OAuth credentials
error: additional_workspaces[0].target "/home/agent/.agents/skills" is reserved by the sandbox (/home/agent/.agents/skills); choose another path
(exit 1)
```

## copilot

Probe only, no sign-in.

#### copilot 1. create, no extra mount

```
> sbx create --no-input --name t-copilot-1 copilot D:\Dev\AI-Environment\Claude-Sandbox\agent-test\ws\copilot\project
  ○ copilot — now ships as a kit; resolving docker.io/sbx/copilot:latest

SANDBOX
  Name:       t-copilot-1
  Agent:      copilot
  Kit:        docker.io/sbx/copilot@sha256:2b5769bbd524d551ce436795a1b23ea956f8c2548f65835ff28e78334f15c12b
  Workspace:  D:\Dev\AI-Environment\Claude-Sandbox\agent-test\ws\copilot\project → /d/Dev/AI-Environment/Claude-Sandbox/agent-test/ws/copilot/project (rw)
  Skills:     122 entries · linked, read-only
    Source:   C:\Users\<user>\AppData\Local\DockerSandboxes\sandboxes\state\agent-skills
    Target:   /home/agent/.copilot/skills
  Image:      docker.io/sbx/copilot@sha256:2b5769bbd524d551ce436795a1b23ea956f8c2548f65835ff28e78334f15c12b
  CPU:        8
  Memory:     7.9 GiB

IMAGE
  ○ image — checking…
  ○ image — pulling…
      2b5769bbd524 downloaded
      9bf04c8e2b0a downloaded
      4855e7679ba7 downloaded
      c0a0d575d498 downloaded
      5572d4ffff9c downloaded
      baf0eaa528c4 downloaded
      eb31034c8b50 downloaded  373.7 MB
  ✓ image — ready

  ✓ Created sandbox t-copilot-1
(exit 0)
```

#### copilot 2. sbx ls --json

```
{
  "name": "t-copilot-1",
  "id": "4278deb8-8d42-4cef-9f2f-e45ef7676dd9",
  "agent": "copilot",
  "status": "running",
  "last_used_at": "2026-12-05T01:41:45.3550923Z",
  "mounts": [
    "D:\\Dev\\AI-Environment\\Claude-Sandbox\\agent-test\\ws\\copilot\\project:/d/Dev/AI-Environment/Claude-Sandbox/agent-test/ws/copilot/project",
    "C:\\Users\\<user>\\AppData\\Local\\DockerSandboxes\\sandboxes\\state\\agent-skills:/run/sbx/skills-shared:ro"
  ],
  "workspaces": [
    "D:\\Dev\\AI-Environment\\Claude-Sandbox\\agent-test\\ws\\copilot\\project"
  ],
  "created_at": "2026-12-05T01:41:41Z"
}
```

#### copilot probe (project at /d/Dev/AI-Environment/Claude-Sandbox/agent-test/ws/copilot/project)

```
> sbx exec t-copilot-1 bash /d/Dev/AI-Environment/Claude-Sandbox/agent-test/ws/copilot/project/.t/probe.sh copilot /d/Dev/AI-Environment/Claude-Sandbox/agent-test/ws/copilot/project

### identity and paths
user=agent uid=1000 HOME=/home/agent
exec cwd=/d/Dev/AI-Environment/Claude-Sandbox/agent-test/ws/copilot/project
project=/d/Dev/AI-Environment/Claude-Sandbox/agent-test/ws/copilot/project
PATH=/home/agent/.local/bin:/opt/python/bin:/go/bin:/usr/local/go/bin:/usr/local/share/npm-global/bin:/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin

### binaries
codex          -
copilot        /home/agent/.local/bin/copilot
cursor-agent   -
agent          -
cursor         -
devin          -
devin-cli      -
docker-agent   -
droid          -
kiro           -
kiro-cli       -
python3        -
python         -
pip            -
uv             -
gh             /usr/bin/gh
git            /usr/bin/git
jq             /usr/bin/jq
node           -

### versions
$ copilot --version
GitHub Copilot CLI 1.0.121.
Run 'copilot update' to check for updates.

### copilot --help
Usage: copilot [OPTIONS] [COMMAND]

GitHub Copilot CLI - An AI-powered coding assistant.

Start an interactive session to chat with Copilot, or use -p/--prompt for
non-interactive scripting. Copilot can edit files, run shell commands, search
your codebase, and more — all with configurable permissions.

Run `copilot <command> --help` for details on any subcommand.

Commands:
  app          Open the GitHub Copilot app
  login        Authenticate with Copilot
  help         Display help information
  init         Initialize Copilot instructions
  config       Manage configuration settings
  update       Download the latest version
  version      Display version information
  workflow     Run dynamic workflows
  sessions     Manage saved sessions
  memories     Manage memories
  plugin       Manage plugins
  mcp          Manage MCP servers
  skill        Manage skills
  instruction  Inspect instruction sources
  lsp          Inspect language server configuration
  sandbox      Manage command sandboxing
  completion   Generate a shell completion script

Options:
      --acp
          Start as Agent Client Protocol server
      --add-dir <directory>
          Allow file access to a directory and load its .github/skills
          and .github/agents as trusted configuration (can be used
          multiple times). A relative path resolves against the
          session working directory (the --resume/--worktree/-C
          directory), whatever order the options appear in
      --add-github-mcp-tool <tool>
          Add a tool to enable for the GitHub MCP server instead of
          the default CLI subset (can be used multiple times). Use "*"
          for all tools.
      --add-github-mcp-toolset <toolset>
          Add a toolset to enable for the GitHub MCP server in addition
          to the default CLI subset (can be used multiple times). Use
          "default" for the server's default toolsets or "all" for all
          toolsets.
      --additional-mcp-config <json>
          Additional MCP servers configuration as JSON string or file
          path (prefix with @) (can be used multiple times; augments
          config from ~/.copilot/mcp-config.json for this session). A
          relative @ path resolves against the session working
          directory (the --resume/--worktree/-C directory) and a
          leading ~/ expands to your home directory
      --agent <agent>
          Specify a custom agent to use
      --allow-all
          Enable all permissions (equivalent to --allow-all-tools
          --allow-all-paths --allow-all-urls)
      --allow-all-mcp-server-instructions
          Include initialization instructions from all MCP servers in
          the system prompt instead of only allowlisted servers
      --allow-all-paths
          Disable file path verification and allow access to any path
      --allow-all-tools
          Allow all tools to run automatically without confirmation.
          Non-interactive mode cannot ask, so it denies tool requests
          that no allow rule (or `--assisted-approval`) approves.
          Run `copilot help environment` for what COPILOT_ALLOW_ALL
          accepts and what exact "true" grants [env: COPILOT_ALLOW_ALL=]
      --allow-all-urls
          Allow access to all URLs without confirmation
      --allow-tool [<tools>...]
          Tools the CLI has permission to use; will not prompt for
          permission. Takes rules like 'shell(npm:*)' for every npm
          command or 'write' for all file edits. Rules last for this
          run. Run `copilot help permissions` for the rule syntax
      --allow-url [<urls>...]
          Allow access to specific URLs or domains
      --assisted-approval

### environment (names only)
COPILOT_AUTO_UPDATE
COPILOT_GITHUB_TOKEN
COPILOT_KIT_MODEL
COPILOT_KIT_REASONING_EFFORT
GH_TOKEN
HTTPS_PROXY
HTTP_PROXY
NODE_USE_ENV_PROXY
NO_PROXY
PROXY_CA_CERT_B64
SBX_AGENT
SBX_CRED_COPILOT_MODE
SBX_CRED_GITHUB_MODE
WORKSPACE_DIR
http_proxy
https_proxy
no_proxy

### mounts under /home/agent and the project
/d/Dev/AI-Environment/Claude-Sandbox/agent-test/ws/copilot/project virtiofs rw,nosuid,nodev,relatime

### skills folders
/home/agent/.agents/skills: missing
/home/agent/.claude/skills: missing
/home/agent/.codex/skills: missing
/home/agent/.copilot/skills: present, 122 entries, 122 SKILL.md readable (following links)
drwxr-xr-x 2 agent agent 4096 Dec  5 01:41 .
drwxr-xr-x 4 agent agent 4096 Dec  5 01:41 ..
lrwxrwxrwx 1 agent agent   51 Dec  5 01:41 ai-behavior-trees-utility-ai -> /run/sbx/skills-shared/ai-behavior-trees-utility-ai
/home/agent/.cursor/skills: missing
/home/agent/.factory/skills: missing
/home/agent/.kiro/skills: missing
/home/agent/.config/devin/skills: missing
/home/agent/.config/opencode/skills: missing

### guidance files (AGENTS.md, KIRO.md, CLAUDE.md, copilot-instructions.md, steering)
== /d/Dev/AI-Environment/Claude-Sandbox/agent-test/ws/copilot/AGENTS.md (17263 bytes), first lines:
## Environment Persistence

This sandbox has a persistent environment file at `/etc/sandbox-persistent.sh`.

### project folder and its parent, as seen inside
total 9
drwxr-xr-x 1 agent agent    0 Dec  5 01:40 .
drwxr-xr-t 4 agent agent 4096 Dec  5 01:41 ..
drwxr-xr-x 1 agent agent 4096 Dec  5 01:40 .git
drwxr-xr-x 1 agent agent    0 Dec  5 01:40 .t
-rwxrwxrwx 1 agent agent   47 Dec  5 01:40 README.md
total 32
drwxr-xr-t 4 agent agent  4096 Dec  5 01:41 .
drwxr-xr-t 3 root  root   4096 Dec  5 01:41 ..
-rw-r--r-- 1 agent agent 17263 Dec  5 01:41 AGENTS.md
drwxr-xr-x 2 agent agent  4096 Dec  5 01:41 kits-agent-context
drwxr-xr-x 1 agent agent     0 Dec  5 01:40 project

### agent config files (no credentials)
== /home/agent/.copilot/config.json
{"trusted_folders": ["/d/Dev/AI-Environment/Claude-Sandbox/agent-test/ws/copilot/project"]}

### agent state folders
== ls /home/agent/.copilot
.mcp-config.lock
config.json
logs
mcp-config.json
skills

### GitHub from inside
$ gh auth status
github.com
  ✓ Logged in to github.com account mookeyj79 (GH_TOKEN)
  - Active account: true
  - Git operations protocol: https
  - Token: *************
$ git config --get-regexp credential
$ curl api.github.com
200
$ git ls-remote (read)
e3cdfb0c8dbd67715eccfe49524b0699b9cb35e2	HEAD
$ git push --dry-run (authenticates, changes nothing)
To https://github.com/mookeyj79/Claude-Sandbox
 * [new branch]      HEAD -> agent-test-dry-run
(exit 0)
```

#### copilot 5. host: written beside the project

```
New in D:\Dev\AI-Environment\Claude-Sandbox\agent-test\ws\copilot outside project: nothing
Project top level: .git, .t, README.md
```

#### copilot 3. create with the store at ~/.agents/skills

```
> sbx create --no-input --name t-copilot-2 copilot D:\Dev\AI-Environment\Claude-Sandbox\agent-test\ws\copilot\project C:\Users\<user>\AppData\Local\DockerSandboxes\sandboxes\state\agent-skills:/home/agent/.agents/skills:ro
  ○ copilot — now ships as a kit; resolving docker.io/sbx/copilot:latest

SANDBOX
  Name:       t-copilot-2
  Agent:      copilot
  Kit:        docker.io/sbx/copilot@sha256:2b5769bbd524d551ce436795a1b23ea956f8c2548f65835ff28e78334f15c12b
  Workspace:  D:\Dev\AI-Environment\Claude-Sandbox\agent-test\ws\copilot\project → /d/Dev/AI-Environment/Claude-Sandbox/agent-test/ws/copilot/project (rw)
              C:\Users\<user>\AppData\Local\DockerSandboxes\sandboxes\state\agent-skills → /home/agent/.agents/skills (ro)
  Skills:     122 entries · linked, read-only
    Source:   C:\Users\<user>\AppData\Local\DockerSandboxes\sandboxes\state\agent-skills
    Target:   /home/agent/.copilot/skills
  Image:      docker.io/sbx/copilot@sha256:2b5769bbd524d551ce436795a1b23ea956f8c2548f65835ff28e78334f15c12b
  CPU:        8
  Memory:     7.9 GiB

IMAGE
  ○ image — checking…
  ✓ image — ready
error: mount "C:\\Users\\<user>\\AppData\\Local\\DockerSandboxes\\sandboxes\\state\\agent-skills" overlaps Sandboxes configuration, data, state or credentials; choose a narrower host source or explicitly enable mounts.allowSensitiveState
(exit 1)
```

## cursor

Probe only, no sign-in.

#### cursor 1. create, no extra mount

```
> sbx create --no-input --name t-cursor-1 cursor D:\Dev\AI-Environment\Claude-Sandbox\agent-test\ws\cursor\project
  ○ cursor — now ships as a kit; resolving docker.io/sbx/cursor:latest

SANDBOX
  Name:       t-cursor-1
  Agent:      cursor
  Kit:        docker.io/sbx/cursor@sha256:82f5f310c85d0651a4fa8728da1e4b21c7a1f6727dc3063744a18030746323dd
  Workspace:  D:\Dev\AI-Environment\Claude-Sandbox\agent-test\ws\cursor\project → /d/Dev/AI-Environment/Claude-Sandbox/agent-test/ws/cursor/project (rw)
  Skills:     122 entries · read-only
    Source:   C:\Users\<user>\AppData\Local\DockerSandboxes\sandboxes\state\agent-skills
    Target:   /home/agent/.cursor/skills
  Image:      docker.io/sbx/cursor@sha256:82f5f310c85d0651a4fa8728da1e4b21c7a1f6727dc3063744a18030746323dd
  CPU:        8
  Memory:     7.9 GiB

IMAGE
  ○ image — checking…
  ○ image — pulling…
      82f5f310c85d downloaded
      7948973d6451 downloaded
      6445b63fe2d6 downloaded
      ee87660a12e2 downloaded
      d002e97649fd downloaded
      e717f0eac83d downloaded
      180f73f32a69 downloaded  387.5 MB
  ✓ image — ready

  ✓ Created sandbox t-cursor-1
(exit 0)
```

#### cursor 2. sbx ls --json

```
{
  "name": "t-cursor-1",
  "id": "b754e9aa-9adc-4d4a-aa0c-f5461e944863",
  "agent": "cursor",
  "status": "running",
  "last_used_at": "2026-12-05T01:43:03.2698481Z",
  "mounts": [
    "D:\\Dev\\AI-Environment\\Claude-Sandbox\\agent-test\\ws\\cursor\\project:/d/Dev/AI-Environment/Claude-Sandbox/agent-test/ws/cursor/project",
    "C:\\Users\\<user>\\AppData\\Local\\DockerSandboxes\\sandboxes\\state\\agent-skills:/home/agent/.cursor/skills:ro"
  ],
  "workspaces": [
    "D:\\Dev\\AI-Environment\\Claude-Sandbox\\agent-test\\ws\\cursor\\project"
  ],
  "created_at": "2026-12-05T01:43:00Z"
}
```

#### cursor probe (project at /d/Dev/AI-Environment/Claude-Sandbox/agent-test/ws/cursor/project)

```
> sbx exec t-cursor-1 bash /d/Dev/AI-Environment/Claude-Sandbox/agent-test/ws/cursor/project/.t/probe.sh cursor /d/Dev/AI-Environment/Claude-Sandbox/agent-test/ws/cursor/project

### identity and paths
user=agent uid=1000 HOME=/home/agent
exec cwd=/d/Dev/AI-Environment/Claude-Sandbox/agent-test/ws/cursor/project
project=/d/Dev/AI-Environment/Claude-Sandbox/agent-test/ws/cursor/project
PATH=/home/agent/.local/bin:/opt/python/bin:/go/bin:/usr/local/go/bin:/usr/local/share/npm-global/bin:/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin

### binaries
codex          -
copilot        -
cursor-agent   /home/agent/.local/bin/cursor-agent -> /opt/cursor/versions/2026.12.02-8b70b6c/cursor-agent
agent          -
cursor         -
devin          -
devin-cli      -
docker-agent   -
droid          -
kiro           -
kiro-cli       -
python3        -
python         -
pip            -
uv             -
gh             /usr/bin/gh
git            /usr/bin/git
jq             /usr/bin/jq
node           /usr/local/bin/node

### versions
$ cursor-agent --version
2026.12.02-8b70b6c

### cursor-agent --help
Usage: agent [options] [command] [prompt...]

Start the Cursor Agent

Arguments:
  prompt                       Initial prompt for the agent

Options:
  -v, --version                Output the version number
  --api-key <key>              API key for authentication (can also use
                               GROK_BUILD_API_KEY or CURSOR_API_KEY env var)
  -H, --header <header>        Add custom header to agent requests (format:
                               'Name: Value', can be used multiple times)
  -e, --endpoint <url>         Target API endpoint URL (can also use
                               CURSOR_API_ENDPOINT env var) (default:
                               "https://api2.cursor.sh", env:
                               CURSOR_API_ENDPOINT)
  -p, --print                  Print responses to console (for scripts or
                               non-interactive use). Has access to all tools,
                               including write and shell. (default: false)
  --output-format <format>     Output format (only works with --print): text |
                               json | stream-json (default: "text")
  --stream-partial-output      Stream partial output as individual text deltas
                               (only works with --print and stream-json format)
                               (default: false)
  --mode <mode>                Start in the given execution mode. plan:
                               read-only/planning (analyze, propose plans, no
                               edits). ask: Q&A style for explanations and
                               questions (read-only). (choices: "plan", "ask")
  --plan                       Start in plan mode (shorthand for --mode=plan).
                               (default: false)
  --resume [chatId]            Select a session to resume (default: false)
  --continue                   Continue previous session (default: false)
  --model <model>              Model to use (e.g., gpt-5, sonnet-4-thinking).
                               Parameterized models accept quoted bracket
                               overrides, e.g.
                               'claude-opus-4-8[context=1m,effort=high,fast=false]'
  --list-models                List available models and exit (default: false)
  -f, --force                  Force allow commands unless explicitly denied
                               (default: false)
  --yolo                       Alias for --force (Run Everything) (default:
                               false)
  --auto-review                Use Auto-review (Smart Auto): a server classifier
                               auto-runs safe tool calls and prompts for the
                               rest (default: false)
  --sandbox <mode>             Explicitly enable or disable sandbox mode
                               (overrides config) (choices: "enabled",
                               "disabled")
  --approve-mcps               Automatically approve all MCP servers (default:
                               false)
  --trust                      Trust the current workspace without prompting
                               (default: false)
  --workspace <path-or-name>   Workspace directory or saved workspace name to
                               use (defaults to current working directory)
  --add-dir <path>             Add an additional workspace root directory (can
                               be specified multiple times)
  --plugin-dir <path>          Load a local plugin directory (can be specified
                               multiple times)
  -w, --worktree [name]        Start in an isolated git worktree at
                               ~/.cursor/worktrees/<reponame>/<name>. If
                               omitted, a name is generated.
  --worktree-base <branch>     Branch or ref to base the new worktree on
                               (default: current HEAD)
  --skip-worktree-setup        Skip running worktree setup scripts from
                               .cursor/worktrees.json (default: false)
  -h, --help                   Display help for command

Commands:
  persist                      Start or manage a session that survives terminal
                               disconnects
  install-shell-integration    Install shell integration to ~/.zshrc
  uninstall-shell-integration  Remove shell integration from ~/.zshrc
  login                        Authenticate with Cursor. Set NO_OPEN_BROWSER to
                               disable browser opening.
  logout                       Sign out and clear stored authentication
  mcp                          Manage MCP servers
  plugin                       Manage plugins and plugin marketplaces
  worker [options]             Run a self-hosted Cloud Agent worker that
                               connects to Cursor and executes agent tool calls
                               on this machine. Without --pool it is a personal

### environment (names only)
GH_TOKEN
HTTPS_PROXY
HTTP_PROXY
NODE_USE_ENV_PROXY
NO_PROXY
PROXY_CA_CERT_B64
SBX_AGENT
SBX_CRED_CURSOR_MODE
WORKSPACE_DIR
http_proxy
https_proxy
no_proxy

### mounts under /home/agent and the project
/home/agent/.cursor/skills virtiofs ro,nosuid,nodev,relatime
/d/Dev/AI-Environment/Claude-Sandbox/agent-test/ws/cursor/project virtiofs rw,nosuid,nodev,relatime

### skills folders
/home/agent/.agents/skills: missing
/home/agent/.claude/skills: missing
/home/agent/.codex/skills: missing
/home/agent/.copilot/skills: missing
/home/agent/.cursor/skills: present, 122 entries, 122 SKILL.md readable (following links)
drwxr-xr-x 1 agent agent 49152 Dec  4 14:17 .
drwxr-xr-t 4 agent agent  4096 Dec  5 01:43 ..
drwxr-xr-x 1 agent agent     0 Dec  4 14:17 ai-behavior-trees-utility-ai
/home/agent/.factory/skills: missing
/home/agent/.kiro/skills: missing
/home/agent/.config/devin/skills: missing
/home/agent/.config/opencode/skills: missing

### guidance files (AGENTS.md, KIRO.md, CLAUDE.md, copilot-instructions.md, steering)
== /home/agent/workspace/AGENTS.md (17396 bytes), first lines:
<!-- sbx:guidance start -->
## Environment Persistence


### project folder and its parent, as seen inside
total 9
drwxr-xr-x 1 agent agent    0 Dec  5 01:41 .
drwxr-xr-t 3 root  root  4096 Dec  5 01:43 ..
drwxr-xr-x 1 agent agent 4096 Dec  5 01:41 .git
drwxr-xr-x 1 agent agent    0 Dec  5 01:41 .t
-rwxrwxrwx 1 agent agent   46 Dec  5 01:41 README.md
total 8
drwxr-xr-t 3 root  root  4096 Dec  5 01:43 .
drwxr-xr-t 3 root  root  4096 Dec  5 01:43 ..
drwxr-xr-x 1 agent agent    0 Dec  5 01:41 project

### agent config files (no credentials)
== /home/agent/.cursor/cli-config.json
{
  "permissions": {
    "allow": [
      "Shell(ls)"
    ],
    "deny": []
  },
  "version": 1,
  "editor": {
    "vimMode": false
  },
  "display": {
    "showLineNumbers": false,
    "showThinkingBlocks": false,
    "showStatusIndicators": false,
    "showStatusLineRunningTime": false,
    "mode": "zen"
  },
  "notifications": true,
  "hints": true,
  "modelSlashCommands": true,
  "steering": true,
  "rewind": true,
  "hasChangedDefaultModel": false,
  "exploreSubagentModel": "default",
  "network": {
    "useHttp1ForAgent": true
  },
  "approvalMode": "allowlist",
  "autoAcceptWebSearch": false,
  "sandbox": {
    "mode": "disabled",
    "networkAccess": "user_config_with_defaults"
  },
  "runEverythingSettingsPromptStreak": 0,
  "attribution": {
    "attributeCommitsToAgent": true,
    "attributePRsToAgent": true
  }
}

### agent state folders
== ls /home/agent/.cursor
cli-config.json
projects
skills

### GitHub from inside
$ gh auth status
github.com
  ✓ Logged in to github.com account mookeyj79 (GH_TOKEN)
  - Active account: true
  - Git operations protocol: https
  - Token: gho_************************************
  - Token scopes: 'gist', 'read:org', 'repo', 'workflow'
$ git config --get-regexp credential
$ curl api.github.com
200
$ git ls-remote (read)
e3cdfb0c8dbd67715eccfe49524b0699b9cb35e2	HEAD
$ git push --dry-run (authenticates, changes nothing)
To https://github.com/mookeyj79/Claude-Sandbox
 * [new branch]      HEAD -> agent-test-dry-run
(exit 0)
```

#### cursor 5. host: written beside the project

```
New in D:\Dev\AI-Environment\Claude-Sandbox\agent-test\ws\cursor outside project: nothing
Project top level: .git, .t, README.md
```

#### cursor 3. create with the store at ~/.agents/skills

```
> sbx create --no-input --name t-cursor-2 cursor D:\Dev\AI-Environment\Claude-Sandbox\agent-test\ws\cursor\project C:\Users\<user>\AppData\Local\DockerSandboxes\sandboxes\state\agent-skills:/home/agent/.agents/skills:ro
  ○ cursor — now ships as a kit; resolving docker.io/sbx/cursor:latest

SANDBOX
  Name:       t-cursor-2
  Agent:      cursor
  Kit:        docker.io/sbx/cursor@sha256:82f5f310c85d0651a4fa8728da1e4b21c7a1f6727dc3063744a18030746323dd
  Workspace:  D:\Dev\AI-Environment\Claude-Sandbox\agent-test\ws\cursor\project → /d/Dev/AI-Environment/Claude-Sandbox/agent-test/ws/cursor/project (rw)
              C:\Users\<user>\AppData\Local\DockerSandboxes\sandboxes\state\agent-skills → /home/agent/.agents/skills (ro)
  Skills:     122 entries · read-only
    Source:   C:\Users\<user>\AppData\Local\DockerSandboxes\sandboxes\state\agent-skills
    Target:   /home/agent/.cursor/skills
  Image:      docker.io/sbx/cursor@sha256:82f5f310c85d0651a4fa8728da1e4b21c7a1f6727dc3063744a18030746323dd
  CPU:        8
  Memory:     7.9 GiB

IMAGE
  ○ image — checking…
  ✓ image — ready
error: mount "C:\\Users\\<user>\\AppData\\Local\\DockerSandboxes\\sandboxes\\state\\agent-skills" overlaps Sandboxes configuration, data, state or credentials; choose a narrower host source or explicitly enable mounts.allowSensitiveState
(exit 1)
```

## devin

Probe only, no sign-in.

#### devin 1. create, no extra mount

```
> sbx create --no-input --name t-devin-1 devin D:\Dev\AI-Environment\Claude-Sandbox\agent-test\ws\devin\project
  ○ devin — now ships as a kit; resolving docker.io/sbx/devin:latest

SANDBOX
  Name:       t-devin-1
  Agent:      devin
  Kit:        docker.io/sbx/devin@sha256:d14fb29e57eb2b8b1f27c7cf0a0a18d44131417945261f53fe5c793b2680847d
  Workspace:  D:\Dev\AI-Environment\Claude-Sandbox\agent-test\ws\devin\project → /d/Dev/AI-Environment/Claude-Sandbox/agent-test/ws/devin/project (rw)
  Skills:     122 entries · linked, read-only
    Source:   C:\Users\<user>\AppData\Local\DockerSandboxes\sandboxes\state\agent-skills
    Target:   /home/agent/.agents/skills
  Image:      docker.io/sbx/devin@sha256:d14fb29e57eb2b8b1f27c7cf0a0a18d44131417945261f53fe5c793b2680847d
  CPU:        8
  Memory:     7.9 GiB

IMAGE
  ○ image — checking…
  ○ image — pulling…
      d14fb29e57eb downloaded
      e9e7d0de1877 downloaded
      33525fd3817c downloaded
      7273ccabc66e downloaded
      ba1fb91d32b8 downloaded
      817c3daec985 downloaded
      c938f4810113 downloaded  282.6 MB
  ✓ image — ready

  ✓ Created sandbox t-devin-1
(exit 0)
```

#### devin 2. sbx ls --json

```
{
  "name": "t-devin-1",
  "id": "cb7bb72c-b222-416a-9b94-28eef86a7e3b",
  "agent": "devin",
  "status": "running",
  "last_used_at": "2026-12-05T01:44:07.1043255Z",
  "mounts": [
    "D:\\Dev\\AI-Environment\\Claude-Sandbox\\agent-test\\ws\\devin\\project:/d/Dev/AI-Environment/Claude-Sandbox/agent-test/ws/devin/project",
    "C:\\Users\\<user>\\AppData\\Local\\DockerSandboxes\\sandboxes\\state\\agent-skills:/run/sbx/skills-shared:ro"
  ],
  "workspaces": [
    "D:\\Dev\\AI-Environment\\Claude-Sandbox\\agent-test\\ws\\devin\\project"
  ],
  "created_at": "2026-12-05T01:44:03Z"
}
```

#### devin probe (project at /d/Dev/AI-Environment/Claude-Sandbox/agent-test/ws/devin/project)

```
> sbx exec t-devin-1 bash /d/Dev/AI-Environment/Claude-Sandbox/agent-test/ws/devin/project/.t/probe.sh devin /d/Dev/AI-Environment/Claude-Sandbox/agent-test/ws/devin/project

### identity and paths
user=agent uid=1000 HOME=/home/agent
exec cwd=/d/Dev/AI-Environment/Claude-Sandbox/agent-test/ws/devin/project
project=/d/Dev/AI-Environment/Claude-Sandbox/agent-test/ws/devin/project
PATH=/home/agent/.local/bin:/opt/python/bin:/go/bin:/usr/local/go/bin:/usr/local/share/npm-global/bin:/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin

### binaries
codex          -
copilot        -
cursor-agent   -
agent          -
cursor         -
devin          /home/agent/.local/bin/devin
devin-cli      /home/agent/.local/bin/devin-cli -> /home/agent/.local/share/devin/cli/_versions/3000.16.16/bin/devin
docker-agent   -
droid          -
kiro           -
kiro-cli       -
python3        -
python         -
pip            -
uv             -
gh             /usr/bin/gh
git            /usr/bin/git
jq             /usr/bin/jq
node           -

### versions
$ devin --version
devin 3000.16.16 (37875ab7ce1e)
$ devin-cli --version
devin 3000.16.16 (37875ab7ce1e)

### devin --help
A fast and minimal agent that lives both in your terminal and in the cloud.

Usage: devin-cli [OPTIONS] [PATH]... [-- <PROMPT>...] [COMMAND]

Commands:
  auth        Authentication related commands
  mcp         Connect and log in to Model Context Protocol servers
  models      List the models available to your account
  doctor      Diagnose the local Devin configuration
  rules       Manage agent rules (always-on context blobs)
  skills      Manage agent skills (slash commands and agent-triggered context blobs)
  plugins     Manage plugins (install, list, info, update, remove)
  cloud       Start a Devin Cloud session (same as --cloud) or manage cloud resources
  desktop     Open Devin Desktop
  list        List sessions in the current directory [aliases: ls]
  rm          Delete a session by id or name
  ssh         SSH into a cloud Devin session's box
  forward     Forward ports from a cloud Devin session's box to localhost
  update      Check for updates and optionally install them
  version     Print the current version
  completion  Print a tab-completion script for your shell
  migrate     Migrate configuration from other tools
  sandbox     [Research Preview] Process sandboxing for the exec tool
  setup       Interactive setup wizard
  uninstall   Uninstall and remove data
  acp         Run as an ACP (Agent Client Protocol) server over stdio
  daemon      Manage the background agent daemon that `acp` clients share
  help        Print this message or the help of the given subcommand(s)

Arguments:
  [PATH]...
          Open Devin Desktop on the given path(s)

  [PROMPT]...
          Your prompt (use -- before the prompt)
          
          Starts an interactive session. Use -p/--print for non-interactive mode.

Options:
      --prompt-file <FILE>
          Load the initial prompt from a file

      --config <PATH>
          Configuration file path
          
          Override the default user config file (~/.config/devin/config.json).

      --permission-mode <PERMISSION_MODE>
          Permission mode
          
          Modes: "normal" auto-approves read-only tools, "accept-edits" also auto-approves workspace edits, "smart" additionally auto-runs actions a fast model judges safe, "dangerous" auto-approves all tools, "autonomous" requires --sandbox. Defaults to `permission_mode` from the config file, then "normal".
          
          [env: DEVIN_PERMISSION_MODE=]
          [possible values: normal, accept-edits, smart, dangerous, autonomous]

      --sandbox
          [Research Preview] Sandbox exec-tool processes (macOS seatbelt / Linux bwrap+seccomp)
          
          When passed, commands can write only within the workspace and granted `Write(...)` scopes, and can read everything except paths hidden by `Deny(Read(...))` rules.
          
          [env: DEVIN_SANDBOX=]

      --cloud
          Drive Devin cloud sessions instead of the local agent
          
          The REPL talks to `devin acp --cloud`, which relays ACP to the Devin cloud ACP WebSocket. Requires a Devin account (sign in with `auth login`).

      --process-model <PROCESS_MODEL>
          Where local agents run
          
          Overrides the `process_model` setting, or the default, for this run.

          Possible values:
          - daemon:     In the background daemon, shared by `devin` commands and started if needed
          - in-process: Inside this command, with no background daemon

      --model <MODEL>
          Model to use: a model UID or family name from `/model`
          
          With -c/--continue or -r/--resume, switches the resumed conversation to this model; without it the session's saved model is kept.

### devin-cli --help
A fast and minimal agent that lives both in your terminal and in the cloud.

Usage: devin-cli [OPTIONS] [PATH]... [-- <PROMPT>...] [COMMAND]

Commands:
  auth        Authentication related commands
  mcp         Connect and log in to Model Context Protocol servers
  models      List the models available to your account
  doctor      Diagnose the local Devin configuration
  rules       Manage agent rules (always-on context blobs)
  skills      Manage agent skills (slash commands and agent-triggered context blobs)
  plugins     Manage plugins (install, list, info, update, remove)
  cloud       Start a Devin Cloud session (same as --cloud) or manage cloud resources
  desktop     Open Devin Desktop
  list        List sessions in the current directory [aliases: ls]
  rm          Delete a session by id or name
  ssh         SSH into a cloud Devin session's box
  forward     Forward ports from a cloud Devin session's box to localhost
  update      Check for updates and optionally install them
  version     Print the current version
  completion  Print a tab-completion script for your shell
  migrate     Migrate configuration from other tools
  sandbox     [Research Preview] Process sandboxing for the exec tool
  setup       Interactive setup wizard
  uninstall   Uninstall and remove data
  acp         Run as an ACP (Agent Client Protocol) server over stdio
  daemon      Manage the background agent daemon that `acp` clients share
  help        Print this message or the help of the given subcommand(s)

Arguments:
  [PATH]...
          Open Devin Desktop on the given path(s)

  [PROMPT]...
          Your prompt (use -- before the prompt)
          
          Starts an interactive session. Use -p/--print for non-interactive mode.

Options:
      --prompt-file <FILE>
          Load the initial prompt from a file

      --config <PATH>
          Configuration file path
          
          Override the default user config file (~/.config/devin/config.json).

      --permission-mode <PERMISSION_MODE>
          Permission mode
          
          Modes: "normal" auto-approves read-only tools, "accept-edits" also auto-approves workspace edits, "smart" additionally auto-runs actions a fast model judges safe, "dangerous" auto-approves all tools, "autonomous" requires --sandbox. Defaults to `permission_mode` from the config file, then "normal".
          
          [env: DEVIN_PERMISSION_MODE=]
          [possible values: normal, accept-edits, smart, dangerous, autonomous]

      --sandbox
          [Research Preview] Sandbox exec-tool processes (macOS seatbelt / Linux bwrap+seccomp)
          
          When passed, commands can write only within the workspace and granted `Write(...)` scopes, and can read everything except paths hidden by `Deny(Read(...))` rules.
          
          [env: DEVIN_SANDBOX=]

      --cloud
          Drive Devin cloud sessions instead of the local agent
          
          The REPL talks to `devin acp --cloud`, which relays ACP to the Devin cloud ACP WebSocket. Requires a Devin account (sign in with `auth login`).

      --process-model <PROCESS_MODEL>
          Where local agents run
          
          Overrides the `process_model` setting, or the default, for this run.

          Possible values:
          - daemon:     In the background daemon, shared by `devin` commands and started if needed
          - in-process: Inside this command, with no background daemon

      --model <MODEL>
          Model to use: a model UID or family name from `/model`
          
          With -c/--continue or -r/--resume, switches the resumed conversation to this model; without it the session's saved model is kept.

### environment (names only)
GH_TOKEN
HTTPS_PROXY
HTTP_PROXY
NODE_USE_ENV_PROXY
NO_PROXY
PROXY_CA_CERT_B64
SBX_AGENT
SBX_CRED_DEVIN_MODE
WORKSPACE_DIR
http_proxy
https_proxy
no_proxy

### mounts under /home/agent and the project
/d/Dev/AI-Environment/Claude-Sandbox/agent-test/ws/devin/project virtiofs rw,nosuid,nodev,relatime

### skills folders
/home/agent/.agents/skills: present, 122 entries, 122 SKILL.md readable (following links)
drwxr-xr-x 2 agent agent 4096 Dec  5 01:44 .
drwxr-xr-x 3 agent agent 4096 Dec  5 01:44 ..
lrwxrwxrwx 1 agent agent   51 Dec  5 01:44 ai-behavior-trees-utility-ai -> /run/sbx/skills-shared/ai-behavior-trees-utility-ai
/home/agent/.claude/skills: missing
/home/agent/.codex/skills: missing
/home/agent/.copilot/skills: missing
/home/agent/.cursor/skills: missing
/home/agent/.factory/skills: missing
/home/agent/.kiro/skills: missing
/home/agent/.config/devin/skills: missing
/home/agent/.config/opencode/skills: missing

### guidance files (AGENTS.md, KIRO.md, CLAUDE.md, copilot-instructions.md, steering)
== /home/agent/AGENTS.md (18396 bytes), first lines:
<!-- sbx:guidance start -->
## Environment Persistence


### project folder and its parent, as seen inside
total 9
drwxr-xr-x 1 agent agent    0 Dec  5 01:43 .
drwxr-xr-t 3 root  root  4096 Dec  5 01:44 ..
drwxr-xr-x 1 agent agent 4096 Dec  5 01:43 .git
drwxr-xr-x 1 agent agent    0 Dec  5 01:43 .t
-rwxrwxrwx 1 agent agent   45 Dec  5 01:43 README.md
total 8
drwxr-xr-t 3 root  root  4096 Dec  5 01:44 .
drwxr-xr-t 3 root  root  4096 Dec  5 01:44 ..
drwxr-xr-x 1 agent agent    0 Dec  5 01:43 project

### agent config files (no credentials)
== /home/agent/.config/devin/config.json
{"auto_update": false}

### agent state folders
== ls /home/agent/.config/devin
config.json
mcp_config.json
== ls /home/agent/.local/share/devin
cli

### GitHub from inside
$ gh auth status
github.com
  ✓ Logged in to github.com account mookeyj79 (GH_TOKEN)
  - Active account: true
  - Git operations protocol: https
  - Token: gho_************************************
  - Token scopes: 'gist', 'read:org', 'repo', 'workflow'
$ git config --get-regexp credential
$ curl api.github.com
200
$ git ls-remote (read)
e3cdfb0c8dbd67715eccfe49524b0699b9cb35e2	HEAD
$ git push --dry-run (authenticates, changes nothing)
To https://github.com/mookeyj79/Claude-Sandbox
 * [new branch]      HEAD -> agent-test-dry-run
(exit 0)
```

#### devin 5. host: written beside the project

```
New in D:\Dev\AI-Environment\Claude-Sandbox\agent-test\ws\devin outside project: nothing
Project top level: .git, .t, README.md
```

#### devin 3. create with the store at ~/.agents/skills

```
> sbx create --no-input --name t-devin-2 devin D:\Dev\AI-Environment\Claude-Sandbox\agent-test\ws\devin\project C:\Users\<user>\AppData\Local\DockerSandboxes\sandboxes\state\agent-skills:/home/agent/.agents/skills:ro
  ○ devin — now ships as a kit; resolving docker.io/sbx/devin:latest

SANDBOX
  Name:       t-devin-2
  Agent:      devin
  Kit:        docker.io/sbx/devin@sha256:d14fb29e57eb2b8b1f27c7cf0a0a18d44131417945261f53fe5c793b2680847d
  Workspace:  D:\Dev\AI-Environment\Claude-Sandbox\agent-test\ws\devin\project → /d/Dev/AI-Environment/Claude-Sandbox/agent-test/ws/devin/project (rw)
              C:\Users\<user>\AppData\Local\DockerSandboxes\sandboxes\state\agent-skills → /home/agent/.agents/skills (ro)
  Skills:     122 entries · linked, read-only
    Source:   C:\Users\<user>\AppData\Local\DockerSandboxes\sandboxes\state\agent-skills
    Target:   /home/agent/.agents/skills
  Image:      docker.io/sbx/devin@sha256:d14fb29e57eb2b8b1f27c7cf0a0a18d44131417945261f53fe5c793b2680847d
  CPU:        8
  Memory:     7.9 GiB

IMAGE
  ○ image — checking…
  ✓ image — ready
error: additional_workspaces[0].target "/home/agent/.agents/skills" is reserved by the sandbox (/home/agent/.agents/skills); choose another path
(exit 1)
```

## docker-agent

Probe only, no sign-in.

#### docker-agent 1. create, no extra mount

```
> sbx create --no-input --name t-docker-agent-1 docker-agent D:\Dev\AI-Environment\Claude-Sandbox\agent-test\ws\docker-agent\project
  ○ docker-agent — now ships as a kit; resolving docker.io/sbx/docker-agent:latest

SANDBOX
  Name:       t-docker-agent-1
  Agent:      docker-agent
  Kit:        docker.io/sbx/docker-agent@sha256:523e9cd0a97c3b4b8143453c2af2fe9d8fe1c12986a5775b1147e4f4396f730d
  Workspace:  D:\Dev\AI-Environment\Claude-Sandbox\agent-test\ws\docker-agent\project → /d/Dev/AI-Environment/Claude-Sandbox/agent-test/ws/docker-agent/project (rw)
  Image:      docker.io/sbx/docker-agent@sha256:523e9cd0a97c3b4b8143453c2af2fe9d8fe1c12986a5775b1147e4f4396f730d
  CPU:        8
  Memory:     7.9 GiB

IMAGE
  ○ image — checking…
  ○ image — pulling…
      523e9cd0a97c downloaded
      0f9055b35e62 downloaded
      799f74791f0a downloaded
      5dd8154e7c73 downloaded
      15efc54c93a4 downloaded
      c9ae53a77078 downloaded
      d0a543f96592 downloaded  276.7 MB
  ✓ image — ready

  ✓ Created sandbox t-docker-agent-1
(exit 0)
```

#### docker-agent 2. sbx ls --json

```
{
  "name": "t-docker-agent-1",
  "id": "3dc2a3fb-3e74-4ae4-a2d4-fd3d4499170c",
  "agent": "docker-agent",
  "status": "running",
  "last_used_at": "2026-12-05T01:45:05.4158596Z",
  "mounts": [
    "D:\\Dev\\AI-Environment\\Claude-Sandbox\\agent-test\\ws\\docker-agent\\project:/d/Dev/AI-Environment/Claude-Sandbox/agent-test/ws/docker-agent/project"
  ],
  "workspaces": [
    "D:\\Dev\\AI-Environment\\Claude-Sandbox\\agent-test\\ws\\docker-agent\\project"
  ],
  "created_at": "2026-12-05T01:45:02Z"
}
```

#### docker-agent probe (project at /d/Dev/AI-Environment/Claude-Sandbox/agent-test/ws/docker-agent/project)

```
> sbx exec t-docker-agent-1 bash /d/Dev/AI-Environment/Claude-Sandbox/agent-test/ws/docker-agent/project/.t/probe.sh docker-agent /d/Dev/AI-Environment/Claude-Sandbox/agent-test/ws/docker-agent/project

### identity and paths
user=agent uid=1000 HOME=/home/agent
exec cwd=/d/Dev/AI-Environment/Claude-Sandbox/agent-test/ws/docker-agent/project
project=/d/Dev/AI-Environment/Claude-Sandbox/agent-test/ws/docker-agent/project
PATH=/home/agent/.local/bin:/opt/python/bin:/go/bin:/usr/local/go/bin:/usr/local/share/npm-global/bin:/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin

### binaries
codex          -
copilot        -
cursor-agent   -
agent          -
cursor         -
devin          -
devin-cli      -
docker-agent   /usr/local/bin/docker-agent -> /opt/docker-agent/bin/docker-agent
droid          -
kiro           -
kiro-cli       -
python3        -
python         -
pip            -
uv             -
gh             /usr/bin/gh
git            /usr/bin/git
jq             /usr/bin/jq
node           -

### versions
$ docker-agent --version
Error: unknown flag: --version

### docker-agent --help
Docker AI Agent Runner.

New to docker agent? Take the hands-on tour: docker agent getting-started

Usage:
  docker-agent [flags]
  docker-agent [command]

Examples:
  docker-agent run
  docker-agent run ./agent.yaml

Core Commands:
  getting-started Learn docker agent with a hands-on interactive tour
  run             Run an agent
  setup           Interactively set up a model (built-in provider, local, custom endpoint, or Claude Code)
  share           Share agents

Diagnose Commands:
  doctor          Diagnose model and credential setup
  models          List available models
  toolsets        List built-in toolset types

Advanced Commands:
  alias           Manage aliases
  board           Orchestrate agents on a Kanban board
  debug           Debug tools
  eval            Run evaluations for an agent
  new             Create a new agent configuration
  plans           Manage shared plans
  sandbox         Manage docker-agent sandbox settings
  serve           Start an agent as a server
  sessions        Inspect recorded sessions

Additional Commands:
  completion      Generate the autocompletion script for the specified shell
  help            Help about any command
  version         Print the version information

Flags:
      --cache-dir string     Override the cache directory (default: ~/Library/Caches/cagent on macOS)
      --config-dir string    Override the config directory (default: ~/.config/cagent)
      --data-dir string      Override the data directory (default: ~/.cagent; env: DOCKER_AGENT_DATA_DIR)
  -d, --debug[=true|false]   Enable debug logging
  -h, --help[=true|false]    help for docker-agent
      --log-file string      Path to debug log file (default: ~/.cagent/cagent.debug.log; only used with --debug)
  -o, --otel[=true|false]    Enable OpenTelemetry tracing

Use "docker-agent [command] --help" for more information about a command.

### docker-agent run --help
Run an agent with the specified configuration and prompt

Usage:
  docker-agent run [<agent-file>|<registry-ref>] [message]... [flags]

Examples:
  docker-agent run ./agent.yaml
  docker-agent run ./team.yaml --agent root
  docker-agent run # project config or built-in default agent
  docker-agent run default # built-in coding agent
  docker-agent run minimal # small general-purpose configuration
  docker-agent run ./echo.yaml "INSTRUCTIONS"
  docker-agent run ./echo.yaml "First question" "Follow-up question"
  echo "INSTRUCTIONS" | docker-agent run ./echo.yaml -
  docker-agent run ./agent.yaml --record  # Records session + generates a TUI e2e test

Flags:
  -a, --agent string                          Name of the agent to run (defaults to the team's first agent)
      --agent-picker string[="defaults"]      Show a full-screen picker to choose an agent before launching. Optional comma-separated list of agent refs; "defaults" (or no value) offers the built-in agents plus any configs in ~/.agents
      --app-name string                       Application name shown in the TUI in place of "docker agent"
      --attach string                         Attach an image file to the message
      --cloud[=true|false]                    Use a cloud sandbox (implies --sandbox; no host files or credentials are uploaded)
      --code-mode-tools[=true|false]          Provide a single tool to call other tools via Javascript
      --disable-commands strings              Comma-separated list of slash commands to hide and disable in the TUI (e.g. /cost,/eval,/model)
      --dry-run[=true|false]                  Initialize the agent without executing anything
      --env-from-file strings                 Set environment variables from file
      --exec[=true|false]                     Execute without a TUI
      --fake string                           Replay AI responses from cassette file (for testing)
      --fake-stream int[=15]                  Simulate streaming with delay in ms between chunks (default 15ms if no value given)
      --flavor stringArray                    Enable a config flavor, a YAML patch defined under the config's 'flavors' section (repeatable, applied in order)
  -h, --help[=true|false]                     help for run
      --hide-tool-calls[=true|false]          Hide the tool calls in the output
      --hide-tool-results[=true|false]        Hide tool call results
      --hook-on-user-input stringArray        Add an on-user-input hook command (repeatable)
      --hook-post-tool-use stringArray        Add a post-tool-use hook command that runs after every tool call (repeatable)
      --hook-pre-tool-use stringArray         Add a pre-tool-use hook command that runs before every tool call (repeatable)
      --hook-session-end stringArray          Add a session-end hook command (repeatable)
      --hook-session-start stringArray        Add a session-start hook command (repeatable)
      --hook-stop stringArray                 Add a stop hook command, fired when the model finishes responding (repeatable)
      --json[=true|false]                     Output results in JSON format
      --kit stringArray                       Additional sandbox mixin kit reference (repeatable)
      --kit-arg stringArray                   Sandbox kit argument KEY=VALUE (repeatable)
      --last[=true|false]                     Print only the final agent answer (requires --exec); with --json, emit a JSON value
      --lean[=true|false]                     Use a simplified TUI with minimal chrome
      --mcp-oauth-redirect-uri redirect_uri   Public HTTPS URL to advertise as the OAuth redirect_uri for MCP servers running in unmanaged OAuth mode. When set, docker-agent drives the OAuth flow itself (PKCE + DCR + token exchange) and expects clients to return `{code, state}` via ResumeElicitation. When empty, the client is expected to perform the OAuth flow and return an access token (legacy behavior).
      --model stringArray                     Override agent model: [agent=]provider/model (repeatable)
      --models-gateway string                 Set the models gateway address
      --no-kit[=true|false]                   Do not stage a docker-agent kit (skills, prompt files) when running in a sandbox
      --on-event stringArray                  Run shell command on event: --on-event <type>=<cmd> (or *=<cmd> for any). Repeatable.
      --prompt-file stringArray               Append file contents to the prompt (repeatable)
      --record string[="true"]                Record AI API interactions to cassette file and generate a TUI e2e test from the session (auto-generates filename if empty)
      --remote string                         Use remote runtime with specified address
      --remote-auth-token string              Bearer token for --remote (defaults to DOCKER_AGENT_REMOTE_AUTH_TOKEN)
      --resume-instance string                Resume a previously reported interactive terminal instance by ID
      --safety string                         Safety mode for tool approval: strict (ask for everything), balanced (auto-approve safe calls), restricted (auto-approve safe calls, deny the rest — for unattended runs), or autonomous (approve everything)
      --sandbox[=true|false]                  Run the agent inside a Docker sandbox using sbx
      --sandbox-kit string                    Sandbox workload kit reference (directory, ZIP, git, or OCI; must provide docker-agent)
      --sandbox-ttl duration                  Cloud sandbox time-to-live; stopped on expiry (default 1h0m0s)
      --session string                        Continue from a previous session by ID or relative offset (e.g., -1 for last session). An explicit ID that does not exist yet is created with that ID.
  -s, --session-db string                     Path to the session database (default: <data-dir>/session.db)
      --session-read-only[=true|false]        Open the session in read-only mode (view conversation history but prevent new messages)
      --sidebar[=true|false]                  Show the sidebar in the TUI (set --sidebar=false to hide it) (default true)
      --template string                       Local sandbox OCI image, or cloud template name with --cloud (default "docker/docker-agent-sbx-templates:latest")
      --theme string                          Preselect a TUI theme by name, or "auto" to match the terminal's light/dark background (overrides the theme from user config; ignored outside the interactive TUI)
      --working-dir string                    Set the working directory for the session (applies to tools and relative paths)
  -w, --worktree string[="auto"]              Run the agent in a fresh git worktree of the working directory (isolates changes from your checkout). Optionally name it: --worktree=my-name
      --worktree-base string                  Branch the --worktree from this ref instead of the current HEAD (e.g. main, origin/main). A remote-tracking ref is fetched first so the worktree starts from the latest remote state.
      --worktree-pr string                    Run the agent in a git worktree checked out on an existing GitHub pull request (number or URL). Continues the PR's branch; requires the GitHub CLI (gh).
      --yolo[=true|false]                     Automatically approve all tool calls without prompting (same as --safety autonomous)

Global Flags:
      --cache-dir string     Override the cache directory (default: ~/Library/Caches/cagent on macOS)
      --config-dir string    Override the config directory (default: ~/.config/cagent)
      --data-dir string      Override the data directory (default: ~/.cagent; env: DOCKER_AGENT_DATA_DIR)
  -d, --debug[=true|false]   Enable debug logging
      --log-file string      Path to debug log file (default: ~/.cagent/cagent.debug.log; only used with --debug)
  -o, --otel[=true|false]    Enable OpenTelemetry tracing

### environment (names only)
ANTHROPIC_API_KEY
DOCKER_AGENT_AUTO_UPDATE
DOCKER_AGENT_HIDE_TELEMETRY_BANNER
DOCKER_AGENT_NO_TOUR
GH_TOKEN
GITHUB_TOKEN
HTTPS_PROXY
HTTP_PROXY
NODE_USE_ENV_PROXY
NO_PROXY
OPENAI_API_KEY
PROXY_CA_CERT_B64
SBX_AGENT
SBX_CRED_ANTHROPIC_MODE
SBX_CRED_GITHUB_MODE
SBX_CRED_GOOGLE_MODE
SBX_CRED_MISTRAL_MODE
SBX_CRED_NEBIUS_MODE
SBX_CRED_OPENAI_MODE
SBX_CRED_OPENROUTER_MODE
SBX_CRED_XAI_MODE
WORKSPACE_DIR
http_proxy
https_proxy
no_proxy

### mounts under /home/agent and the project
/d/Dev/AI-Environment/Claude-Sandbox/agent-test/ws/docker-agent/project virtiofs rw,nosuid,nodev,relatime

### skills folders
/home/agent/.agents/skills: missing
/home/agent/.claude/skills: missing
/home/agent/.codex/skills: missing
/home/agent/.copilot/skills: missing
/home/agent/.cursor/skills: missing
/home/agent/.factory/skills: missing
/home/agent/.kiro/skills: missing
/home/agent/.config/devin/skills: missing
/home/agent/.config/opencode/skills: missing

### guidance files (AGENTS.md, KIRO.md, CLAUDE.md, copilot-instructions.md, steering)
== /home/agent/AGENTS.md (17411 bytes), first lines:
<!-- sbx:guidance start -->
## Environment Persistence


### project folder and its parent, as seen inside
total 9
drwxr-xr-x 1 agent agent    0 Dec  5 01:44 .
drwxr-xr-t 3 root  root  4096 Dec  5 01:45 ..
drwxr-xr-x 1 agent agent 4096 Dec  5 01:44 .git
drwxr-xr-x 1 agent agent    0 Dec  5 01:44 .t
-rwxrwxrwx 1 agent agent   52 Dec  5 01:44 README.md
total 8
drwxr-xr-t 3 root  root  4096 Dec  5 01:45 .
drwxr-xr-t 3 root  root  4096 Dec  5 01:45 ..
drwxr-xr-x 1 agent agent    0 Dec  5 01:44 project

### agent config files (no credentials)

### agent state folders

### GitHub from inside
$ gh auth status
github.com
  ✓ Logged in to github.com account mookeyj79 (GH_TOKEN)
  - Active account: true
  - Git operations protocol: https
  - Token: gho_************************************
  - Token scopes: 'gist', 'read:org', 'repo', 'workflow'
$ git config --get-regexp credential
$ curl api.github.com
200
$ git ls-remote (read)
e3cdfb0c8dbd67715eccfe49524b0699b9cb35e2	HEAD
$ git push --dry-run (authenticates, changes nothing)
To https://github.com/mookeyj79/Claude-Sandbox
 * [new branch]      HEAD -> agent-test-dry-run
(exit 0)
```

#### docker-agent 5. host: written beside the project

```
New in D:\Dev\AI-Environment\Claude-Sandbox\agent-test\ws\docker-agent outside project: nothing
Project top level: .git, .t, README.md
```

#### docker-agent 3. create with the store at ~/.agents/skills

```
> sbx create --no-input --name t-docker-agent-2 docker-agent D:\Dev\AI-Environment\Claude-Sandbox\agent-test\ws\docker-agent\project C:\Users\<user>\AppData\Local\DockerSandboxes\sandboxes\state\agent-skills:/home/agent/.agents/skills:ro
  ○ docker-agent — now ships as a kit; resolving docker.io/sbx/docker-agent:latest

SANDBOX
  Name:       t-docker-agent-2
  Agent:      docker-agent
  Kit:        docker.io/sbx/docker-agent@sha256:523e9cd0a97c3b4b8143453c2af2fe9d8fe1c12986a5775b1147e4f4396f730d
  Workspace:  D:\Dev\AI-Environment\Claude-Sandbox\agent-test\ws\docker-agent\project → /d/Dev/AI-Environment/Claude-Sandbox/agent-test/ws/docker-agent/project (rw)
              C:\Users\<user>\AppData\Local\DockerSandboxes\sandboxes\state\agent-skills → /home/agent/.agents/skills (ro)
  Image:      docker.io/sbx/docker-agent@sha256:523e9cd0a97c3b4b8143453c2af2fe9d8fe1c12986a5775b1147e4f4396f730d
  CPU:        8
  Memory:     7.9 GiB

IMAGE
  ○ image — checking…
  ✓ image — ready
error: mount "C:\\Users\\<user>\\AppData\\Local\\DockerSandboxes\\sandboxes\\state\\agent-skills" overlaps Sandboxes configuration, data, state or credentials; choose a narrower host source or explicitly enable mounts.allowSensitiveState
(exit 1)
```

## droid

Probe only, no sign-in.

#### droid 1. create, no extra mount

```
> sbx create --no-input --name t-droid-1 droid D:\Dev\AI-Environment\Claude-Sandbox\agent-test\ws\droid\project
  ○ droid — now ships as a kit; resolving docker.io/sbx/droid:latest

SANDBOX
  Name:       t-droid-1
  Agent:      droid
  Kit:        docker.io/sbx/droid@sha256:73a3f979bd0d75f390e17049ef880240693052cf2e42fefd25d74ff7a0539c79
  Workspace:  D:\Dev\AI-Environment\Claude-Sandbox\agent-test\ws\droid\project → /d/Dev/AI-Environment/Claude-Sandbox/agent-test/ws/droid/project (rw)
  Skills:     122 entries · linked, read-only
    Source:   C:\Users\<user>\AppData\Local\DockerSandboxes\sandboxes\state\agent-skills
    Target:   /home/agent/.factory/skills
  Image:      docker.io/sbx/droid@sha256:73a3f979bd0d75f390e17049ef880240693052cf2e42fefd25d74ff7a0539c79
  CPU:        8
  Memory:     7.9 GiB

IMAGE
  ○ image — checking…
  ○ image — pulling…
      4833421924b9 downloaded
      73a3f979bd0d downloaded
      9d288210ca88 downloaded
      80ad957a8bae downloaded
      371d37633ae6 downloaded  11.1 kB
      d91467f050a6 downloaded
      49bb40c44da9 downloaded  352.0 MB
  ✓ image — ready

  ✓ Created sandbox t-droid-1
(exit 0)
```

#### droid 2. sbx ls --json

```
{
  "name": "t-droid-1",
  "id": "0d040b21-9854-44a6-8440-f76f3dd5f40e",
  "agent": "droid",
  "status": "running",
  "last_used_at": "2026-12-05T01:46:19.2570489Z",
  "mounts": [
    "D:\\Dev\\AI-Environment\\Claude-Sandbox\\agent-test\\ws\\droid\\project:/d/Dev/AI-Environment/Claude-Sandbox/agent-test/ws/droid/project",
    "C:\\Users\\<user>\\AppData\\Local\\DockerSandboxes\\sandboxes\\state\\agent-skills:/run/sbx/skills-shared:ro"
  ],
  "workspaces": [
    "D:\\Dev\\AI-Environment\\Claude-Sandbox\\agent-test\\ws\\droid\\project"
  ],
  "created_at": "2026-12-05T01:46:15Z"
}
```

#### droid probe (project at /d/Dev/AI-Environment/Claude-Sandbox/agent-test/ws/droid/project)

```
> sbx exec t-droid-1 bash /d/Dev/AI-Environment/Claude-Sandbox/agent-test/ws/droid/project/.t/probe.sh droid /d/Dev/AI-Environment/Claude-Sandbox/agent-test/ws/droid/project

### identity and paths
user=agent uid=1000 HOME=/home/agent
exec cwd=/d/Dev/AI-Environment/Claude-Sandbox/agent-test/ws/droid/project
project=/d/Dev/AI-Environment/Claude-Sandbox/agent-test/ws/droid/project
PATH=/home/agent/.local/bin:/opt/python/bin:/go/bin:/usr/local/go/bin:/usr/local/share/npm-global/bin:/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin

### binaries
codex          -
copilot        -
cursor-agent   -
agent          -
cursor         -
devin          -
devin-cli      -
docker-agent   -
droid          /home/agent/.local/bin/droid
kiro           -
kiro-cli       -
python3        -
python         -
pip            -
uv             -
gh             /usr/bin/gh
git            /usr/bin/git
jq             /usr/bin/jq
node           -

### versions
$ droid --version
1.27.0

### droid --help
Usage: droid [options] [command] [prompt...]

Droid - Factory's AI coding agent in your terminal

Options:
  -v, --version                             output the version number
  --settings <path>                         Path to runtime settings file merged for this process only
  --append-system-prompt <text>             Append custom text to the end of the system prompt
  --append-system-prompt-file <path>        Append file contents to the end of the system prompt
  -r, --resume [sessionId]                  Resume a session by id or session link (shows a session picker without one)
  --last                                    With --resume: skip the picker and resume the most recent session in the current folder
  --fork <sessionId>                        Fork and resume a session
  --cwd <path>                              Working directory path
  -w, --worktree [name]                     Run in a git worktree
  --worktree-dir <path>                     Deprecated: set the worktree directory in the Factory desktop app instead
  --auto <level>                            Autonomy level: low|medium|high
  --use-spec                                Start in spec mode
  --disable-builtin-skills                  Disable Factory-provided builtin skills
  -h, --help                                display help for command

Commands:
  resume [options] [sessionId] [prompt...]  Resume a session (shows a session picker without an id)
  exec [options] [prompt]                   Run non-interactively (for scripts/automation)
  daemon [options]                          Run the Factory daemon server
  search|find [options] <query>             Search across local sessions (messages, documents, tool results)
  update [options]                          Check for and install Droid updates
  mcp                                       Manage MCP servers
  plugin                                    Manage plugins
  computer                                  Manage Remote Control registrations
  doctor [options]                          Diagnose configuration, connectivity, certificate, proxy, auth, and daemon issues
  loop                                      Schedule and manage a session's recurring prompts
  analytics                                 Agent Effectiveness and Agent Readiness reports
  help [command]                            display help for command

Examples:
  droid "review app.tsx"              Start with an initial prompt
  droid                               Start interactive mode (default)
  droid resume                        Pick a previous session to resume
  droid exec "analyze this file"      Run non-interactively (for scripts/automation)
  droid exec -f prompt.txt            Execute from file (non-interactive)
  droid update                        Check for and install updates manually

For more details, see: https://docs.factory.ai/cli/getting-started/overview

### environment (names only)
FACTORY_API_KEY
GH_TOKEN
HTTPS_PROXY
HTTP_PROXY
NODE_USE_ENV_PROXY
NO_PROXY
PROXY_CA_CERT_B64
SBX_AGENT
SBX_CRED_DROID_MODE
WORKSPACE_DIR
http_proxy
https_proxy
no_proxy

### mounts under /home/agent and the project
/d/Dev/AI-Environment/Claude-Sandbox/agent-test/ws/droid/project virtiofs rw,nosuid,nodev,relatime

### skills folders
/home/agent/.agents/skills: missing
/home/agent/.claude/skills: missing
/home/agent/.codex/skills: missing
/home/agent/.copilot/skills: missing
/home/agent/.cursor/skills: missing
/home/agent/.factory/skills: present, 122 entries, 122 SKILL.md readable (following links)
drwxr-xr-x 2 agent agent 4096 Dec  5 01:46 .
drwxr-xr-x 3 agent agent 4096 Dec  5 01:46 ..
lrwxrwxrwx 1 agent agent   51 Dec  5 01:46 ai-behavior-trees-utility-ai -> /run/sbx/skills-shared/ai-behavior-trees-utility-ai
/home/agent/.kiro/skills: missing
/home/agent/.config/devin/skills: missing
/home/agent/.config/opencode/skills: missing

### guidance files (AGENTS.md, KIRO.md, CLAUDE.md, copilot-instructions.md, steering)
== /d/Dev/AI-Environment/Claude-Sandbox/agent-test/ws/droid/AGENTS.md (17260 bytes), first lines:
## Environment Persistence

This sandbox has a persistent environment file at `/etc/sandbox-persistent.sh`.

### project folder and its parent, as seen inside
total 9
drwxr-xr-x 1 agent agent    0 Dec  5 01:45 .
drwxr-xr-t 4 agent agent 4096 Dec  5 01:46 ..
drwxr-xr-x 1 agent agent 4096 Dec  5 01:45 .git
drwxr-xr-x 1 agent agent    0 Dec  5 01:45 .t
-rwxrwxrwx 1 agent agent   45 Dec  5 01:45 README.md
total 32
drwxr-xr-t 4 agent agent  4096 Dec  5 01:46 .
drwxr-xr-t 3 root  root   4096 Dec  5 01:46 ..
-rw-r--r-- 1 agent agent 17260 Dec  5 01:46 AGENTS.md
drwxr-xr-x 2 agent agent  4096 Dec  5 01:46 kits-agent-context
drwxr-xr-x 1 agent agent     0 Dec  5 01:45 project

### agent config files (no credentials)

### agent state folders
== ls /home/agent/.factory
skills

### GitHub from inside
$ gh auth status
github.com
  ✓ Logged in to github.com account mookeyj79 (GH_TOKEN)
  - Active account: true
  - Git operations protocol: https
  - Token: gho_************************************
  - Token scopes: 'gist', 'read:org', 'repo', 'workflow'
$ git config --get-regexp credential
$ curl api.github.com
200
$ git ls-remote (read)
e3cdfb0c8dbd67715eccfe49524b0699b9cb35e2	HEAD
$ git push --dry-run (authenticates, changes nothing)
To https://github.com/mookeyj79/Claude-Sandbox
 * [new branch]      HEAD -> agent-test-dry-run
(exit 0)
```

#### droid 5. host: written beside the project

```
New in D:\Dev\AI-Environment\Claude-Sandbox\agent-test\ws\droid outside project: nothing
Project top level: .git, .t, README.md
```

#### droid 3. create with the store at ~/.agents/skills

```
> sbx create --no-input --name t-droid-2 droid D:\Dev\AI-Environment\Claude-Sandbox\agent-test\ws\droid\project C:\Users\<user>\AppData\Local\DockerSandboxes\sandboxes\state\agent-skills:/home/agent/.agents/skills:ro
  ○ droid — now ships as a kit; resolving docker.io/sbx/droid:latest

SANDBOX
  Name:       t-droid-2
  Agent:      droid
  Kit:        docker.io/sbx/droid@sha256:73a3f979bd0d75f390e17049ef880240693052cf2e42fefd25d74ff7a0539c79
  Workspace:  D:\Dev\AI-Environment\Claude-Sandbox\agent-test\ws\droid\project → /d/Dev/AI-Environment/Claude-Sandbox/agent-test/ws/droid/project (rw)
              C:\Users\<user>\AppData\Local\DockerSandboxes\sandboxes\state\agent-skills → /home/agent/.agents/skills (ro)
  Skills:     122 entries · linked, read-only
    Source:   C:\Users\<user>\AppData\Local\DockerSandboxes\sandboxes\state\agent-skills
    Target:   /home/agent/.factory/skills
  Image:      docker.io/sbx/droid@sha256:73a3f979bd0d75f390e17049ef880240693052cf2e42fefd25d74ff7a0539c79
  CPU:        8
  Memory:     7.9 GiB

IMAGE
  ○ image — checking…
  ✓ image — ready
error: mount "C:\\Users\\<user>\\AppData\\Local\\DockerSandboxes\\sandboxes\\state\\agent-skills" overlaps Sandboxes configuration, data, state or credentials; choose a narrower host source or explicitly enable mounts.allowSensitiveState
(exit 1)
```

## kiro

Probe only, no sign-in.

#### kiro 1. create, no extra mount

```
> sbx create --no-input --name t-kiro-1 kiro D:\Dev\AI-Environment\Claude-Sandbox\agent-test\ws\kiro\project
  ○ kiro — now ships as a kit; resolving docker.io/sbx/kiro:latest

SANDBOX
  Name:       t-kiro-1
  Agent:      kiro
  Kit:        docker.io/sbx/kiro@sha256:84f4ccb3987e8f42c12473649dc7e65b8268ebed8f5e38ef5f37a8ab79685dd1
  Workspace:  D:\Dev\AI-Environment\Claude-Sandbox\agent-test\ws\kiro\project → /d/Dev/AI-Environment/Claude-Sandbox/agent-test/ws/kiro/project (rw)
  Image:      docker.io/sbx/kiro@sha256:84f4ccb3987e8f42c12473649dc7e65b8268ebed8f5e38ef5f37a8ab79685dd1
  CPU:        8
  Memory:     7.9 GiB

IMAGE
  ○ image — checking…
  ○ image — pulling…
      84f4ccb3987e downloaded
      fc3e6503c282 downloaded
      90265dc7d124 downloaded
      64f460bbed8d downloaded
      402746445248 downloaded
      5314705d0c37 downloaded
      c3a127872c75 downloaded  340.8 MB
  ✓ image — ready

  ✓ Created sandbox t-kiro-1
(exit 0)
```

#### kiro 2. sbx ls --json

```
{
  "name": "t-kiro-1",
  "id": "1b07672c-c4e5-4ba7-85e8-bc703bf2f543",
  "agent": "kiro",
  "status": "running",
  "last_used_at": "2026-12-05T01:47:33.0415112Z",
  "mounts": [
    "D:\\Dev\\AI-Environment\\Claude-Sandbox\\agent-test\\ws\\kiro\\project:/d/Dev/AI-Environment/Claude-Sandbox/agent-test/ws/kiro/project"
  ],
  "workspaces": [
    "D:\\Dev\\AI-Environment\\Claude-Sandbox\\agent-test\\ws\\kiro\\project"
  ],
  "created_at": "2026-12-05T01:47:28Z"
}
```

#### kiro probe (project at /d/Dev/AI-Environment/Claude-Sandbox/agent-test/ws/kiro/project)

```
> sbx exec t-kiro-1 bash /d/Dev/AI-Environment/Claude-Sandbox/agent-test/ws/kiro/project/.t/probe.sh kiro /d/Dev/AI-Environment/Claude-Sandbox/agent-test/ws/kiro/project

### identity and paths
user=agent uid=1000 HOME=/home/agent
exec cwd=/d/Dev/AI-Environment/Claude-Sandbox/agent-test/ws/kiro/project
project=/d/Dev/AI-Environment/Claude-Sandbox/agent-test/ws/kiro/project
PATH=/home/agent/.local/bin:/opt/python/bin:/go/bin:/usr/local/go/bin:/usr/local/share/npm-global/bin:/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin

### binaries
codex          -
copilot        -
cursor-agent   -
agent          -
cursor         -
devin          -
devin-cli      -
docker-agent   -
droid          -
kiro           /home/agent/.local/bin/kiro -> /home/agent/.local/bin/kiro-cli
kiro-cli       /home/agent/.local/bin/kiro-cli
python3        -
python         -
pip            -
uv             -
gh             /usr/bin/gh
git            /usr/bin/git
jq             /usr/bin/jq
node           -

### versions
$ kiro-cli --version
kiro-cli 3.8.2

### kiro-cli --help

Usage: kiro-cli [OPTIONS] [COMMAND]

Commands:
  agent         Manage agents
  chat          AI assistant in your terminal
  login         Log in to Kiro
  logout        Log out of Kiro
  whoami        Print info about the current login session
  profile       Show the profile associated with this idc user
  settings      Customize appearance & behavior
  diagnostic    Run diagnostic tests
  issue         Create a new Github issue
  crew          Launch Kiro Crew, installing it if it is not already installed
  mcp           Model Context Protocol (MCP)
  powers        Manage Powers (install and uninstall plugins)
  update        Check for and install updates
  integrations  Manage system integrations
  help          Print this message or the help of the given subcommand(s)

Options:
  -v, --verbose...              Increase logging verbosity
      --agent <AGENT>           Launch chat with the given agent, shorthand for chat --agent
      --tui                     Launch chat in TUI mode
      --legacy-ui               Launch chat in legacy UI mode [aliases: --classic]
      --v3                      Launch the next generation Kiro agent (v3), the default for
                                interactive chat where it can run
      --v2                      Use the V2 agent engine
  -r, --resume                  Resume the most recent conversation from this directory
      --resume-id <SESSION_ID>  Resume a specific conversation by session ID
      --resume-picker           Interactively select a conversation to resume from this directory
                                [aliases: --list]
      --cloud                   Run this session in a cloud sandbox, shorthand for chat --cloud
      --repo <REPO>             Repository to open in a cloud session, shorthand for chat --repo
  -h, --help                    Print help
  -V, --version                 Print version

### kiro-cli chat --help
AI assistant in your terminal

Usage: kiro-cli chat [OPTIONS] [INPUT]

Arguments:
  [INPUT]
          The first question to ask

Options:
  -r, --resume
          Resume the most recent conversation from this directory. Plain --resume is local only;
          with --cloud it continues the newest cloud session, and --resume-id any one

      --resume-id <SESSION_ID>
          Resume a specific conversation by session ID

      --resume-picker
          Interactively select a conversation to resume from this directory

      --sessions
          Launch straight into the session dashboard (V3/KAS only); closing it exits rather than
          dropping into a chat

      --agent <AGENT>
          Context profile to use

      --model <MODEL>
          Current model to use

      --effort <EFFORT>
          Initial effort level (e.g. low, medium, high, xhigh, max)

  -a, --trust-all-tools
          Allows the model to use any tool to run commands without asking for confirmation

      --trust-tools <TOOL_NAMES>
          Trust only this set of tools. Example: trust some tools: '--trust-tools=fs_read,fs_write',
          trust no tools: '--trust-tools='. An entry is a tool name, '@server' or '@server/tool' for
          MCP tools, '@builtin', or a '*'/'?' pattern, and trusts a tool on any path it would ask
          about, outside the workspace too. With --no-interactive the v3 engine also takes V2 names,
          and V2 the v3 shell ids and patterns naming them; on v3 a V2 name such as fs_write trusts
          every tool in its permission capability, deleting files included, but fs_read never trusts
          the code tool, and grep, glob, code and introspect trust only their own tools

      --no-interactive
          Whether the command should run without expecting user input

      --trust-workspace
          Skip the "Trust this workspace?" prompt for this launch only (V3 only). Hooks, agents, MCP
          servers and workflows from this folder load without asking; the decision is not saved, so
          a folder that is not already trusted asks again next launch

  -l, --list-sessions
          List all saved chat sessions for the current directory. Cloud sessions are account-wide,
          so they are listed from any directory (--resume picks one only with --cloud)

      --all-cwds
          With --list-sessions: span every workspace (local stores only), emitting one envelope per
          cwd in JSON output

      --list-models
          List available models and exit

  -f, --format <FORMAT>
          Output format for list commands (used with --list-models and --list-sessions)

          Possible values:
          - plain:       Outputs the results as markdown
          - json:        Outputs the results as JSON
          - json-pretty: Outputs the results as pretty print JSON
          
          [default: plain]

      --output-format <OUTPUT_FORMAT>
          Response stream format: text (default), or stream-json for JSON Lines on stdout. 
          stream-json implies --no-interactive

          Possible values:
          - text:        Human-readable text
          - stream-json: The run's ACP events as JSON Lines on stdout, one self-describing event per

### environment (names only)
GH_TOKEN
HTTPS_PROXY
HTTP_PROXY
NODE_USE_ENV_PROXY
NO_PROXY
PROXY_CA_CERT_B64
SBX_AGENT
WORKSPACE_DIR
http_proxy
https_proxy
no_proxy

### mounts under /home/agent and the project
/d/Dev/AI-Environment/Claude-Sandbox/agent-test/ws/kiro/project virtiofs rw,nosuid,nodev,relatime

### skills folders
/home/agent/.agents/skills: missing
/home/agent/.claude/skills: missing
/home/agent/.codex/skills: missing
/home/agent/.copilot/skills: missing
/home/agent/.cursor/skills: missing
/home/agent/.factory/skills: missing
/home/agent/.kiro/skills: missing
/home/agent/.config/devin/skills: missing
/home/agent/.config/opencode/skills: missing

### guidance files (AGENTS.md, KIRO.md, CLAUDE.md, copilot-instructions.md, steering)
== /d/Dev/AI-Environment/Claude-Sandbox/agent-test/ws/kiro/KIRO.md (17258 bytes), first lines:
## Environment Persistence

This sandbox has a persistent environment file at `/etc/sandbox-persistent.sh`.

### project folder and its parent, as seen inside
total 9
drwxr-xr-x 1 agent agent    0 Dec  5 01:46 .
drwxr-xr-t 4 agent agent 4096 Dec  5 01:47 ..
drwxr-xr-x 1 agent agent 4096 Dec  5 01:46 .git
drwxr-xr-x 1 agent agent    0 Dec  5 01:46 .t
-rwxrwxrwx 1 agent agent   44 Dec  5 01:46 README.md
total 32
drwxr-xr-t 4 agent agent  4096 Dec  5 01:47 .
drwxr-xr-t 3 root  root   4096 Dec  5 01:47 ..
-rw-r--r-- 1 agent agent 17258 Dec  5 01:47 KIRO.md
drwxr-xr-x 2 agent agent  4096 Dec  5 01:47 kits-agent-context
drwxr-xr-x 1 agent agent     0 Dec  5 01:46 project

### agent config files (no credentials)

### agent state folders
== ls /home/agent/.kiro
settings
== ls /home/agent/.local/share/kiro-cli
data.sqlite3
run-receipts
telemetry-export-drops.lock

### GitHub from inside
$ gh auth status
github.com
  ✓ Logged in to github.com account mookeyj79 (GH_TOKEN)
  - Active account: true
  - Git operations protocol: https
  - Token: gho_************************************
  - Token scopes: 'gist', 'read:org', 'repo', 'workflow'
$ git config --get-regexp credential
$ curl api.github.com
200
$ git ls-remote (read)
e3cdfb0c8dbd67715eccfe49524b0699b9cb35e2	HEAD
$ git push --dry-run (authenticates, changes nothing)
To https://github.com/mookeyj79/Claude-Sandbox
 * [new branch]      HEAD -> agent-test-dry-run
(exit 0)
```

#### kiro 5. host: written beside the project

```
New in D:\Dev\AI-Environment\Claude-Sandbox\agent-test\ws\kiro outside project: nothing
Project top level: .git, .t, README.md
```

#### kiro 3. create with the store at ~/.agents/skills

```
> sbx create --no-input --name t-kiro-2 kiro D:\Dev\AI-Environment\Claude-Sandbox\agent-test\ws\kiro\project C:\Users\<user>\AppData\Local\DockerSandboxes\sandboxes\state\agent-skills:/home/agent/.agents/skills:ro
  ○ kiro — now ships as a kit; resolving docker.io/sbx/kiro:latest

SANDBOX
  Name:       t-kiro-2
  Agent:      kiro
  Kit:        docker.io/sbx/kiro@sha256:84f4ccb3987e8f42c12473649dc7e65b8268ebed8f5e38ef5f37a8ab79685dd1
  Workspace:  D:\Dev\AI-Environment\Claude-Sandbox\agent-test\ws\kiro\project → /d/Dev/AI-Environment/Claude-Sandbox/agent-test/ws/kiro/project (rw)
              C:\Users\<user>\AppData\Local\DockerSandboxes\sandboxes\state\agent-skills → /home/agent/.agents/skills (ro)
  Image:      docker.io/sbx/kiro@sha256:84f4ccb3987e8f42c12473649dc7e65b8268ebed8f5e38ef5f37a8ab79685dd1
  CPU:        8
  Memory:     7.9 GiB

IMAGE
  ○ image — checking…
  ✓ image — ready
error: mount "C:\\Users\\<user>\\AppData\\Local\\DockerSandboxes\\sandboxes\\state\\agent-skills" overlaps Sandboxes configuration, data, state or credentials; choose a narrower host source or explicitly enable mounts.allowSensitiveState
(exit 1)
```

## Host

#### 9. host commands on PATH

```
kiro          -
kiro-cli      -
cursor        -
cursor-agent  -
agent         -
codex         -
copilot       -
devin         -
droid         -
docker-agent  -
docker agent version: docker agent version v1.162.0 Commit: 0620ffb8b05e3fe57e2c7b13a401797d30c2d0e5
```

## Skills import

#### sbx skills import --help

```
> sbx skills import --help
EXPERIMENTAL: this command may change or be removed in future releases.

Description:
  Import skills installed for supported coding agents on this machine.
  Directories are checked in order:

  1. ~/.agents/skills
  2. ~/.claude/skills
  3. ~/.config/opencode/skills
  4. ~/.copilot/skills
  5. ~/.cursor/skills
  6. ~/.factory/skills

  The first copy of each skill is used. Importing replaces an existing skill
  completely, including removing obsolete files; --force skips confirmation.
  Top-level directory symlinks are followed; symlinks within skills are skipped.

Usage:
  sbx skills import [flags]

Examples:
  sbx skills import

  # Preview without changing anything
  sbx skills import --dry-run

Flags:
      --dry-run   Preview which skills would be imported without copying anything
  -f, --force     Overwrite existing skills without prompting
  -h, --help      help for import
  -v, --verbose   Also list the checked directories that do not exist

Global Flags:
      --cloud      Dispatch to Docker Cloud Sandboxes API instead of local sandboxd (supported by a growing set of verbs — run 'sbx --cloud --help' for the current list)
  -D, --debug      Enable debug logging
      --no-input   Never prompt; commands that need an answer fail with the command to run instead
(exit 0)
```

#### 10. sbx skills import --dry-run

```
> sbx skills import --dry-run --no-input
Skills directory found at C:\Users\<user>\.claude\skills:
Would import skill "reverse-engineer-anything"
Would import skill "synced"
Dry run: 2 skills would be imported into C:\Users\<user>\AppData\Local\DockerSandboxes\sandboxes\state\agent-skills
(exit 0)
```
