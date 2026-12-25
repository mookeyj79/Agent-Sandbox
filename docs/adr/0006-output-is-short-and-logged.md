# Output is short, and the rest goes to a log

A launch printed up to a dozen lines just before the agent took over the screen, and the install let apt and winget print everything. Now a launch prints that it starts and that it saves the history, and in between only what is slow or wrong. The install prints one line for each thing it does. What the commands behind them print goes to `launch.log` and `install.log`.

| Marker | Color | Meaning |
| --- | --- | --- |
| `[*]` | Green | Progress and results |
| `[!]` | Yellow | Worth knowing; the run goes on |
| `[X]` | Red | Something failed |
| `[?]` | Magenta | Waiting for you |
| `[D]` | Cyan | Detail: in the log, on screen only in debug |

- **Only the marker is colored,** in one of the terminal's own sixteen colors, so a color scheme applies. With `NO_COLOR`, or when the output isn't a terminal, the marker stays and the color goes.
- **The commit moved to the log.** Messages used to start with `agent-sandbox (<commit>):`, so a pasted one showed a stale checkout. Each launch's header in `launch.log` has it instead, and a failure prints the log's path.
- **An install ends with `[*] Log: <path>`,** whether it worked or not, since something can be wrong without a step failing. A launch doesn't: the agent takes over the screen.
- **Debug is a variable, not a flag, for a launch:** every argument after the agent's id is the agent's, and `claude --debug` is Claude's own. The installs have `--debug` and `-Debug`.
- **`sandbox/setup.sh` writes plain markers to stderr, and the wrapper relays them.** Only the wrapper knows whether there is a terminal and where the log is. Its stdout stays for the requests the wrapper reads.
- **Logs live outside the clone,** so they never stop a self-update. At 5 MB a log becomes `.1`, and five are kept.
- **Windows in parallel share `launch.log`.** Their lines can mix; a log per launch would leave hundreds of files.
