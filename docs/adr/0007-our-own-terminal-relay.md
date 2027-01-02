# Agents run behind our own terminal relay

An agent reads ctrl-z itself and waits for a shell to continue it. In a sandbox there is no shell above it, so the session hung (#183). `launch.sh` now starts every agent through `sandbox/terminal-relay.py`, which gives the agent a terminal of its own, drops ctrl-z, and passes everything else through unchanged. The same relay is where an agent can later be detached from and attached to, for `fg` (#184).

## Considered Options

- **Turn ctrl-z off in each agent.** OpenCode can. Claude Code has no setting for it, and binding the key to something else still suspended (2.1.358).
- **tmux.** In the image already, and catches ctrl-z in every form. But it draws on the alternate screen, so the terminal's own scrollback is lost, and shift+enter, notifications and clipboard each need settings to get through it.
- **dtach.** Passes everything through, so scrollback stays. But it matches only the single byte `0x1a`. Terminals with the kitty keyboard protocol or modifyOtherKeys send ctrl-z as an escape sequence, which went through to the agent.

## Consequences

The relay sits in the path of every key and every byte of output, so a fault in it affects all agents. It changes nothing but ctrl-z, runs only when there is a terminal, and starts the agent directly when it can't set one up.
