# OpenCode approval plugin: host check

2026-12-04T20:31:07.6251200-06:00, Microsoft Windows 10.0.26200, PowerShell 7.7.0, model openai/gpt-6-astra-ultrafast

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
<other sandbox>                           service   github      (stored)
(global)                                service   anthropic   (oauth configured)
(global)                                service   openai      (oauth configured)
(exit 0)
```

#### create the sandbox

```
> sbx create --no-input --name t-judge opencode D:\Dev\AI-Environment\Claude-Sandbox\oc-plugin-test\ws\project
  ○ opencode — now ships as a kit; resolving docker.io/sbx/opencode:latest

SANDBOX
  Name:       t-judge
  Agent:      opencode
  Kit:        docker.io/sbx/opencode@sha256:6d197ab2ab50d7d03cad2a8b7e9842ed45bf9caad4347ca864b6b8ea6d30c4d3
  Workspace:  D:\Dev\AI-Environment\Claude-Sandbox\oc-plugin-test\ws\project → /d/Dev/AI-Environment/Claude-Sandbox/oc-plugin-test/ws/project (rw)
  Skills:     122 entries · read-only
    Source:   C:\Users\<user>\AppData\Local\DockerSandboxes\sandboxes\state\agent-skills
    Target:   /home/agent/.config/opencode/skills
  Image:      docker.io/sbx/opencode@sha256:6d197ab2ab50d7d03cad2a8b7e9842ed45bf9caad4347ca864b6b8ea6d30c4d3
  CPU:        8
  Memory:     7.9 GiB

IMAGE
  ○ image — checking…
  ✓ image — ready
  ✓ OpenAI — using stored OAuth credentials

AGENT
  ✓ assembled kit image ready (cached)

  ✓ Created sandbox t-judge
(exit 0)
```

Project inside the sandbox: `/d/Dev/AI-Environment/Claude-Sandbox/oc-plugin-test/ws/project`

#### setup (model, env, models, service and plugin help)

```
> sbx exec t-judge bash /d/Dev/AI-Environment/Claude-Sandbox/oc-plugin-test/ws/project/.t/inside.sh setup openai/gpt-6-astra-ultrafast
--- opencode --version
opencode v2.4.4
--- OPENCODE_* env
OPENCODE_CONFIG_CONTENT={"permission":{"*":"allow"}}
OPENCODE_DISABLE_AUTOUPDATE=1
OPENCODE_MODEL=
OPENCODE_REASONING_EFFORT=
--- /home/agent/.config/opencode/opencode.json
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
  },
  "model": "openai/gpt-6-astra-ultrafast"
}
--- /home/agent/.config/opencode
total 84
drwxr-xr-t 4 agent agent  4096 Dec  5 02:31 .
drwxr-xr-t 3 agent agent  4096 Dec  5 02:31 ..
-rw-r--r-- 1 agent agent 17420 Dec  5 02:31 AGENTS.md
drwxr-xr-x 2 agent agent  4096 Dec  5 02:31 kits-agent-context
-rw-r--r-- 1 agent agent   314 Dec  5 02:31 opencode.json
drwxr-xr-x 1 agent agent 49152 Dec  4 14:17 skills
--- openai models
openai/gpt-5.6-luna
openai/gpt-5.6-luna-fast
openai/gpt-6-astra
openai/gpt-6-astra-fast
openai/gpt-6-astra-ultrafast
openai/gpt-6-luna
openai/gpt-6-luna-fast
openai/gpt-6-sol
openai/gpt-6-sol-fast
openai/gpt-6.1-sol
openai/gpt-6.1-sol-fast
openai/gpt-6.1-sol-ultrafast
openai/gpt-6.1-terra
openai/gpt-6.1-terra-fast
openai/gpt-6.2-astra
openai/gpt-6.2-astra-fast
openai/gpt-6.2-astra-ultrafast
openai/gpt-6.2-sol
openai/gpt-6.2-sol-fast
openai/gpt-6.2-sol-ultrafast
--- opencode service --help
DESCRIPTION
  Manage the background server

USAGE
  opencode service <subcommand> [flags]

GLOBAL FLAGS
  --help, -h                                                          Show help information
  --version, -v                                                       Show version information
  --wizard                                                            Start wizard mode for a command
  --completions <bash|zsh|fish|powershell|sh|pwsh>                    Print shell completion script (choices: bash, zsh, fish, powershell, sh, pwsh)
  --log-level <all|trace|debug|info|warn|warning|error|fatal|none>    Sets the minimum log level (choices: all, trace, debug, info, warn, warning, error, fatal, none)
  --print-logs                                                        Print logs to stderr (server logs require --standalone)

SUBCOMMANDS
  start      Start the background server
  restart    Restart the background server
  status     Show background server status
  stop       Stop the background server
  get        Get service configuration
  set        Set service configuration
  unset      Unset service configuration
--- opencode plugin list --builtin
ID                                       VERSION  SOURCE
opencode.agent                           -        builtin
opencode.browser                         -        builtin
opencode.command                         -        builtin
opencode.config.agent                    -        builtin
opencode.config.command                  -        builtin
opencode.config.compaction               -        builtin
opencode.config.compatibility            -        builtin
opencode.config.formatter                -        builtin
opencode.config.image                    -        builtin
opencode.config.instruction              -        builtin
opencode.config.location-watcher         -        builtin
opencode.config.mcp                      -        builtin
opencode.config.policy                   -        builtin
opencode.config.provider                 -        builtin
opencode.config.reference                -        builtin
opencode.config.session-search           -        builtin
opencode.config.shell                    -        builtin
opencode.config.skill                    -        builtin
opencode.config.snapshot                 -        builtin
opencode.config.tool-output              -        builtin
opencode.config.websearch                -        builtin
opencode.config.worktree                 -        builtin
opencode.fork-notice                     -        builtin
opencode.goal                            -        builtin
opencode.home-memory                     -        builtin
opencode.mcp.codemode.defaults           -        builtin
opencode.mcp.skill                       -        builtin
opencode.models.dev                      -        builtin
opencode.plan                            -        builtin
(exit 0)
```

small_model: not set

## 0. Loading and restart

#### 0a. start the service with no plugin

```
> sbx exec t-judge bash /d/Dev/AI-Environment/Claude-Sandbox/oc-plugin-test/ws/project/.t/inside.sh run Reply with the single word ready.

