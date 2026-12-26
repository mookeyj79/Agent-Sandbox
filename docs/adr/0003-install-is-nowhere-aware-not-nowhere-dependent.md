# The install knows about Nowhere; Nowhere doesn't know about Agent-Sandbox

On a machine set up with [Nowhere](https://github.com/mookeyj79/Nowhere), `install.sh` / `install.ps1` load the wrapper from Nowhere's local override (`~/.config/nowhere/local.zsh` or `local.ps1`), not from `~/.zshrc` or `$PROFILE`. Nowhere's bootstrap rewrites those two files as its stub, so a line appended there is lost on the next bootstrap, while the local override is never overwritten. The install also adds a `goto as` bookmark there. Nowhere is optional: without it, the install writes to the shell's own profile, and it never installs or bootstraps Nowhere. Nothing in Nowhere names Agent-Sandbox.

Nowhere counts as present when its local override exists: its bootstrap creates that file, so a clone that was never bootstrapped doesn't count. The install doesn't look for the clone or read Nowhere's variables. It once did, and missed Nowhere after the clone moved from `~/Nowhere` to `~/.nowhere`. Every file the install doesn't own gets one block between `# >>> agent-sandbox >>>` and `# <<< agent-sandbox <<<`, appended at the end and replaced on a re-run. The bookmark adds to `NowhereGotoBookmarks` rather than resetting it.

The install also puts an update module in `~/.config/nowhere/update.d/`, Nowhere's folder for tools it doesn't know, so `update-system` updates the clone at once instead of at the first launch of the day. The module only calls the wrapper's own self-update, so both follow the same rules. A clone on another branch, or with `AGENT_SANDBOX_NO_UPDATE=1`, counts as already the latest. One that is behind but has local changes counts as failed, the only answer that shows why. The install writes the module, not a launch, so once you delete it, it stays away until you run the install again.

## Considered Options

- **A dev-layer conf.d file in Nowhere that loads the wrapper when it finds a clone.** Works with no install step, but makes Nowhere depend on Agent-Sandbox's layout, and it would load only on a DevBox.
- **sbx and gh in Nowhere's `shared/tools.json`.** Would let Nowhere's `update` keep them current, but the install would still need its own route for machines without Nowhere, so there would be two install paths for the same tools. Still possible later, on Nowhere's side.
