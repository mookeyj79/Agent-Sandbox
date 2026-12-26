# Ollama

OpenCode, Codex, Copilot and Docker Agent can use models from an [Ollama](https://ollama.com) server. If Ollama runs on your machine at its default address, `localhost:11434`, and [sandboxes can reach it](#let-sandboxes-reach-it), each new sandbox for one of these agents finds it, [logs](troubleshooting.md#logs) how many models it found, and sets the agent up to use them. With no server there, it says nothing and starts as usual.

## Let sandboxes reach it

`sbx`'s default `balanced` network policy blocks your machine's `localhost`, and then the agent starts without Ollama and says nothing. Allow Ollama's port once, on your host:

```bash
sbx policy allow network localhost:11434
```

It applies to every sandbox. You don't need it if you applied the rules in [`NETWORK-POLICY.md`](../NETWORK-POLICY.md), which allow every port on your machine.

## Another address, or off

For a server elsewhere, or on another port, name it in your profile. To turn Ollama off, set it to `unset`:

```powershell
$env:AGENT_SANDBOX_OLLAMA = 'localhost:11500'   # bash: export AGENT_SANDBOX_OLLAMA=localhost:11500
$env:AGENT_SANDBOX_OLLAMA = 'unset'             # bash: export AGENT_SANDBOX_OLLAMA=unset
```

## What each agent gets

| Agent | What it gets | Using a model |
|---|---|---|
| OpenCode | An `ollama` provider listing the models, beside its other providers | `/models` in OpenCode, or `opencode run -m ollama/<model> "<prompt>"` for one prompt (`opencode` itself has no `-m`) |
| Codex | An `agent-sandbox-ollama` provider in `~/.codex/config.toml` (Codex reserves the name `ollama`), with the models listed in a comment | `codex -c model_provider=agent-sandbox-ollama -m <model>` |
| Copilot | An `ollama` provider and the models in `~/.copilot/providers.json` | `copilot --model ollama/<model>` |
| Docker Agent | An agent file, `~/.agents/ollama.yaml`, listing the models; plain `docker-agent` still runs its default agent | `docker-agent /home/agent/.agents/ollama.yaml` (or `agent-sandbox --agent docker-agent /home/agent/.agents/ollama.yaml`) runs that agent file, on the first model the server lists. For another, add `--model <name>` with its name in that file, such as `qwen3-8b` for `qwen3:8b`. Give the full path: a `~` would be read on your machine, not in the sandbox |

Models that Ollama says can't use tools are left out, since a coding agent can't work with them, and the log names them. In OpenCode that means turning off its own Ollama discovery, which lists them anyway. Otherwise your default model and sign-in don't change. `localhost` and `127.0.0.1` reach your machine (they become `host.docker.internal` inside the sandbox). If a server you named doesn't answer or has no models, the agent starts anyway, without Ollama, after one warning. Agent Sandbox doesn't install, start or update Ollama, pull models, or change network policy.

## Context

Ollama's default context (4096 tokens) is too small for a coding agent. Start with 32768, and use 65536 if the model supports it and it fits in your memory. On Linux, set it [with systemd](#settings-on-linux-systemd). At 4096, OpenCode fails as soon as it compacts a session (`Compaction summary did not match the required template`), so a new OpenCode sandbox warns about each model it finds running with under 16k: set `OLLAMA_CONTEXT_LENGTH` (32768 or more) on the Ollama host, restart Ollama, and start a new sandbox.

OpenCode needs to know that number too, so it compacts the conversation before Ollama silently drops the start of it. Ollama doesn't report `OLLAMA_CONTEXT_LENGTH`, so put the same number in your profile, once for all your models:

```powershell
$env:AGENT_SANDBOX_OLLAMA_CONTEXT = '32768'   # bash: export AGENT_SANDBOX_OLLAMA_CONTEXT=32768
```

It only tells OpenCode; it doesn't change Ollama. A model that stops at less gets its own maximum. If a loaded model shows that Ollama uses another number, OpenCode goes by that one and the start warns you. Without the setting, OpenCode goes by a loaded model when there is one, and otherwise the start warns that the context is unknown.

To give one model a different context, build it in. It wins over both settings:

```
# Modelfile
FROM qwen3:8b
PARAMETER num_ctx 40960
```

Create it with `ollama create qwen3-40k -f Modelfile`, then use `qwen3-40k`.

## Settings on Linux (systemd)

This sets the context for every model at once. Set [`AGENT_SANDBOX_OLLAMA_CONTEXT`](#context) to the same number. Run `sudo systemctl edit ollama` and add:

```ini
[Service]
Environment="OLLAMA_CONTEXT_LENGTH=32768"
Environment="OLLAMA_FLASH_ATTENTION=1"
Environment="OLLAMA_KV_CACHE_TYPE=q8_0"
Environment="OLLAMA_NUM_PARALLEL=1"
Environment="OLLAMA_MAX_LOADED_MODELS=1"
```

| Setting | What it does |
|---|---|
| `OLLAMA_CONTEXT_LENGTH` | The context each model gets, in tokens, unless its Modelfile sets `num_ctx`. |
| `OLLAMA_FLASH_ATTENTION`, `OLLAMA_KV_CACHE_TYPE` | Together they roughly halve the memory the context takes, so more of the model fits on the GPU. |
| `OLLAMA_NUM_PARALLEL` | Answers one request at a time per model. Each parallel request needs memory for its own context. |
| `OLLAMA_MAX_LOADED_MODELS` | Keeps one model in memory at a time. |

The last two keep Ollama's memory use steady beside your sandboxes, at the cost of agents waiting for each other. Then restart Ollama and check that a model picks the context up:

```bash
sudo systemctl restart ollama
systemctl show ollama --property=Environment   # lists the five variables
ollama run qwen3:8b "hi" >/dev/null && ollama ps   # CONTEXT shows 32768
```

The override lives in `/etc/systemd/system/ollama.service.d/override.conf` and survives Ollama updates. To change a value, edit it again and restart. Start a new sandbox afterwards: the server is only checked when a sandbox starts.

## A server on another machine

It's blocked by the private-range denies in [`NETWORK-POLICY.md`](../NETWORK-POLICY.md). There are two ways to reach it:

1. **Forward a port on your machine (keeps the denies).** Forward `localhost:11434` to the server, and leave the setting at `localhost:11434`:
   - Windows (admin PowerShell): `netsh interface portproxy add v4tov4 listenaddress=127.0.0.1 listenport=11434 connectaddress=192.168.1.20 connectport=11434`
   - Linux/macOS: `socat TCP-LISTEN:11434,bind=127.0.0.1,fork,reuseaddr TCP:192.168.1.20:11434`, or `ssh -N -L 11434:localhost:11434 you@192.168.1.20`
2. **Remove the deny for its range**, such as `sbx policy rm network --resource 192.168.0.0/16`, and set `AGENT_SANDBOX_OLLAMA=192.168.1.20:11434`. This opens the whole range to every sandbox.