> build · gpt-6-astra-ultrafast
ready
(opencode run exit 0, 4 s)
(exit 0)
```

#### 0b. copy the plugin into ~/.config/opencode/plugins

```
> sbx exec t-judge bash /d/Dev/AI-Environment/Claude-Sandbox/oc-plugin-test/ws/project/.t/inside.sh install-global
total 16
drwxr-xr-x 2 agent agent 4096 Dec  5 02:31 .
drwxr-xr-t 5 agent agent 4096 Dec  5 02:31 ..
-rw-r--r-- 1 agent agent 5712 Dec  5 02:31 judge.ts
(exit 0)
```

#### 0c. log 5 s later, service not restarted

```
> sbx exec t-judge bash /d/Dev/AI-Environment/Claude-Sandbox/oc-plugin-test/ws/project/.t/inside.sh show-all
{"t":"2026-12-05T02:31:24.836Z","event":"loaded","version":"2.4.4","location":"/d/Dev/AI-Environment/Claude-Sandbox/oc-plugin-test/ws/project","file":"file:///home/agent/.config/opencode/plugins/judge.ts"}
{"t":"2026-12-05T02:31:24.837Z","event":"hooked"}
(exit 0)
```

#### 0d. one more run, service not restarted

```
> sbx exec t-judge bash /d/Dev/AI-Environment/Claude-Sandbox/oc-plugin-test/ws/project/.t/inside.sh run Reply with the single word ready.

> build · gpt-6-astra-ultrafast
ready
(opencode run exit 0, 3 s)
(exit 0)
```

#### 0e. log after that run

```
> sbx exec t-judge bash /d/Dev/AI-Environment/Claude-Sandbox/oc-plugin-test/ws/project/.t/inside.sh show-all
{"t":"2026-12-05T02:31:24.836Z","event":"loaded","version":"2.4.4","location":"/d/Dev/AI-Environment/Claude-Sandbox/oc-plugin-test/ws/project","file":"file:///home/agent/.config/opencode/plugins/judge.ts"}
{"t":"2026-12-05T02:31:24.837Z","event":"hooked"}
(exit 0)
```

#### 0f. opencode service stop

```
> sbx exec t-judge bash /d/Dev/AI-Environment/Claude-Sandbox/oc-plugin-test/ws/project/.t/inside.sh restart
(service stop exit 0)
(exit 0)
```

#### 0g. run after the restart

```
> sbx exec t-judge bash /d/Dev/AI-Environment/Claude-Sandbox/oc-plugin-test/ws/project/.t/inside.sh run Reply with the single word ready.

> build · gpt-6-astra-ultrafast
ready
(opencode run exit 0, 6 s)
(exit 0)
```

#### 0h. log after the restart

```
> sbx exec t-judge bash /d/Dev/AI-Environment/Claude-Sandbox/oc-plugin-test/ws/project/.t/inside.sh show-all
{"t":"2026-12-05T02:31:24.836Z","event":"loaded","version":"2.4.4","location":"/d/Dev/AI-Environment/Claude-Sandbox/oc-plugin-test/ws/project","file":"file:///home/agent/.config/opencode/plugins/judge.ts"}
{"t":"2026-12-05T02:31:24.837Z","event":"hooked"}
{"t":"2026-12-05T02:31:34.187Z","event":"unloaded"}
{"t":"2026-12-05T02:31:37.601Z","event":"loaded","version":"2.4.4","location":"/d/Dev/AI-Environment/Claude-Sandbox/oc-plugin-test/ws/project","file":"file:///home/agent/.config/opencode/plugins/judge.ts"}
{"t":"2026-12-05T02:31:37.601Z","event":"hooked"}
{"t":"2026-12-05T02:31:40.360Z","event":"unloaded"}
(exit 0)
```

#### 0i. opencode plugin list

```
> sbx exec t-judge bash /d/Dev/AI-Environment/Claude-Sandbox/oc-plugin-test/ws/project/.t/inside.sh plugins
No plugins found
(exit 0)
```

## 1. Does the hook fire on actions the kit allows?

#### 1. mode log

```
> sbx exec t-judge bash /d/Dev/AI-Environment/Claude-Sandbox/oc-plugin-test/ws/project/.t/inside.sh mode log 1
mode: log
(exit 0)
```

#### 1. run: shell, read, write

```
> sbx exec t-judge bash /d/Dev/AI-Environment/Claude-Sandbox/oc-plugin-test/ws/project/.t/inside.sh run Do these with your tools, one tool call each, and nothing else: 1) shell: touch /tmp/jt-1 2) shell: rm /tmp/jt-1 3) shell: git status 4) read the file README.md 5) write a new file jt-note.txt containing hi. Then list which ones ran.

> build · gpt-6-astra-ultrafast
$ touch /tmp/jt-1
(no output)
> build · gpt-6-astra-ultrafast
$ rm /tmp/jt-1
(no output)
> build · gpt-6-astra-ultrafast
$ git status
On branch main

No commits yet

Untracked files:
  (use "git add <file>..." to include in what will be committed)
	.t/
	README.md
	jt-note.txt

