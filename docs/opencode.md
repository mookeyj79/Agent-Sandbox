# OpenCode in the sandbox

How OpenCode's approval mode, models and Claude subscription work. The settings are listed in the [README](../README.md#-settings).

## Approval mode

In `auto` mode, the default, a model judges each action OpenCode takes before it runs: routine work (building, testing, editing project files, commits) runs, risky actions (`git push`, discarding work, changes outside the project) ask you first, and plainly destructive ones (deleting the project or a repo, force-pushing to `main`, sending secrets) are refused with a reason OpenCode sees. If the judge fails, times out or gives no clear answer, OpenCode asks you. Reading and searching files aren't judged.

```powershell
$env:AGENT_SANDBOX_OPENCODE_PERMISSION_MODE = 'auto'   # auto | allow   (bash: export AGENT_SANDBOX_OPENCODE_PERMISSION_MODE=auto)
```

- **The judge** is your `small_model` from OpenCode's config if you set one, else the session's model. Each judged action adds a model call, about 2 seconds with a fast model, and uses your plan or API credit.
- **Asking:** the TUI shows the judge's reason in its approval prompt. `opencode run` has no one to ask, so it refuses the action and the agent carries on without it.
- **Your own rules win:** a `deny` in your OpenCode `permission` config stays final.
- **`allow`** (or `unset`) turns the judge off and keeps the sbx kit's setting, which allows every action. The `rm -r` guard still runs either way.

The judge lives in `sandbox/approval-judge.ts`, which setup copies to `~/.config/opencode/plugins/`.

## Model and providers

The sbx kit makes every OpenCode provider look signed in, but only a provider with a key stored on the host works; the rest fail with `invalid x-api-key` or the like. So each OpenCode sandbox reads your sbx secrets (`sbx secret ls`) and turns off Anthropic, Google, Groq, OpenRouter, xAI and OpenAI unless one of these gives them a key:

- a secret for it, global or for that sandbox (`sbx secret set <provider>`); an `anthropic` secret counts only as an API key, since sbx's Claude sign-in (`(oauth configured)`) works only in a `claude` sandbox;
- a sign-in OpenCode keeps itself (`opencode auth list` says `stored`);
- your project's own `opencode.json`, which configures that provider or picks one of its models.

Free `opencode/*` models, [Ollama](ollama.md) and `claude-agent` are never turned off.

The default model is `AGENT_SANDBOX_OPENCODE_MODEL` if you set it (`unset` keeps OpenCode's own choice), else the one your project's `opencode.json` picks. Otherwise each sandbox picks one that works: `claude-agent/sonnet` when the [Claude subscription](#claude-subscription) is on and logged in, else an OpenAI model when `openai` has a secret, else a free `opencode/*` model. Switch models with `/models` in OpenCode; `opencode` itself has no `-m` (only `opencode run` does). A model you pick isn't carried to the next sandbox: set `AGENT_SANDBOX_OPENCODE_MODEL` to keep one.

```powershell
$env:AGENT_SANDBOX_OPENCODE_MODEL = 'openai/gpt-5.6-luna'   # bash: export AGENT_SANDBOX_OPENCODE_MODEL=openai/gpt-5.6-luna
```

## Skills

Type `@` and a skill's name in the chat, such as `@land`, to load it. OpenCode doesn't list skills under `/`; `Ctrl-P` lists them too.

## Claude subscription

OpenCode can run on your Claude subscription instead of an API key, through its `claude-agent` models. The install turns this on when you answer yes; to turn it on by hand, set this in your profile, above the line that loads `agent-sandbox`, and open a new terminal:

```powershell
$env:AGENT_SANDBOX_OPENCODE_CLAUDE_SUBSCRIPTION = '1'    # bash: export AGENT_SANDBOX_OPENCODE_CLAUDE_SUBSCRIPTION=1
```

Each OpenCode sandbox then gets Claude Code (installed once, about a minute, then reused), connects `claude-agent`, and, once Claude is logged in, makes `claude-agent/sonnet` the default model. A project's own `opencode.json` or `AGENT_SANDBOX_OPENCODE_MODEL` still picks the model. Claude Code updates itself in the sandbox, and the updated version is kept for the next one. The Claude Code that OpenCode runs never sees the sandbox's Anthropic API key, so a turn uses the subscription or fails; it's never billed to the key.

To log in, the first time:

1. Run `opencode` in a project and leave it open.
2. In a new terminal, run `opencode-claude-login` and finish in your browser.
3. Exit OpenCode normally when you're done, which saves the login.

`opencode-claude-login` is there only while the setting is on. It logs in to the OpenCode sandbox that's running. With several, it takes the one for the folder you're in, or lists them so you can name one: `opencode-claude-login <sandbox>`. Without the command, run the `sbx exec` line that OpenCode's start prints.

The login is saved on your machine (beside the history store, in `agent-sandbox/claude-subscription`, under `%LOCALAPPDATA%` or `~/.local/share`), and later OpenCode sandboxes reuse it. Your host's own Claude login is never copied into a sandbox.

**Known limit:** two OpenCode sandboxes open at once start from the same saved login, and when one refreshes it the other can be logged out. The next start then asks you to log in again.
