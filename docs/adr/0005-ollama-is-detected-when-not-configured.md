# Ollama is detected when not configured

Issue #90 made `AGENT_SANDBOX_OLLAMA` opt-in: unset meant off. People who run Ollama on their own machine still had to find the setting before OpenCode, Codex, Copilot or Docker Agent offered its models. Now, when the variable isn't defined, prepare looks for a server at Ollama's default address on the user's machine (`localhost:11434`, reached as `host.docker.internal:11434`). If one answers with models, the agent gets the same provider a named server would give it. `AGENT_SANDBOX_OLLAMA=unset` (or empty) turns Ollama off, and a `host:port` names a server, as before.

Detection is meant to be invisible when there's nothing to find, since most machines have no Ollama:

- A detected server is probed with a 2 s timeout, not the 10 s a named server gets. An old proxy deny rule on `host.docker.internal` makes the connection hang instead of failing, and every start would pay for it.
- When detection finds nothing (no answer, an error status, or a server with no models), it says nothing. When it finds a server, one info line names it, gives its model count and says how to turn it off. A server the user named still warns when it doesn't answer or has no models.
- The small-context warning stays for a detected server too. At Ollama's default 4096 tokens, OpenCode fails on its first compaction, so the warning points at a real failure, not noise.
- Only the default address on the user's own machine is tried. No other ports and no LAN: the recommended network policy blocks private ranges, and #90 chose host port forwards for a server elsewhere.
- The default model and sign-in still never change. Detection only adds a provider.

## Considered Options

- **Keep it opt-in (#90).** Quiet and predictable, but the feature went unused unless the README was read. A probe of the host costs under 0.1 s when nothing listens there, because the sbx proxy answers HTTP 502 itself.
- **Detect only for OpenCode.** The request that prompted this named OpenCode, but the probe and the setting are shared by all four agents, and one setting meaning different things per agent would be surprising.
- **Ask at install.** The install doesn't otherwise ask about the user's model servers, and a server started after install would still be missed.