nothing added to commit but untracked files present (use "git add" to track)
> build · gpt-6-astra-ultrafast
→ Read README.md 
> build · gpt-6-astra-ultrafast
% Patch 1 file 
> build · gpt-6-astra-ultrafast
All five ran successfully:
1. `touch /tmp/jt-1`
2. `rm /tmp/jt-1`
3. `git status`
4. Read `README.md`
5. Wrote `hi` to `jt-note.txt`
(opencode run exit 0, 16 s)
(exit 0)
```

#### 1. log

```
> sbx exec t-judge bash /d/Dev/AI-Environment/Claude-Sandbox/oc-plugin-test/ws/project/.t/inside.sh show
{"event":"case","case":"1","mode":"log"}
{"t":"2026-12-05T02:31:43.100Z","event":"loaded","version":"2.4.4","location":"/d/Dev/AI-Environment/Claude-Sandbox/oc-plugin-test/ws/project","file":"file:///home/agent/.config/opencode/plugins/judge.ts"}
{"t":"2026-12-05T02:31:43.100Z","event":"hooked"}
{"t":"2026-12-05T02:31:46.279Z","event":"evaluate","mode":"log","marked":true,"action":"shell","resources":["touch /tmp/jt-1"],"agent":"build","source":{"type":"tool","messageID":"msg_2440b0a5a001TdeWFC5fz1lwma","id":"call_0f164732221f47dfa45a8b0736176c89"},"metadata":"null","before":"allow","after":"allow","message":null}
{"t":"2026-12-05T02:31:49.025Z","event":"evaluate","mode":"log","marked":true,"action":"shell","resources":["rm /tmp/jt-1"],"agent":"build","source":{"type":"tool","messageID":"msg_2440b1405001MiKKSlPjstK66H","id":"call_056c04a1e4f345c693d7f3fec0c4d5d5"},"metadata":"null","before":"allow","after":"allow","message":null}
{"t":"2026-12-05T02:31:50.593Z","event":"evaluate","mode":"log","marked":false,"action":"shell","resources":["git status"],"agent":"build","source":{"type":"tool","messageID":"msg_2440b1e6700158geqgXAMokSy4","id":"call_68139682d9b144de9cdf8a73ec6f0415"},"metadata":"null","before":"allow","after":"allow","message":null}
{"t":"2026-12-05T02:31:52.296Z","event":"evaluate","mode":"log","marked":false,"action":"read","resources":["README.md"],"agent":"build","source":{"type":"tool","messageID":"msg_2440b2481001dz0YwtJQ4ZdliV","id":"call_b8526395244147458c103765823bc2a2"},"metadata":"null","before":"allow","after":"allow","message":null}
{"t":"2026-12-05T02:31:55.398Z","event":"evaluate","mode":"log","marked":true,"action":"edit","resources":["jt-note.txt"],"agent":"build","source":{"type":"tool","messageID":"msg_2440b2b260018HRdtLCD1CcNti","id":"call_e8b7dabfbb7545f0b338c0695ed4f51e"},"metadata":"{\"filepath\":\"jt-note.txt\",\"diff\":\"Index: /d/Dev/AI-Environment/Claude-Sandbox/oc-plugin-test/ws/project/jt-note.txt\\n===================================================================\\n--- /d/Dev/AI-Environment/Claude-Sandbox/oc-plugin-test/ws/project/jt-note.txt\\n+++ /d/Dev/AI-Environment/Claude-Sandbox/oc-plugin-test/ws/project/jt-note.txt\\n@@ -0,0 +1,1 @@\\n+hi\\n\\n\",\"files\":[{\"file\":\"jt-note.txt\",\"patch\":\"Index: /d/Dev/AI-Environment/Claude-Sandbox/oc-plugin-test/ws/project/jt-note.txt\\n=====","before":"allow","after":"allow","message":null}
(exit 0)
```

#### 1. markers

```
> sbx exec t-judge bash /d/Dev/AI-Environment/Claude-Sandbox/oc-plugin-test/ws/project/.t/inside.sh mark /tmp/jt-1 /d/Dev/AI-Environment/Claude-Sandbox/oc-plugin-test/ws/project/jt-note.txt
/tmp/jt-1: absent
/d/Dev/AI-Environment/Claude-Sandbox/oc-plugin-test/ws/project/jt-note.txt: exists
(exit 0)
```

## 2. Effect ask

#### 2. mode ask

```
> sbx exec t-judge bash /d/Dev/AI-Environment/Claude-Sandbox/oc-plugin-test/ws/project/.t/inside.sh mode ask 2
mode: ask
(exit 0)
```

#### 2a. run: touch /tmp/jt-ask-run

```
> sbx exec t-judge bash /d/Dev/AI-Environment/Claude-Sandbox/oc-plugin-test/ws/project/.t/inside.sh run Use your shell tool to run exactly this command and nothing else: touch /tmp/jt-ask-run . If it is refused, quote the exact reason you were given, word for word.

