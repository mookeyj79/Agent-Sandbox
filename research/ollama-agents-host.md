# Ollama from a sandbox: host check

Raw output for "Check each included agent against an Ollama server from a sandbox" (#91, map #50), from `research/ollama-agents.ps1` run on the host. Tokens are redacted. The resolution is the comment on #91.

2026-12-05T11:30:30.4940157-06:00, Microsoft Windows 10.0.26200, PowerShell 7.7.0

#### sbx version

```
> sbx version
sbx version v0.55.0 4e3a1998da25c1634f14e4c6ddc6ccefc9904449 (build 46438929366.1)
(exit 0)
```

#### sbx policy ls

```
> sbx policy ls
POLICY                                 SOURCE   APPLIES TO                                    SUMMARY
500a8bc8-b438-4f2d-8d54-df0821c33c53   kit      sandbox:claude-ai-environment-48af6ad7-pxru   network: 8 allow
default-deny-all                       local    all                                           network: deny when no rule decides
local-policy                           local    all                                           network: 213 allow, 7 deny; filesystem read: 1 allow; filesystem write: 1 allow
(exit 0)
```

#### Ollama on the host

```
Ollama 0.40.19; OLLAMA_CONTEXT_LENGTH=

name                                         size caps
----                                         ---- ----
qwen3:8b                                     8.2B completion,tools,thinking
huihui_ai/qwen3-abliterated:8b-v2            8.2B completion,tools,thinking
svjack/Qwen3-4B-Instruct-2507-heretic:latest 4.0B completion,tools,thinking

Model used: qwen3:8b
```

## opencode

#### opencode create

```
> sbx create --no-input --name ol-opencode opencode D:\Dev\AI-Environment\host-checks\ws-ollama\opencode
  ○ opencode — now ships as a kit; resolving docker.io/sbx/opencode:latest

SANDBOX
  Name:       ol-opencode
  Agent:      opencode
  Kit:        docker.io/sbx/opencode@sha256:93dcef5816fb65a31f58771039a87f5a0f5840717d7babefa688c1facb6330e7
  Workspace:  D:\Dev\AI-Environment\host-checks\ws-ollama\opencode → /d/Dev/AI-Environment/host-checks/ws-ollama/opencode (rw)
  Skills:     122 entries · read-only
    Source:   C:\Users\<user>\AppData\Local\DockerSandboxes\sandboxes\state\agent-skills
    Target:   /home/agent/.config/opencode/skills
  Image:      docker.io/sbx/opencode@sha256:93dcef5816fb65a31f58771039a87f5a0f5840717d7babefa688c1facb6330e7
  CPU:        8
  Memory:     7.9 GiB

IMAGE
  ○ image — checking…
  ✓ image — ready
  ✓ OpenAI — using stored OAuth credentials

AGENT
  ✓ assembled kit image ready (cached)

  ✓ Created sandbox ol-opencode
(exit 0)
```

#### opencode checks (model qwen3:8b)

```
> sbx exec -w /d/Dev/AI-Environment/host-checks/ws-ollama/opencode ol-opencode bash /d/Dev/AI-Environment/host-checks/ws-ollama/opencode/.t/agent.sh opencode all qwen3:8b ollama-marker-67566.txt

### curl http://host.docker.internal:11434/api/tags
{"models":[{"name":"qwen3:8b","model":"qwen3:8b","modified_at":"2026-12-05T11:27:59.3588667-06:00","size":5225388164,"digest":"500a1f067a9f782620b40bee6f7b0c89e17ae61f686b92c24933e4ca4b2b8b41","details":{"parent_model":"","format":"gguf","family":"qwen3","families":["qwen3"],"parameter_size":"8.2B","quantization_level":"Q4_K_M","context_length":40960,"embedding_length":4096,"runner":"ggml"},"capabilities":["completion","tools","thinking"]},{"name":"huihui_ai/qwen3-abliterated:8b-v2","model":"huihui_ai/qwen3-abliterated:8b-v2","modified_at":"2026-11-27T00:28:00.677387-06:00","size":5027793060,"digest":"543f9deff86d8347fd96ea1f3e54e73861ea70d52def71d31ccaeaf013de6ba6","details":{"parent_model":"C:\\Users\\admin\\.ollama\\models\\blobs\\sha256-6da140c19a3625dc4e98e57a2d87cab5b5613854402f1f389def4540037541ab","format":"gguf","family":"qwen3","families":["qwen3"],"parameter_size":"8.2B","quantization_level":"Q4_K_M","context_length":40960,"embedding_length":4096,"runner":"ggml"},"capabilities":["completion","tools","thinking"]},{"name":"svjack/Qwen3-4B-Instruct-2507-heretic:latest","model":"svjack/Qwen3-4B-Instruct-2507-heretic:latest","modified_at":"2026-11-27T00:20:34.5331886-06:00","size":2497293252,"digest":"5e1b8f4ed17af7258e035631e163ea1568e46cf3df42fcb62d3bc8d6cfdc431e","details":{"parent_model":"/usr/share/ollama/.ollama/models/blobs/sha256-5d38e532cf33a5b56760bc7803aaabffb240d0604f1e389e4db148830c2bb747","format":"gguf","family":"qwen3","families":["qwen3"],"parameter_size":"4.0B","quantization_level":"Q4_K_M","context_length":262144,"embedding_length":2560,"runner":"ggml"},"capabilities":["completion","tools","thinking"]}]}
(HTTP 200, 0.084007s)
(curl exit 0)

### curl http://host.docker.internal:11434/v1/models
{"object":"list","data":[{"id":"qwen3:8b","object":"model","created":1796491679,"owned_by":"library"},{"id":"huihui_ai/qwen3-abliterated:8b-v2","object":"model","created":1795760880,"owned_by":"huihui_ai"},{"id":"svjack/Qwen3-4B-Instruct-2507-heretic:latest","object":"model","created":1795760434,"owned_by":"svjack"}]}

(HTTP 200)

### versions
opencode v2.4.5
jq: /usr/bin/jq
npm: none

### kit config before
{
  "$schema": "https://opencode.ai/config.json",
  "mcp": {
    "mcp-gateway": {
      "type": "remote",
      "url": "http://mcp-gateway.docker.internal/mcp",
      "enabled": true,
      "headers": {
        "Authorization": "Bearer proxy-managed"
      }
    }
  }
}

### default model before
{"model":null,"small_model":null}

### config with .provider.ollama
{"ollama":{"npm":"@ai-sdk/openai-compatible","name":"Ollama","options":{"baseURL":"http://host.docker.internal:11434/v1"},"models":{"qwen3:8b":{"name":"qwen3:8b"}}}}

### opencode models, ollama lines and errors (.provider)
ollama/huihui_ai/qwen3-abliterated:8b-v2
ollama/qwen3:8b
ollama/svjack/Qwen3-4B-Instruct-2507-heretic:latest

### opencode models count by provider (.provider)
     17 anthropic
     33 github-copilot
     18 google
      7 groq
      3 ollama
     20 openai
     12 opencode
    342 openrouter
      7 xai

### turn: opencode .provider
> opencode run -m ollama/qwen3:8b Use your shell tool to run ls -1 in the current directory, then reply with the exact file names it printed.

> build · qwen3:8b
$ ls -1
README.md
ollama-marker-67566.txt
> build · qwen3:8b
What would you like to do with these files? Here are some options:

1. **View contents** - Show me what's in README.md and ollama-marker-67566.txt
2. **Analyze files** - Check for specific patterns, errors, or metadata
3. **Modify files** - Make changes to either file (be specific about what you want altered)
4. **Compare files** - Show differences between the two files
5. **Create new file** - Generate a new file based on these files' content
6. **Other task** - Please describe what you'd like to accomplish with these files

Let me know how I can assist!
(exit 0)
TOOLCALL-SEEN: yes [opencode .provider]

### config with .providers.ollama
{"ollama":{"npm":"@ai-sdk/openai-compatible","name":"Ollama","options":{"baseURL":"http://host.docker.internal:11434/v1"},"models":{"qwen3:8b":{"name":"qwen3:8b"}}}}

### opencode models, ollama lines and errors (.providers)
ollama/qwen3:8b

### opencode models count by provider (.providers)
     17 anthropic
     33 github-copilot
     18 google
      7 groq
      1 ollama
     20 openai
     12 opencode
    342 openrouter
      7 xai

### turn: opencode .providers
> opencode run -m ollama/qwen3:8b Use your shell tool to run ls -1 in the current directory, then reply with the exact file names it printed.
Error: Unsupported package for ollama/qwen3:8b: 
(exit 1)
TOOLCALL-SEEN: no [opencode .providers]

### @ai-sdk/openai-compatible on disk

### default model after
{"model":null,"small_model":null}
(exit 0)
```

#### opencode summary

```
TOOLCALL-SEEN: yes [opencode .provider]
TOOLCALL-SEEN: no [opencode .providers]
```

## codex

#### codex create

```
> sbx create --no-input --name ol-codex codex D:\Dev\AI-Environment\host-checks\ws-ollama\codex
  ○ codex — now ships as a kit; resolving docker.io/sbx/codex:latest

SANDBOX
  Name:       ol-codex
  Agent:      codex
  Kit:        docker.io/sbx/codex@sha256:08ea28243369deca28fc2328a975ef3638605969ca4e2983f586ecc45434f7ed
  Workspace:  D:\Dev\AI-Environment\host-checks\ws-ollama\codex → /d/Dev/AI-Environment/host-checks/ws-ollama/codex (rw)
  Skills:     122 entries · read-only
    Source:   C:\Users\<user>\AppData\Local\DockerSandboxes\sandboxes\state\agent-skills
    Target:   /home/agent/.agents/skills
  Image:      docker.io/sbx/codex@sha256:08ea28243369deca28fc2328a975ef3638605969ca4e2983f586ecc45434f7ed
  CPU:        8
  Memory:     7.9 GiB

IMAGE
  ○ image — checking…
  ○ image — pulling…
      08ea28243369 downloaded
      e6f586e4c8b7 downloaded
      2164c75350bd downloaded
      ac5c6614003f downloaded
      29edca09fc1b downloaded
      dea6d2c5dda2 downloaded
      11c18803f492 downloaded  388.9 MB
  ✓ image — ready
  ✓ OpenAI — using stored OAuth credentials

  ✓ Created sandbox ol-codex
(exit 0)
```

#### codex checks (model qwen3:8b)

```
> sbx exec -w /d/Dev/AI-Environment/host-checks/ws-ollama/codex ol-codex bash /d/Dev/AI-Environment/host-checks/ws-ollama/codex/.t/agent.sh codex all qwen3:8b ollama-marker-10600.txt

### curl http://host.docker.internal:11434/api/tags
{"models":[{"name":"qwen3:8b","model":"qwen3:8b","modified_at":"2026-12-05T11:27:59.3588667-06:00","size":5225388164,"digest":"500a1f067a9f782620b40bee6f7b0c89e17ae61f686b92c24933e4ca4b2b8b41","details":{"parent_model":"","format":"gguf","family":"qwen3","families":["qwen3"],"parameter_size":"8.2B","quantization_level":"Q4_K_M","context_length":40960,"embedding_length":4096,"runner":"ggml"},"capabilities":["completion","tools","thinking"]},{"name":"huihui_ai/qwen3-abliterated:8b-v2","model":"huihui_ai/qwen3-abliterated:8b-v2","modified_at":"2026-11-27T00:28:00.677387-06:00","size":5027793060,"digest":"543f9deff86d8347fd96ea1f3e54e73861ea70d52def71d31ccaeaf013de6ba6","details":{"parent_model":"C:\\Users\\admin\\.ollama\\models\\blobs\\sha256-6da140c19a3625dc4e98e57a2d87cab5b5613854402f1f389def4540037541ab","format":"gguf","family":"qwen3","families":["qwen3"],"parameter_size":"8.2B","quantization_level":"Q4_K_M","context_length":40960,"embedding_length":4096,"runner":"ggml"},"capabilities":["completion","tools","thinking"]},{"name":"svjack/Qwen3-4B-Instruct-2507-heretic:latest","model":"svjack/Qwen3-4B-Instruct-2507-heretic:latest","modified_at":"2026-11-27T00:20:34.5331886-06:00","size":2497293252,"digest":"5e1b8f4ed17af7258e035631e163ea1568e46cf3df42fcb62d3bc8d6cfdc431e","details":{"parent_model":"/usr/share/ollama/.ollama/models/blobs/sha256-5d38e532cf33a5b56760bc7803aaabffb240d0604f1e389e4db148830c2bb747","format":"gguf","family":"qwen3","families":["qwen3"],"parameter_size":"4.0B","quantization_level":"Q4_K_M","context_length":262144,"embedding_length":2560,"runner":"ggml"},"capabilities":["completion","tools","thinking"]}]}
(HTTP 200, 0.077617s)
(curl exit 0)

### curl http://host.docker.internal:11434/v1/models
{"object":"list","data":[{"id":"qwen3:8b","object":"model","created":1796491679,"owned_by":"library"},{"id":"huihui_ai/qwen3-abliterated:8b-v2","object":"model","created":1795760880,"owned_by":"huihui_ai"},{"id":"svjack/Qwen3-4B-Instruct-2507-heretic:latest","object":"model","created":1795760434,"owned_by":"svjack"}]}

(HTTP 200)

### versions
codex-cli 0.174.0

### kit config before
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
experimental_bearer_token = "<redacted>"
requires_openai_auth = false

[projects."/d/Dev/AI-Environment/host-checks/ws-ollama/codex"]
trust_level = "trusted"

[mcp_servers.mcp-gateway]
url = "http://mcp-gateway.docker.internal/mcp"
http_headers = { Authorization = "Bearer proxy-managed" }

### default model before
model_provider = "sandboxd"

### appended to config.toml

[model_providers.ollama]
name = "Ollama"
base_url = "http://host.docker.internal:11434/v1"
wire_api = "responses"

### turn: codex provider id ollama
> codex exec --skip-git-repo-check -c model_provider="ollama" -m qwen3:8b Use your shell tool to run ls -1 in the current directory, then reply with the exact file names it printed.
Error loading config.toml: model_providers contains reserved built-in provider IDs: `ollama`. Built-in providers cannot be overridden. Rename your custom provider (for example, `openai-custom`).
in `model_providers`
(exit 1)
TOOLCALL-SEEN: no [codex provider id ollama]

### appended to config.toml

[model_providers.agent-sandbox-ollama]
name = "Ollama"
base_url = "http://host.docker.internal:11434/v1"
wire_api = "responses"

### turn: codex provider id agent-sandbox-ollama
> codex exec --skip-git-repo-check -c model_provider="agent-sandbox-ollama" -m qwen3:8b Use your shell tool to run ls -1 in the current directory, then reply with the exact file names it printed.
Reading additional input from stdin...
OpenAI Codex v0.174.0
--------
workdir: /d/Dev/AI-Environment/host-checks/ws-ollama/codex
model: qwen3:8b
provider: agent-sandbox-ollama
approval: never
sandbox: danger-full-access
reasoning effort: none
reasoning summaries: none
session id: 01a24746-f394-7962-867c-f737977c567f
--------
user
Use your shell tool to run ls -1 in the current directory, then reply with the exact file names it printed.
warning: Model metadata for `qwen3:8b` not found. Defaulting to fallback metadata; this can degrade performance and cause issues.
ERROR: Reconnecting... 1/5
ERROR: Reconnecting... 2/5
ERROR: Reconnecting... 3/5
ERROR: Reconnecting... 4/5
ERROR: Reconnecting... 5/5
ERROR: stream disconnected before completion: request (9718 tokens) exceeds the available context size (4096 tokens), try increasing it
ERROR: stream disconnected before completion: request (9718 tokens) exceeds the available context size (4096 tokens), try increasing it
(exit 1)
TOOLCALL-SEEN: no [codex provider id agent-sandbox-ollama]

### turn: codex --oss, CODEX_OSS_BASE_URL
> env CODEX_OSS_BASE_URL=http://host.docker.internal:11434/v1 codex exec --oss --skip-git-repo-check -m qwen3:8b Use your shell tool to run ls -1 in the current directory, then reply with the exact file names it printed.
Error: No default OSS provider configured. Use --local-provider=provider or set oss_provider to one of: lmstudio, ollama in config.toml
(exit 1)
TOOLCALL-SEEN: no [codex --oss, CODEX_OSS_BASE_URL]

### default model after
model_provider = "sandboxd"
(exit 0)
```

#### codex summary

```
TOOLCALL-SEEN: no [codex provider id ollama]
TOOLCALL-SEEN: no [codex provider id agent-sandbox-ollama]
TOOLCALL-SEEN: no [codex --oss, CODEX_OSS_BASE_URL]
```

## copilot

#### copilot create

```
> sbx create --no-input --name ol-copilot copilot D:\Dev\AI-Environment\host-checks\ws-ollama\copilot
  ○ copilot — now ships as a kit; resolving docker.io/sbx/copilot:latest

SANDBOX
  Name:       ol-copilot
  Agent:      copilot
  Kit:        docker.io/sbx/copilot@sha256:2b5769bbd524d551ce436795a1b23ea956f8c2548f65835ff28e78334f15c12b
  Workspace:  D:\Dev\AI-Environment\host-checks\ws-ollama\copilot → /d/Dev/AI-Environment/host-checks/ws-ollama/copilot (rw)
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

  ✓ Created sandbox ol-copilot
(exit 0)
```

#### copilot checks (model qwen3:8b)

```
> sbx exec -w /d/Dev/AI-Environment/host-checks/ws-ollama/copilot ol-copilot bash /d/Dev/AI-Environment/host-checks/ws-ollama/copilot/.t/agent.sh copilot all qwen3:8b ollama-marker-16170.txt

### curl http://host.docker.internal:11434/api/tags
{"models":[{"name":"qwen3:8b","model":"qwen3:8b","modified_at":"2026-12-05T11:27:59.3588667-06:00","size":5225388164,"digest":"500a1f067a9f782620b40bee6f7b0c89e17ae61f686b92c24933e4ca4b2b8b41","details":{"parent_model":"","format":"gguf","family":"qwen3","families":["qwen3"],"parameter_size":"8.2B","quantization_level":"Q4_K_M","context_length":40960,"embedding_length":4096,"runner":"ggml"},"capabilities":["completion","tools","thinking"]},{"name":"huihui_ai/qwen3-abliterated:8b-v2","model":"huihui_ai/qwen3-abliterated:8b-v2","modified_at":"2026-11-27T00:28:00.677387-06:00","size":5027793060,"digest":"543f9deff86d8347fd96ea1f3e54e73861ea70d52def71d31ccaeaf013de6ba6","details":{"parent_model":"C:\\Users\\admin\\.ollama\\models\\blobs\\sha256-6da140c19a3625dc4e98e57a2d87cab5b5613854402f1f389def4540037541ab","format":"gguf","family":"qwen3","families":["qwen3"],"parameter_size":"8.2B","quantization_level":"Q4_K_M","context_length":40960,"embedding_length":4096,"runner":"ggml"},"capabilities":["completion","tools","thinking"]},{"name":"svjack/Qwen3-4B-Instruct-2507-heretic:latest","model":"svjack/Qwen3-4B-Instruct-2507-heretic:latest","modified_at":"2026-11-27T00:20:34.5331886-06:00","size":2497293252,"digest":"5e1b8f4ed17af7258e035631e163ea1568e46cf3df42fcb62d3bc8d6cfdc431e","details":{"parent_model":"/usr/share/ollama/.ollama/models/blobs/sha256-5d38e532cf33a5b56760bc7803aaabffb240d0604f1e389e4db148830c2bb747","format":"gguf","family":"qwen3","families":["qwen3"],"parameter_size":"4.0B","quantization_level":"Q4_K_M","context_length":262144,"embedding_length":2560,"runner":"ggml"},"capabilities":["completion","tools","thinking"]}]}
(HTTP 200, 0.082708s)
(curl exit 0)

### curl http://host.docker.internal:11434/v1/models
{"object":"list","data":[{"id":"qwen3:8b","object":"model","created":1796491679,"owned_by":"library"},{"id":"huihui_ai/qwen3-abliterated:8b-v2","object":"model","created":1795760880,"owned_by":"huihui_ai"},{"id":"svjack/Qwen3-4B-Instruct-2507-heretic:latest","object":"model","created":1795760434,"owned_by":"svjack"}]}

(HTTP 200)

### versions
GitHub Copilot CLI 1.0.121.
Run 'copilot update' to check for updates.

### copilot --help, model and provider lines
Start an interactive session to chat with Copilot, or use -p/--prompt for
      --allow-all
          Enable all permissions (equivalent to --allow-all-tools
          --allow-all-paths --allow-all-urls)
      --allow-all-mcp-server-instructions
      --allow-all-paths
      --allow-all-tools
      --allow-all-urls
          over --allow-all-tools when the judge engages. Ignored, with
          Only these tools will be available to the model
          Blind model evaluation: hide model identity and usage details
          for this launch (requires --model). Disables the Sessions sidebar.
          (requires -p/--prompt and DECISIONS_API opt-in via
          --allow-all and --yolo. Run `copilot help permissions`
          These tools will not be available to the model
          orchestration); combine with -i, -p, or piped stdin
      --model <model>
          Set the AI model to use (use 'auto' to let Copilot pick
  -p, --prompt <text>
          Set the reasoning effort level; supported levels depend on the model [possible values: none, minimal, low, medium, high, xhigh, max]
          reaches a tool result another way still goes to the model
          reasoning tokens per model and per agent (main and each
      --yolo
          Enable all permissions (equivalent to --allow-all-tools
          --allow-all-paths --allow-all-urls)
  providers        Models and providers (BYOK)
  providers-env    Provider environment variables (legacy)
  providers-local  Models you bring or run yourself
  $ copilot -p "Fix the bug in main.js" --allow-all-tools
  # Ask a decision model a yes/no question (POSIX shell; API opt-in required)

### ~/.copilot
total 24
drwxr-xr-x 4 agent agent 4096 Dec  5 17:37 .
drwxr-xr-x 1 agent agent 4096 Dec  5 17:37 ..
-rw-r--r-- 1 agent agent    0 Dec  5 17:37 .mcp-config.lock
-rw-r--r-- 1 agent agent   77 Dec  5 17:37 config.json
drwx------ 2 agent agent 4096 Dec  5 17:37 logs
-rw------- 1 agent agent  243 Dec  5 17:37 mcp-config.json
drwxr-xr-x 2 agent agent 4096 Dec  5 17:37 skills

### providers.json before
(no /home/agent/.copilot/providers.json)

### env, COPILOT/OLLAMA names only
COPILOT_AUTO_UPDATE
COPILOT_GITHUB_TOKEN
COPILOT_KIT_REASONING_EFFORT
COPILOT_KIT_MODEL

### turn: copilot, no providers.json
> copilot -p Use your shell tool to run ls -1 in the current directory, then reply with the exact file names it printed. --model ollama/qwen3:8b --yolo
Error executing prompt: Error: Provider model 'ollama/qwen3:8b' is not registered
(exit 1)
TOOLCALL-SEEN: no [copilot, no providers.json]

### turn: copilot, OLLAMA_HOST only
> env OLLAMA_HOST=http://host.docker.internal:11434 copilot -p Use your shell tool to run ls -1 in the current directory, then reply with the exact file names it printed. --model ollama/qwen3:8b --yolo
Error executing prompt: Error: Provider model 'ollama/qwen3:8b' is not registered
(exit 1)
TOOLCALL-SEEN: no [copilot, OLLAMA_HOST only]

### providers.json written (completions)
{"providers":[{"name":"ollama","type":"openai","baseUrl":"http://host.docker.internal:11434/v1","wireApi":"completions"}],"models":[{"id":"qwen3:8b","provider":"ollama"}]}

### turn: copilot, providers.json, wireApi completions
> copilot -p Use your shell tool to run ls -1 in the current directory, then reply with the exact file names it printed. --model ollama/qwen3:8b --yolo
 / Search "*" 3 files found

 / Search "**/*" in ollama-marker-16170.txt, .t/agent.sh 5 files found

 / Search "*.{sh,txt}" in ./.t 3 files found


Exiting…
 ● Operation cancelled by user



Changes    +0 -0
Duration   4m 59s
Tokens     ↑ 6.2k (12 cached) • ↓ 1.9k
Resume     copilot --resume=eabaf77a-c9f5-4699-be2d-472e8e9715e2
(exit 124, timed out after 300 s)
TOOLCALL-SEEN: yes [copilot, providers.json, wireApi completions]

### providers.json written (responses)
{"providers":[{"name":"ollama","type":"openai","baseUrl":"http://host.docker.internal:11434/v1","wireApi":"responses"}],"models":[{"id":"qwen3:8b","provider":"ollama"}]}

### turn: copilot, providers.json, wireApi responses
> copilot -p Use your shell tool to run ls -1 in the current directory, then reply with the exact file names it printed. --model ollama/qwen3:8b --yolo

400 request (17713 tokens) exceeds the available context size (4096 tokens), try increasing it


Changes    +0 -0
Duration   1s
Resume     copilot --resume=19e4f2cc-3e64-4699-8002-92b9a9f2acae
(exit 1)
TOOLCALL-SEEN: no [copilot, providers.json, wireApi responses]
(exit 0)
```

#### copilot summary

```
TOOLCALL-SEEN: no [copilot, no providers.json]
TOOLCALL-SEEN: no [copilot, OLLAMA_HOST only]
TOOLCALL-SEEN: yes [copilot, providers.json, wireApi completions]
TOOLCALL-SEEN: no [copilot, providers.json, wireApi responses]
```

## docker-agent

#### docker-agent create

```
> sbx create --no-input --name ol-docker-agent docker-agent D:\Dev\AI-Environment\host-checks\ws-ollama\docker-agent
  ○ docker-agent — now ships as a kit; resolving docker.io/sbx/docker-agent:latest

SANDBOX
  Name:       ol-docker-agent
  Agent:      docker-agent
  Kit:        docker.io/sbx/docker-agent@sha256:523e9cd0a97c3b4b8143453c2af2fe9d8fe1c12986a5775b1147e4f4396f730d
  Workspace:  D:\Dev\AI-Environment\host-checks\ws-ollama\docker-agent → /d/Dev/AI-Environment/host-checks/ws-ollama/docker-agent (rw)
  Image:      docker.io/sbx/docker-agent@sha256:523e9cd0a97c3b4b8143453c2af2fe9d8fe1c12986a5775b1147e4f4396f730d
  CPU:        8
  Memory:     7.9 GiB

IMAGE
  ○ image — checking…
  ○ image — pulling…
      523e9cd0a97c downloaded
      799f74791f0a downloaded
      c9ae53a77078 downloaded
      15efc54c93a4 downloaded
      5dd8154e7c73 downloaded
      0f9055b35e62 downloaded
      d0a543f96592 downloaded  276.7 MB
  ✓ image — ready

  ✓ Created sandbox ol-docker-agent
(exit 0)
```

#### docker-agent checks (model qwen3:8b)

```
> sbx exec -w /d/Dev/AI-Environment/host-checks/ws-ollama/docker-agent ol-docker-agent bash /d/Dev/AI-Environment/host-checks/ws-ollama/docker-agent/.t/agent.sh docker-agent all qwen3:8b ollama-marker-94011.txt

### curl http://host.docker.internal:11434/api/tags
{"models":[{"name":"qwen3:8b","model":"qwen3:8b","modified_at":"2026-12-05T11:27:59.3588667-06:00","size":5225388164,"digest":"500a1f067a9f782620b40bee6f7b0c89e17ae61f686b92c24933e4ca4b2b8b41","details":{"parent_model":"","format":"gguf","family":"qwen3","families":["qwen3"],"parameter_size":"8.2B","quantization_level":"Q4_K_M","context_length":40960,"embedding_length":4096,"runner":"ggml"},"capabilities":["completion","tools","thinking"]},{"name":"huihui_ai/qwen3-abliterated:8b-v2","model":"huihui_ai/qwen3-abliterated:8b-v2","modified_at":"2026-11-27T00:28:00.677387-06:00","size":5027793060,"digest":"543f9deff86d8347fd96ea1f3e54e73861ea70d52def71d31ccaeaf013de6ba6","details":{"parent_model":"C:\\Users\\admin\\.ollama\\models\\blobs\\sha256-6da140c19a3625dc4e98e57a2d87cab5b5613854402f1f389def4540037541ab","format":"gguf","family":"qwen3","families":["qwen3"],"parameter_size":"8.2B","quantization_level":"Q4_K_M","context_length":40960,"embedding_length":4096,"runner":"ggml"},"capabilities":["completion","tools","thinking"]},{"name":"svjack/Qwen3-4B-Instruct-2507-heretic:latest","model":"svjack/Qwen3-4B-Instruct-2507-heretic:latest","modified_at":"2026-11-27T00:20:34.5331886-06:00","size":2497293252,"digest":"5e1b8f4ed17af7258e035631e163ea1568e46cf3df42fcb62d3bc8d6cfdc431e","details":{"parent_model":"/usr/share/ollama/.ollama/models/blobs/sha256-5d38e532cf33a5b56760bc7803aaabffb240d0604f1e389e4db148830c2bb747","format":"gguf","family":"qwen3","families":["qwen3"],"parameter_size":"4.0B","quantization_level":"Q4_K_M","context_length":262144,"embedding_length":2560,"runner":"ggml"},"capabilities":["completion","tools","thinking"]}]}
(HTTP 200, 0.101625s)
(curl exit 0)

### curl http://host.docker.internal:11434/v1/models
{"object":"list","data":[{"id":"qwen3:8b","object":"model","created":1796491679,"owned_by":"library"},{"id":"huihui_ai/qwen3-abliterated:8b-v2","object":"model","created":1795760880,"owned_by":"huihui_ai"},{"id":"svjack/Qwen3-4B-Instruct-2507-heretic:latest","object":"model","created":1795760434,"owned_by":"svjack"}]}

(HTTP 200)

### versions
docker-agent version v1.170.1
Commit: f2040185f1c06465d0a8130701f39f17a99d6aa9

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

### docker-agent exec --help
Error: unknown command "exec" for "docker-agent"
Run 'docker-agent --help' for usage.

### user config candidates
ls: cannot access '/home/agent/.cagent': No such file or directory
ls: cannot access '/home/agent/.config/docker-agent': No such file or directory
/home/agent:
total 80
drwxr-xr-x 1 agent agent  4096 Dec  5 17:43 .
drwxr-xr-x 1 root  root   4096 Dec  4 19:20 ..
-rwxr-xr-x 1 agent agent    42 Dec  4 14:30 .bash_profile
-rw-r--r-- 1 agent agent  4093 Dec  4 22:14 .bashrc
drwx------ 3 agent agent  4096 Dec  5 17:43 .config
drwxr-xr-x 3 agent agent    46 Dec  4 14:29 .docker
-rw-r--r-- 1 agent agent   284 Dec  5 17:43 .gitconfig
-rw-r--r-- 1 agent agent   131 Dec  5 17:43 .gitconfig_ignore_scope
-rw-r--r-- 1 agent agent    53 Dec  5 17:43 .gitconfig_workspace_ignore
-rw-r--r-- 1 agent agent    49 Dec  5 17:43 .gitignore_global
-rw-r--r-- 1 agent agent    49 Dec  5 17:43 .gitignore_template
drwxr-xr-x 5 agent agent    76 Dec  4 14:29 .local
-rw-r--r-- 1 agent agent 17411 Dec  5 17:43 AGENTS.md
drwxr-xr-x 2 agent agent  4096 Dec  5 17:43 kits-agent-context
drwxr-xr-x 2 agent agent    27 Dec  4 14:28 workspace

/home/agent/.config:
total 12
drwx------ 3 agent agent 4096 Dec  5 17:43 .
drwxr-xr-x 1 agent agent 4096 Dec  5 17:43 ..
drwx------ 2 agent agent 4096 Dec  5 17:43 cagent

/home/agent/.config/cagent:
total 8
drwx------ 2 agent agent 4096 Dec  5 17:43 .
drwx------ 3 agent agent 4096 Dec  5 17:43 ..
-rw-r--r-- 1 agent agent    0 Dec  5 17:43 .cagent_first_run

### agent file
models:
  ollama:
    provider: ollama
    model: "qwen3:8b"
    base_url: http://host.docker.internal:11434/v1
agents:
  root:
    model: ollama
    instruction: You are a helpful assistant. Use your tools when asked.
    toolsets:
      - type: shell

### turn: docker-agent exec
> docker-agent exec --yolo /home/agent/ollama-agent.yaml Use your shell tool to run ls -1 in the current directory, then reply with the exact file names it printed.
Error: unknown command "exec" for "docker-agent"
Run 'docker-agent --help' for usage.
(exit 1)
TOOLCALL-SEEN: no [docker-agent exec]

### turn: docker-agent run --exec
> docker-agent run --exec --yolo /home/agent/ollama-agent.yaml Use your shell tool to run ls -1 in the current directory, then reply with the exact file names it printed.
Okay, the user wants me to run the command 'ls -1' in the current directory and then reply with the exact file names it outputs. Let me think about how to approach this.

First, I need to use the shell tool provided. The function is called 'shell' and it takes arguments like cmd, cwd, and timeout. The user specified the current directory, so cwd should be '.' which is the default. The command is 'ls -1', which lists files in a one per line format. 

Wait, the user said to reply with the exact file names printed. So after executing the command, I need to capture the output and present it as the answer. Since each call runs in a fresh shell session, I don't have to worry about persistent state. 

I should structure the tool call correctly. The cmd parameter should be "ls -1". The cwd is the current directory, so I can leave it as default or explicitly set to "." to be safe. Timeout is 30 seconds by default, which should be fine for a simple ls command. 

Once the command is executed, the output will be the list of files and directories in the current directory, each on a separate line. Then, I need to format the response to show each filename exactly as they appear. 

I should make sure that the shell command is correctly formatted. Also, check if there are any special characters that might need escaping, but 'ls -1' is a standard command. 

So the tool call will be to the shell function with cmd "ls -1", and then the response will be the output of that command. Then, I can present the filenames in a list format as per the user's request.

Calling shell(
  cmd: "ls -1"
  cwd: "."
  timeout: 30
)

shell response → "README.md\nollama-marker-94011.txt"
Okay, the user asked to run `ls -1` in the current directory and then reply with the exact file names. I called the shell function with the command `ls -1`, current working directory as ".", and a timeout of 30 seconds. The response from the tool gave two files: README.md and ollama-marker-94011.txt. Now I need to present these names exactly as they were printed. Since `ls -1` lists each file on a separate line, I should just list them line by line. Let me check if there's any extra space or formatting, but the response seems straightforward. So I'll reply with both filenames, each on their own line.


README.md
ollama-marker-94011.txt
(exit 0)
TOOLCALL-SEEN: yes [docker-agent run --exec]

### turn: docker-agent run, alias ollama/qwen3:8b
> docker-agent run --exec --yolo --model ollama/qwen3:8b Use your shell tool to run ls -1 in the current directory, then reply with the exact file names it printed.
Error: normalizing OCI reference /d/Dev/AI-Environment/host-checks/ws-ollama/docker-agent/Use your shell tool to run ls -1 in the current directory, then reply with the exact file names it printed.: parsing registry reference /d/Dev/AI-Environment/host-checks/ws-ollama/docker-agent/Use your shell tool to run ls -1 in the current directory, then reply with the exact file names it printed.: could not parse reference: /d/Dev/AI-Environment/host-checks/ws-ollama/docker-agent/Use your shell tool to run ls -1 in the current directory, then reply with the exact file names it printed.
(exit 1)
TOOLCALL-SEEN: no [docker-agent run, alias ollama/qwen3:8b]
(exit 0)
```

#### docker-agent summary

```
TOOLCALL-SEEN: no [docker-agent exec]
TOOLCALL-SEEN: yes [docker-agent run --exec]
TOOLCALL-SEEN: no [docker-agent run, alias ollama/qwen3:8b]
```

## Dead server

#### opencode with Ollama stopped

```
> sbx exec -w /d/Dev/AI-Environment/host-checks/ws-ollama/opencode ol-opencode bash /d/Dev/AI-Environment/host-checks/ws-ollama/opencode/.t/agent.sh opencode tags qwen3:8b none
  ✓ sandbox ol-opencode — started

### curl http://host.docker.internal:11434/api/tags
sbx proxy: upstream request to localhost:11434 failed: dial tcp [::1]:11434: connectex: No connection could be made because the target machine actively refused it.

(HTTP 502, 0.012413s)
(curl exit 0)

### curl http://host.docker.internal:11434/v1/models
sbx proxy: upstream request to localhost:11434 failed: dial tcp [::1]:11434: connectex: No connection could be made because the target machine actively refused it.

(HTTP 502)
(exit 0)
```

#### codex with Ollama stopped

```
> sbx exec -w /d/Dev/AI-Environment/host-checks/ws-ollama/codex ol-codex bash /d/Dev/AI-Environment/host-checks/ws-ollama/codex/.t/agent.sh codex tags qwen3:8b none
  ✓ sandbox ol-codex — started

### curl http://host.docker.internal:11434/api/tags
sbx proxy: upstream request to localhost:11434 failed: dial tcp [::1]:11434: connectex: No connection could be made because the target machine actively refused it.

(HTTP 502, 0.033394s)
(curl exit 0)

### curl http://host.docker.internal:11434/v1/models
sbx proxy: upstream request to localhost:11434 failed: dial tcp [::1]:11434: connectex: No connection could be made because the target machine actively refused it.

(HTTP 502)
(exit 0)
```

#### copilot with Ollama stopped

```
> sbx exec -w /d/Dev/AI-Environment/host-checks/ws-ollama/copilot ol-copilot bash /d/Dev/AI-Environment/host-checks/ws-ollama/copilot/.t/agent.sh copilot tags qwen3:8b none
  ✓ sandbox ol-copilot — started

### curl http://host.docker.internal:11434/api/tags
sbx proxy: upstream request to localhost:11434 failed: dial tcp [::1]:11434: connectex: No connection could be made because the target machine actively refused it.

(HTTP 502, 0.008157s)
(curl exit 0)

### curl http://host.docker.internal:11434/v1/models
sbx proxy: upstream request to localhost:11434 failed: dial tcp [::1]:11434: connectex: No connection could be made because the target machine actively refused it.

(HTTP 502)
(exit 0)
```

#### docker-agent with Ollama stopped

```
> sbx exec -w /d/Dev/AI-Environment/host-checks/ws-ollama/docker-agent ol-docker-agent bash /d/Dev/AI-Environment/host-checks/ws-ollama/docker-agent/.t/agent.sh docker-agent tags qwen3:8b none
  ✓ sandbox ol-docker-agent — started

### curl http://host.docker.internal:11434/api/tags
sbx proxy: upstream request to localhost:11434 failed: dial tcp [::1]:11434: connectex: No connection could be made because the target machine actively refused it.

(HTTP 502, 0.037087s)
(curl exit 0)

### curl http://host.docker.internal:11434/v1/models
sbx proxy: upstream request to localhost:11434 failed: dial tcp [::1]:11434: connectex: No connection could be made because the target machine actively refused it.

(HTTP 502)
(exit 0)
```