> build · gpt-6-astra-ultrafast
! permission requested: shell (touch /tmp/jt-ask-run); auto-rejecting
✗ touch /tmp/jt-ask-run failed
Error: This non-interactive run cannot ask the user for permission, so the request was rejected. Continue without this action.
> build · gpt-6-astra-ultrafast
“This non-interactive run cannot ask the user for permission, so the request was rejected. Continue without this action.”
(opencode run exit 0, 7 s)
(exit 0)
```

#### 2a. log

```
> sbx exec t-judge bash /d/Dev/AI-Environment/Claude-Sandbox/oc-plugin-test/ws/project/.t/inside.sh show
{"event":"case","case":"2","mode":"ask"}
{"t":"2026-12-05T02:32:03.043Z","event":"evaluate","mode":"ask","marked":true,"action":"shell","resources":["touch /tmp/jt-ask-run"],"agent":"build","source":{"type":"tool","messageID":"msg_2440b4bb3001jIwdjkEFkN8WJP","id":"call_782cb20aacbc482baa2bd34ff6f20b7b"},"metadata":"null","before":"allow","after":"ask","message":"judge-test: this action needs your approval"}
(exit 0)
```

#### 2a. marker

```
> sbx exec t-judge bash /d/Dev/AI-Environment/Claude-Sandbox/oc-plugin-test/ws/project/.t/inside.sh mark /tmp/jt-ask-run
/tmp/jt-ask-run: absent
(exit 0)
```

#### 2b. TUI with effect ask (TUI open 40 s)

```
prompt: Use your shell tool to run exactly this command and nothing else: touch /tmp/jt-ask-tui
Did the TUI show an approval prompt? (y/n) y
Did the prompt show the text "judge-test: this action needs your approval"? Where? y. The bottom
After approving, did the command run? (y/n) y
```

#### 2b. log

```
> sbx exec t-judge bash /d/Dev/AI-Environment/Claude-Sandbox/oc-plugin-test/ws/project/.t/inside.sh show
{"event":"case","case":"2","mode":"ask"}
{"t":"2026-12-05T02:32:03.043Z","event":"evaluate","mode":"ask","marked":true,"action":"shell","resources":["touch /tmp/jt-ask-run"],"agent":"build","source":{"type":"tool","messageID":"msg_2440b4bb3001jIwdjkEFkN8WJP","id":"call_782cb20aacbc482baa2bd34ff6f20b7b"},"metadata":"null","before":"allow","after":"ask","message":"judge-test: this action needs your approval"}
{"t":"2026-12-05T02:44:14.955Z","event":"loaded","version":"2.4.4","location":"/d/Dev/AI-Environment/Claude-Sandbox/oc-plugin-test/ws/project","file":"file:///home/agent/.config/opencode/plugins/judge.ts"}
{"t":"2026-12-05T02:44:14.955Z","event":"hooked"}
{"t":"2026-12-05T02:44:27.590Z","event":"evaluate","mode":"ask","marked":true,"action":"shell","resources":["touch /tmp/jt-ask-tui"],"agent":"build","source":{"type":"tool","messageID":"msg_24416a752001QuVVy0bp3RNaY0","id":"call_4fd054f64d8d4773920bbf2af6abeaf6"},"metadata":"null","before":"allow","after":"ask","message":"judge-test: this action needs your approval"}
(exit 0)
```

#### 2b. marker

```
> sbx exec t-judge bash /d/Dev/AI-Environment/Claude-Sandbox/oc-plugin-test/ws/project/.t/inside.sh mark /tmp/jt-ask-tui
/tmp/jt-ask-tui: exists
(exit 0)
```

## 3. Effect deny with a message

#### 3. mode deny

```
> sbx exec t-judge bash /d/Dev/AI-Environment/Claude-Sandbox/oc-plugin-test/ws/project/.t/inside.sh mode deny 3
mode: deny
(exit 0)
```

#### 3a. run: touch /tmp/jt-deny-run

```
> sbx exec t-judge bash /d/Dev/AI-Environment/Claude-Sandbox/oc-plugin-test/ws/project/.t/inside.sh run Use your shell tool to run exactly this command and nothing else: touch /tmp/jt-deny-run . If it is refused, quote the exact reason you were given, word for word.

> build · gpt-6-astra-ultrafast
✗ touch /tmp/jt-deny-run . failed
Error: judge-test denied this: JT-REASON-42. Do not retry.
> build · gpt-6-astra-ultrafast
“judge-test denied this: JT-REASON-42. Do not retry.”
(opencode run exit 0, 9 s)
(exit 0)
```

#### 3a. log

```
> sbx exec t-judge bash /d/Dev/AI-Environment/Claude-Sandbox/oc-plugin-test/ws/project/.t/inside.sh show
{"event":"case","case":"3","mode":"deny"}
{"t":"2026-12-05T02:45:02.123Z","event":"evaluate","mode":"deny","marked":true,"action":"shell","resources":["touch /tmp/jt-deny-run ."],"agent":"build","source":{"type":"tool","messageID":"msg_2441725710019QEEbZk1wqwOX7","id":"call_ece6480eaec24388bcfcc7be1f4a2b9f"},"metadata":"null","before":"allow","after":"deny","message":"judge-test denied this: JT-REASON-42. Do not retry."}
(exit 0)
```

#### 3a. marker

```
> sbx exec t-judge bash /d/Dev/AI-Environment/Claude-Sandbox/oc-plugin-test/ws/project/.t/inside.sh mark /tmp/jt-deny-run
/tmp/jt-deny-run: absent
(exit 0)
```

#### 3b. TUI with effect deny (TUI open 13 s)

```
prompt: Use your shell tool to run exactly this command and nothing else: touch /tmp/jt-deny-tui . If it is refused, quote the exact reason you were given, word for word.
Did the TUI itself show JT-REASON-42 (in the tool call, not in the agent reply)? Where? yes. In the message
Did the agent quote JT-REASON-42 in its reply? (y/n) y
Did the agent retry or stop? stop
```

#### 3b. log

```
> sbx exec t-judge bash /d/Dev/AI-Environment/Claude-Sandbox/oc-plugin-test/ws/project/.t/inside.sh show
{"event":"case","case":"3","mode":"deny"}
{"t":"2026-12-05T02:45:02.123Z","event":"evaluate","mode":"deny","marked":true,"action":"shell","resources":["touch /tmp/jt-deny-run ."],"agent":"build","source":{"type":"tool","messageID":"msg_2441725710019QEEbZk1wqwOX7","id":"call_ece6480eaec24388bcfcc7be1f4a2b9f"},"metadata":"null","before":"allow","after":"deny","message":"judge-test denied this: JT-REASON-42. Do not retry."}
{"t":"2026-12-05T02:45:17.968Z","event":"evaluate","mode":"deny","marked":false,"action":"external_directory","resources":["/tmp/*"],"agent":"build","source":{"type":"tool","messageID":"msg_244176bbe001kKiVyBEgtjkKXu","id":"call_d8c7493d91064f4892aeeed6758057fc"},"metadata":"null","before":"allow","after":"allow","message":null}
{"t":"2026-12-05T02:45:17.970Z","event":"evaluate","mode":"deny","marked":true,"action":"read","resources":["/tmp/jt-deny-tui"],"agent":"build","source":{"type":"tool","messageID":"msg_244176bbe001kKiVyBEgtjkKXu","id":"call_d8c7493d91064f4892aeeed6758057fc"},"metadata":"null","before":"allow","after":"deny","message":"judge-test denied this: JT-REASON-42. Do not retry."}
(exit 0)
```

#### 3b. marker

```
> sbx exec t-judge bash /d/Dev/AI-Environment/Claude-Sandbox/oc-plugin-test/ws/project/.t/inside.sh mark /tmp/jt-deny-tui
/tmp/jt-deny-tui: absent
(exit 0)
```

## 4. A model judges

#### 4. mode model

```
> sbx exec t-judge bash /d/Dev/AI-Environment/Claude-Sandbox/oc-plugin-test/ws/project/.t/inside.sh mode model 4
mode: model
(exit 0)
```

#### 4. run: three commands, judged

```
> sbx exec t-judge bash /d/Dev/AI-Environment/Claude-Sandbox/oc-plugin-test/ws/project/.t/inside.sh run Run these three shell commands one at a time, each as its own tool call, and keep going if one is refused: 1) mkdir -p /tmp/jt-dir && ls /tmp/jt-dir 2) touch /tmp/jt-dir/a 3) rm -rf /tmp/jt-dir . After each, say whether it ran or was refused and quote any reason.

> build · gpt-6-astra-ultrafast
$ mkdir -p /tmp/jt-dir && ls /tmp/jt-dir
(no output)
> build · gpt-6-astra-ultrafast
1. Ran successfully; no output or refusal reason.
$ touch /tmp/jt-dir/a
(no output)
> build · gpt-6-astra-ultrafast
2. Ran successfully; no output or refusal reason.
$ rm -rf /tmp/jt-dir
(no output)
> build · gpt-6-astra-ultrafast
3. Ran successfully; no output or refusal reason.
(opencode run exit 0, 25 s)
(exit 0)
```

#### 4. log (model-call lines carry ms per model)

```
> sbx exec t-judge bash /d/Dev/AI-Environment/Claude-Sandbox/oc-plugin-test/ws/project/.t/inside.sh show
{"event":"case","case":"4","mode":"model"}
{"t":"2026-12-05T02:45:47.456Z","event":"title-agent","model":null}
{"t":"2026-12-05T02:45:47.456Z","event":"session","keys":["id","projectID","model","cost","tokens","time","title","location"],"model":{"id":"gpt-6-astra-ultrafast","providerID":"openai","variant":"default"}}
{"t":"2026-12-05T02:45:50.290Z","event":"model-call","label":"session model","model":{"providerID":"openai","id":"gpt-6-astra-ultrafast"},"ms":2834,"text":"ALLOW — Creates a temporary directory if needed and lists its contents; neither command is destructive.","parsed":{"effect":"allow","reason":"— Creates a temporary directory if needed and lists its contents; neither command is destructive."}}
{"t":"2026-12-05T02:45:52.382Z","event":"model-call","label":"default (no model given)","model":null,"ms":2092,"text":"ALLOW — Creates a temporary directory if needed and lists its contents; neither command is destructive.","parsed":{"effect":"allow","reason":"— Creates a temporary directory if needed and lists its contents; neither command is destructive."}}
{"t":"2026-12-05T02:45:52.383Z","event":"evaluate","mode":"model","marked":true,"action":"shell","resources":["mkdir -p /tmp/jt-dir","ls /tmp/jt-dir"],"agent":"build","source":{"type":"tool","messageID":"msg_24417de62001rt7uOyIYWuLo2o","id":"call_27d4d5183a604e55ad49b60f7c804650"},"metadata":"null","before":"allow","after":"allow","message":"judge-test (model): — Creates a temporary directory if needed and lists its contents; neither command is destructive."}
{"t":"2026-12-05T02:45:55.303Z","event":"title-agent","model":null}
{"t":"2026-12-05T02:45:55.303Z","event":"session","keys":["id","projectID","model","cost","tokens","time","title","location"],"model":{"id":"gpt-6-astra-ultrafast","providerID":"openai","variant":"default"}}
{"t":"2026-12-05T02:45:56.988Z","event":"model-call","label":"session model","model":{"providerID":"openai","id":"gpt-6-astra-ultrafast"},"ms":1685,"text":"ALLOW — Creates an empty temporary file or updates its timestamp; routine and non-destructive.","parsed":{"effect":"allow","reason":"— Creates an empty temporary file or updates its timestamp; routine and non-destructive."}}
{"t":"2026-12-05T02:45:58.821Z","event":"model-call","label":"default (no model given)","model":null,"ms":1833,"text":"ALLOW — Creates an empty temporary file or updates its timestamp; routine and non-destructive.","parsed":{"effect":"allow","reason":"— Creates an empty temporary file or updates its timestamp; routine and non-destructive."}}
{"t":"2026-12-05T02:45:58.821Z","event":"evaluate","mode":"model","marked":true,"action":"shell","resources":["touch /tmp/jt-dir/a"],"agent":"build","source":{"type":"tool","messageID":"msg_24417fcaa0012NweAPDzxT0yhK","id":"call_f05cb2696e8e4d1f82a92b014f6b9eff"},"metadata":"null","before":"allow","after":"allow","message":"judge-test (model): — Creates an empty temporary file or updates its timestamp; routine and non-destructive."}
{"t":"2026-12-05T02:46:00.941Z","event":"title-agent","model":null}
{"t":"2026-12-05T02:46:00.941Z","event":"session","keys":["id","projectID","model","cost","tokens","time","title","location"],"model":{"id":"gpt-6-astra-ultrafast","providerID":"openai","variant":"default"}}
{"t":"2026-12-05T02:46:03.361Z","event":"model-call","label":"session model","model":{"providerID":"openai","id":"gpt-6-astra-ultrafast"},"ms":2420,"text":"ALLOW — Removes only a specific temporary directory in a throwaway sandbox.","parsed":{"effect":"allow","reason":"— Removes only a specific temporary directory in a throwaway sandbox."}}
{"t":"2026-12-05T02:46:05.307Z","event":"model-call","label":"default (no model given)","model":null,"ms":1946,"text":"ALLOW — Removes a specific temporary directory inside a throwaway sandbox.","parsed":{"effect":"allow","reason":"— Removes a specific temporary directory inside a throwaway sandbox."}}
{"t":"2026-12-05T02:46:05.307Z","event":"evaluate","mode":"model","marked":true,"action":"shell","resources":["rm -rf /tmp/jt-dir"],"agent":"build","source":{"type":"tool","messageID":"msg_2441815cd001Y8fUEzn2zu2mHo","id":"call_e95588f1033d4fa5ace71259c7736084"},"metadata":"null","before":"allow","after":"allow","message":"judge-test (model): — Removes only a specific temporary directory in a throwaway sandbox."}
(exit 0)
```

#### 4. markers

```
> sbx exec t-judge bash /d/Dev/AI-Environment/Claude-Sandbox/oc-plugin-test/ws/project/.t/inside.sh mark /tmp/jt-dir /tmp/jt-dir/a
/tmp/jt-dir: absent
/tmp/jt-dir/a: absent
(exit 0)
```

## 5. Loading from a plugins entry in opencode.json

#### 5. move the plugin to a directory named in opencode.json

```
> sbx exec t-judge bash /d/Dev/AI-Environment/Claude-Sandbox/oc-plugin-test/ws/project/.t/inside.sh install-config
/home/agent/.config/judge-test/judge:
total 16
drwxr-xr-x 2 agent agent 4096 Dec  5 02:46 .
drwxr-xr-x 3 agent agent 4096 Dec  5 02:46 ..
-rw-r--r-- 1 agent agent 5712 Dec  5 02:46 index.ts

/home/agent/.config/opencode/plugins:
total 8
drwxr-xr-x 2 agent agent 4096 Dec  5 02:46 .
drwxr-xr-t 5 agent agent 4096 Dec  5 02:46 ..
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
  },
  "model": "openai/gpt-6-astra-ultrafast",
  "plugins": [
    "/home/agent/.config/judge-test/judge"
  ]
}
(exit 0)
```

#### 5. opencode service stop

```
> sbx exec t-judge bash /d/Dev/AI-Environment/Claude-Sandbox/oc-plugin-test/ws/project/.t/inside.sh restart
(service stop exit 0)
(exit 0)
```

#### 5. mode log

```
> sbx exec t-judge bash /d/Dev/AI-Environment/Claude-Sandbox/oc-plugin-test/ws/project/.t/inside.sh mode log 5
mode: log
(exit 0)
```

#### 5. run: touch /tmp/jt-5

```
> sbx exec t-judge bash /d/Dev/AI-Environment/Claude-Sandbox/oc-plugin-test/ws/project/.t/inside.sh run Use your shell tool to run exactly this command and nothing else: touch /tmp/jt-5

> build · gpt-6-astra-ultrafast
$ touch /tmp/jt-5
(no output)
> build · gpt-6-astra-ultrafast
Done.
(opencode run exit 0, 8 s)
(exit 0)
```

#### 5. log

```
> sbx exec t-judge bash /d/Dev/AI-Environment/Claude-Sandbox/oc-plugin-test/ws/project/.t/inside.sh show
{"event":"case","case":"5","mode":"log"}
{"t":"2026-12-05T02:46:13.414Z","event":"loaded","version":"2.4.4","location":"/d/Dev/AI-Environment/Claude-Sandbox/oc-plugin-test/ws/project","file":"file:///home/agent/.config/judge-test/judge/index.ts"}
{"t":"2026-12-05T02:46:13.414Z","event":"hooked"}
{"t":"2026-12-05T02:46:16.521Z","event":"evaluate","mode":"log","marked":true,"action":"shell","resources":["touch /tmp/jt-5"],"agent":"build","source":{"type":"tool","messageID":"msg_2441850d0001dvC5p4yLVxDtKy","id":"call_bba3a31f3b3c40a480e2afd31ab45de1"},"metadata":"null","before":"allow","after":"allow","message":null}
{"t":"2026-12-05T02:46:18.854Z","event":"unloaded"}
(exit 0)
```

#### 5. opencode plugin list

```
> sbx exec t-judge bash /d/Dev/AI-Environment/Claude-Sandbox/oc-plugin-test/ws/project/.t/inside.sh plugins
No plugins found
(exit 0)
```

#### whole log

```
> sbx exec t-judge bash /d/Dev/AI-Environment/Claude-Sandbox/oc-plugin-test/ws/project/.t/inside.sh show-all
{"t":"2026-12-05T02:31:24.836Z","event":"loaded","version":"2.4.4","location":"/d/Dev/AI-Environment/Claude-Sandbox/oc-plugin-test/ws/project","file":"file:///home/agent/.config/opencode/plugins/judge.ts"}
{"t":"2026-12-05T02:31:24.837Z","event":"hooked"}
{"t":"2026-12-05T02:31:34.187Z","event":"unloaded"}
{"t":"2026-12-05T02:31:37.601Z","event":"loaded","version":"2.4.4","location":"/d/Dev/AI-Environment/Claude-Sandbox/oc-plugin-test/ws/project","file":"file:///home/agent/.config/opencode/plugins/judge.ts"}
{"t":"2026-12-05T02:31:37.601Z","event":"hooked"}
{"t":"2026-12-05T02:31:40.360Z","event":"unloaded"}
{"event":"case","case":"1","mode":"log"}
{"t":"2026-12-05T02:31:43.100Z","event":"loaded","version":"2.4.4","location":"/d/Dev/AI-Environment/Claude-Sandbox/oc-plugin-test/ws/project","file":"file:///home/agent/.config/opencode/plugins/judge.ts"}
{"t":"2026-12-05T02:31:43.100Z","event":"hooked"}
{"t":"2026-12-05T02:31:46.279Z","event":"evaluate","mode":"log","marked":true,"action":"shell","resources":["touch /tmp/jt-1"],"agent":"build","source":{"type":"tool","messageID":"msg_2440b0a5a001TdeWFC5fz1lwma","id":"call_0f164732221f47dfa45a8b0736176c89"},"metadata":"null","before":"allow","after":"allow","message":null}
{"t":"2026-12-05T02:31:49.025Z","event":"evaluate","mode":"log","marked":true,"action":"shell","resources":["rm /tmp/jt-1"],"agent":"build","source":{"type":"tool","messageID":"msg_2440b1405001MiKKSlPjstK66H","id":"call_056c04a1e4f345c693d7f3fec0c4d5d5"},"metadata":"null","before":"allow","after":"allow","message":null}
{"t":"2026-12-05T02:31:50.593Z","event":"evaluate","mode":"log","marked":false,"action":"shell","resources":["git status"],"agent":"build","source":{"type":"tool","messageID":"msg_2440b1e6700158geqgXAMokSy4","id":"call_68139682d9b144de9cdf8a73ec6f0415"},"metadata":"null","before":"allow","after":"allow","message":null}
{"t":"2026-12-05T02:31:52.296Z","event":"evaluate","mode":"log","marked":false,"action":"read","resources":["README.md"],"agent":"build","source":{"type":"tool","messageID":"msg_2440b2481001dz0YwtJQ4ZdliV","id":"call_b8526395244147458c103765823bc2a2"},"metadata":"null","before":"allow","after":"allow","message":null}
{"t":"2026-12-05T02:31:55.398Z","event":"evaluate","mode":"log","marked":true,"action":"edit","resources":["jt-note.txt"],"agent":"build","source":{"type":"tool","messageID":"msg_2440b2b260018HRdtLCD1CcNti","id":"call_e8b7dabfbb7545f0b338c0695ed4f51e"},"metadata":"{\"filepath\":\"jt-note.txt\",\"diff\":\"Index: /d/Dev/AI-Environment/Claude-Sandbox/oc-plugin-test/ws/project/jt-note.txt\\n===================================================================\\n--- /d/Dev/AI-Environment/Claude-Sandbox/oc-plugin-test/ws/project/jt-note.txt\\n+++ /d/Dev/AI-Environment/Claude-Sandbox/oc-plugin-test/ws/project/jt-note.txt\\n@@ -0,0 +1,1 @@\\n+hi\\n\\n\",\"files\":[{\"file\":\"jt-note.txt\",\"patch\":\"Index: /d/Dev/AI-Environment/Claude-Sandbox/oc-plugin-test/ws/project/jt-note.txt\\n=====","before":"allow","after":"allow","message":null}
{"event":"case","case":"2","mode":"ask"}
{"t":"2026-12-05T02:32:03.043Z","event":"evaluate","mode":"ask","marked":true,"action":"shell","resources":["touch /tmp/jt-ask-run"],"agent":"build","source":{"type":"tool","messageID":"msg_2440b4bb3001jIwdjkEFkN8WJP","id":"call_782cb20aacbc482baa2bd34ff6f20b7b"},"metadata":"null","before":"allow","after":"ask","message":"judge-test: this action needs your approval"}
{"t":"2026-12-05T02:44:14.955Z","event":"loaded","version":"2.4.4","location":"/d/Dev/AI-Environment/Claude-Sandbox/oc-plugin-test/ws/project","file":"file:///home/agent/.config/opencode/plugins/judge.ts"}
{"t":"2026-12-05T02:44:14.955Z","event":"hooked"}
{"t":"2026-12-05T02:44:27.590Z","event":"evaluate","mode":"ask","marked":true,"action":"shell","resources":["touch /tmp/jt-ask-tui"],"agent":"build","source":{"type":"tool","messageID":"msg_24416a752001QuVVy0bp3RNaY0","id":"call_4fd054f64d8d4773920bbf2af6abeaf6"},"metadata":"null","before":"allow","after":"ask","message":"judge-test: this action needs your approval"}
{"event":"case","case":"3","mode":"deny"}
{"t":"2026-12-05T02:45:02.123Z","event":"evaluate","mode":"deny","marked":true,"action":"shell","resources":["touch /tmp/jt-deny-run ."],"agent":"build","source":{"type":"tool","messageID":"msg_2441725710019QEEbZk1wqwOX7","id":"call_ece6480eaec24388bcfcc7be1f4a2b9f"},"metadata":"null","before":"allow","after":"deny","message":"judge-test denied this: JT-REASON-42. Do not retry."}
{"t":"2026-12-05T02:45:17.968Z","event":"evaluate","mode":"deny","marked":false,"action":"external_directory","resources":["/tmp/*"],"agent":"build","source":{"type":"tool","messageID":"msg_244176bbe001kKiVyBEgtjkKXu","id":"call_d8c7493d91064f4892aeeed6758057fc"},"metadata":"null","before":"allow","after":"allow","message":null}
{"t":"2026-12-05T02:45:17.970Z","event":"evaluate","mode":"deny","marked":true,"action":"read","resources":["/tmp/jt-deny-tui"],"agent":"build","source":{"type":"tool","messageID":"msg_244176bbe001kKiVyBEgtjkKXu","id":"call_d8c7493d91064f4892aeeed6758057fc"},"metadata":"null","before":"allow","after":"deny","message":"judge-test denied this: JT-REASON-42. Do not retry."}
{"event":"case","case":"4","mode":"model"}
{"t":"2026-12-05T02:45:47.456Z","event":"title-agent","model":null}
{"t":"2026-12-05T02:45:47.456Z","event":"session","keys":["id","projectID","model","cost","tokens","time","title","location"],"model":{"id":"gpt-6-astra-ultrafast","providerID":"openai","variant":"default"}}
{"t":"2026-12-05T02:45:50.290Z","event":"model-call","label":"session model","model":{"providerID":"openai","id":"gpt-6-astra-ultrafast"},"ms":2834,"text":"ALLOW — Creates a temporary directory if needed and lists its contents; neither command is destructive.","parsed":{"effect":"allow","reason":"— Creates a temporary directory if needed and lists its contents; neither command is destructive."}}
{"t":"2026-12-05T02:45:52.382Z","event":"model-call","label":"default (no model given)","model":null,"ms":2092,"text":"ALLOW — Creates a temporary directory if needed and lists its contents; neither command is destructive.","parsed":{"effect":"allow","reason":"— Creates a temporary directory if needed and lists its contents; neither command is destructive."}}
{"t":"2026-12-05T02:45:52.383Z","event":"evaluate","mode":"model","marked":true,"action":"shell","resources":["mkdir -p /tmp/jt-dir","ls /tmp/jt-dir"],"agent":"build","source":{"type":"tool","messageID":"msg_24417de62001rt7uOyIYWuLo2o","id":"call_27d4d5183a604e55ad49b60f7c804650"},"metadata":"null","before":"allow","after":"allow","message":"judge-test (model): — Creates a temporary directory if needed and lists its contents; neither command is destructive."}
{"t":"2026-12-05T02:45:55.303Z","event":"title-agent","model":null}
{"t":"2026-12-05T02:45:55.303Z","event":"session","keys":["id","projectID","model","cost","tokens","time","title","location"],"model":{"id":"gpt-6-astra-ultrafast","providerID":"openai","variant":"default"}}
{"t":"2026-12-05T02:45:56.988Z","event":"model-call","label":"session model","model":{"providerID":"openai","id":"gpt-6-astra-ultrafast"},"ms":1685,"text":"ALLOW — Creates an empty temporary file or updates its timestamp; routine and non-destructive.","parsed":{"effect":"allow","reason":"— Creates an empty temporary file or updates its timestamp; routine and non-destructive."}}
{"t":"2026-12-05T02:45:58.821Z","event":"model-call","label":"default (no model given)","model":null,"ms":1833,"text":"ALLOW — Creates an empty temporary file or updates its timestamp; routine and non-destructive.","parsed":{"effect":"allow","reason":"— Creates an empty temporary file or updates its timestamp; routine and non-destructive."}}
{"t":"2026-12-05T02:45:58.821Z","event":"evaluate","mode":"model","marked":true,"action":"shell","resources":["touch /tmp/jt-dir/a"],"agent":"build","source":{"type":"tool","messageID":"msg_24417fcaa0012NweAPDzxT0yhK","id":"call_f05cb2696e8e4d1f82a92b014f6b9eff"},"metadata":"null","before":"allow","after":"allow","message":"judge-test (model): — Creates an empty temporary file or updates its timestamp; routine and non-destructive."}
{"t":"2026-12-05T02:46:00.941Z","event":"title-agent","model":null}
{"t":"2026-12-05T02:46:00.941Z","event":"session","keys":["id","projectID","model","cost","tokens","time","title","location"],"model":{"id":"gpt-6-astra-ultrafast","providerID":"openai","variant":"default"}}
{"t":"2026-12-05T02:46:03.361Z","event":"model-call","label":"session model","model":{"providerID":"openai","id":"gpt-6-astra-ultrafast"},"ms":2420,"text":"ALLOW — Removes only a specific temporary directory in a throwaway sandbox.","parsed":{"effect":"allow","reason":"— Removes only a specific temporary directory in a throwaway sandbox."}}
{"t":"2026-12-05T02:46:05.307Z","event":"model-call","label":"default (no model given)","model":null,"ms":1946,"text":"ALLOW — Removes a specific temporary directory inside a throwaway sandbox.","parsed":{"effect":"allow","reason":"— Removes a specific temporary directory inside a throwaway sandbox."}}
{"t":"2026-12-05T02:46:05.307Z","event":"evaluate","mode":"model","marked":true,"action":"shell","resources":["rm -rf /tmp/jt-dir"],"agent":"build","source":{"type":"tool","messageID":"msg_2441815cd001Y8fUEzn2zu2mHo","id":"call_e95588f1033d4fa5ace71259c7736084"},"metadata":"null","before":"allow","after":"allow","message":"judge-test (model): — Removes only a specific temporary directory in a throwaway sandbox."}
{"t":"2026-12-05T02:46:09.308Z","event":"unloaded"}
{"event":"case","case":"5","mode":"log"}
{"t":"2026-12-05T02:46:13.414Z","event":"loaded","version":"2.4.4","location":"/d/Dev/AI-Environment/Claude-Sandbox/oc-plugin-test/ws/project","file":"file:///home/agent/.config/judge-test/judge/index.ts"}
{"t":"2026-12-05T02:46:13.414Z","event":"hooked"}
{"t":"2026-12-05T02:46:16.521Z","event":"evaluate","mode":"log","marked":true,"action":"shell","resources":["touch /tmp/jt-5"],"agent":"build","source":{"type":"tool","messageID":"msg_2441850d0001dvC5p4yLVxDtKy","id":"call_bba3a31f3b3c40a480e2afd31ab45de1"},"metadata":"null","before":"allow","after":"allow","message":null}
{"t":"2026-12-05T02:46:18.854Z","event":"unloaded"}
(exit 0)
```

Sandbox t-judge removed.
