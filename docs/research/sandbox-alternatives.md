# Sandboxes that survive heavy load: hardening sbx, and the alternatives

Research notes, 2026-12-21, against sbx 0.57.0 (the latest release) and the 2026-12-21 nightly. This builds on
[`sbx-vm-resilience.md`](sbx-vm-resilience.md), which covers sbx's resource defaults, the four ways a VM dies, the
host logs to read and the first ranked mitigations. Nothing from that note is repeated here. Part A only adds to it.

Sources are official docs, source repos, release notes and issue trackers. **Unconfirmed** marks a claim with no
primary source. **Observed** means measured inside this sandbox (sbx guest `7.0.14-sailor.15`, 8 vCPUs, 7.5 GiB, no
swap) on 2026-12-21. Issue and PR numbers without a repo name are this repo's (`mookeyj79/Agent-Sandbox`).

## Summary

- **The host OOM killer taking out `docker-docklet` is now a documented failure on Ubuntu.** In
  [docker/sbx-releases#1011](https://github.com/docker/sbx-releases/issues/1011), Ubuntu 24.04 "kill[ed] docker
  docklet because of OOM" during a large download. The daemon saw it but told the client nothing. No sbx release up to
  0.57.0 mentions OOM, swap or a local pause or resume
  ([release notes](https://docs.docker.com/sandboxes-cli/release-notes/)).
- **sbx can't suspend a VM instead of losing it.** Local sandboxes have no pause, save or memory snapshot. Templates
  capture the filesystem only, and only of a stopped sandbox. The Linux kernel never pauses a process in place of an
  OOM kill. What you can do is **contain and slow down** the VMs: run `sandboxd` in a systemd unit with `MemoryHigh=`
  and `CPUWeight=`, back it with real host swap, and steer earlyoom or systemd-oomd away from the VMs. Under pressure
  the VMs then get slower, not killed. Section A.2 has the recipe. Parts of it are unconfirmed and need a test on the
  host.
- **Smaller VMs: yes, but only when the sandbox is created.** Use `--cpus` and `--memory` at `sbx create`. Changing
  them later is still an open request ([#996](https://github.com/docker/sbx-releases/issues/996), no reply from
  Docker). The wrappers would need a setting for this. Inside the guest, root can put a test run in a cgroup with
  `memory.max` and `cpu.max` (**Observed**). A runaway `pytest -n` then dies on its own and leaves the agent running.
- **Alternatives.** No other option matches what sbx gives on all three desktop OSes: a VM per sandbox, its own
  Docker, a domain allowlist with an approval prompt, and API keys injected by a proxy so they never enter the
  sandbox. Each alternative drops at least one of these. On a **Linux server** the trade-off changes. **Incus**
  (VMs and system containers) is mature and Apache-2.0, packaged in Debian 13 and Ubuntu 24.04, and has a REST API.
  It has per-instance limits, pause, and stateful stop and snapshots. It has no domain-level egress policy and no
  credential injection, so you'd build both.
- **Recommendation: hybrid.** Keep sbx on the desktops, with the hardening in Part A. Prove **Incus VMs** as the
  sandbox engine for TaskMaster's Linux server with the heavy-load test in section 7, before TaskMaster commits to
  sbx there. Keep `sandbox/setup.sh` engine-neutral so the Agent Environment runs on either.

## 1. What the current setup depends on

| # | Requirement | Where it comes from |
|---|---|---|
| R1 | Hosts: Windows 11 (PowerShell 5.1/7), Linux (Ubuntu 24.04+, Debian 13+, Mint 22+), macOS. Bash and PowerShell wrappers that behave the same | [README](../../README.md) Install; [ADR 0001](../adr/0001-two-wrappers-not-one-launcher.md) |
| R2 | A fresh, throwaway sandbox per launch, several at once (same or different agent, same or different folder), deleted on exit; leftovers swept | README "What you get"; GLOSSARY *Close*, *Sweep*, *Leftover sandbox* |
| R3 | The project folder mounted read-write **at the same path**; read-only mounts of the history store and the host's `~/.claude/projects` | README "Earlier sessions"; `docs/sbx-cli.md` "`sbx create`" |
| R4 | Copy files in and out (`sbx cp`) and run commands (`sbx exec`, with and without a TTY) in a named sandbox, plus a stop/remove lifecycle | ADR 0002, ADR 0004; `docs/sbx-cli.md` "Not captured yet" |
| R5 | Docker available inside the sandbox (sbx gives each one its own daemon) | [sbx architecture](https://docs.docker.com/sandboxes/architecture/): "Each sandbox maintains its own Docker daemon state, image cache, and package installations" |
| R6 | Network egress policy: domain allow/deny rules, deny rules beating a wildcard allow, CIDR denies for the LAN and metadata, and a **pending-approval flow** (`sbx policy approval`, `--allow-all-network`) | [NETWORK-POLICY.md](../../NETWORK-POLICY.md); `docs/sbx-cli.md` "`sbx policy approval`" |
| R7 | Secrets kept outside the sandbox: `GH_TOKEN` and provider keys injected by sbx's proxy (`sbx secret set ... --command 'gh auth token'`), sign-ins stored once and reused by later sandboxes | README "Signing in"; NETWORK-POLICY "Real credentials inside the container: None, the proxy injects them" |
| R8 | Reach a host service on the host's `localhost` (Ollama on 11434) as `host.docker.internal`, with no LAN exposure | [ADR 0005](../adr/0005-ollama-is-detected-when-not-configured.md); NETWORK-POLICY "How a sandbox reaches your machine" |
| R9 | Real isolation from the host, because agents run with prompts skipped or in auto mode (Codex, Copilot, Cursor, Devin, Droid and Kiro run with `--yolo`-style flags) | README Agents table; [Claude Code](https://code.claude.com/docs/en/sandbox-environments.md): "Always run `--dangerously-skip-permissions` sessions inside a container, a VM, or the sandbox runtime" |
| R10 | Per-agent templates that skip the ~90 s tool install, rebuilt when the kit or tooling changes | GLOSSARY *Template*; [#117](https://github.com/mookeyj79/Agent-Sandbox/issues/117) |
| R11 | sbx's agent kits: nine agents preinstalled, each with its sign-in wiring through the proxy | README Agents; `docs/sbx-cli.md` "The basic agents' kits" |
| R12 | Clipboard copy-out and image paste-in, Claude `/remote-control` | README Install; PR #147, PR #151 |
| R13 | **Heavy parallel work without dying**: 8+ cores busy for an hour, many subagents, `pytest -n 8`, a 40-task run, beside a local Ollama | The crashes in [`sbx-vm-resilience.md`](sbx-vm-resilience.md) |
| R14 | TaskMaster: drive sandboxes from a long-running Node service on a headless Linux server (Debian 13 VM on Proxmox, 128 GB RAM, GTX 1660 Super). Sessions detach and reattach. Runs are unattended. Ollama runs as a sibling GPU container | [TaskMaster spec draft](https://github.com/mookeyj79/TaskMaster/blob/main/docs/inputs/TaskMaster%20Spec.md); [TaskMaster#2](https://github.com/mookeyj79/TaskMaster/issues/2), [#7](https://github.com/mookeyj79/TaskMaster/issues/7), [#8](https://github.com/mookeyj79/TaskMaster/issues/8), [#9](https://github.com/mookeyj79/TaskMaster/issues/9) |

R9 is the one that rules most things out. Agents run without prompts and the project folder is mounted read-write, so
the boundary has to stop an agent that is actively hostile, for example one hijacked by a prompt injection, not just
one that makes mistakes.

## 2. The pain list: sbx-specific work this repo has absorbed

What this repo has had to work around, detect or document because of how sbx behaves.

| Area | What happened | Ref |
|---|---|---|
| Hidden prompts hang launches | `sbx skills add` asked a question the hidden output didn't show, so the launch waited forever. Fixed with an empty stdin and a 2-minute limit | PR #8 |
| | `sbx create` asked whether to create a missing mount folder, again invisibly. The wrappers now create the folder first and pass `--no-input` | PR #49 |
| Version churn | Read-only `PATH:TARGET:ro` mounts need sbx 0.51.0+, so the wrappers retry without mounts | PR #4 |
| | CIDR denies were bypassed by allowed hostnames before 0.49.1, so NETWORK-POLICY requires 0.49.1+ | NETWORK-POLICY §1 |
| | 0.55 stopped reading 11 `DOCKER_SANDBOXES_*` variables, and `sbx rm` started refusing running sandboxes | [release notes 0.55](https://docs.docker.com/sandboxes-cli/release-notes/) |
| | 0.57 widened the mount-overlap refusal to parent folders of the credentials bindings directory | [release notes 0.57](https://docs.docker.com/sandboxes-cli/release-notes/) |
| | The CLI is the only local API. Its flags and JSON have changed between releases, so TaskMaster planned a version-pinned adapter. A local socket API exists only as an early-access request | [TaskMaster#2](https://github.com/mookeyj79/TaskMaster/issues/2); [sbx-releases#884](https://github.com/docker/sbx-releases/issues/884) |
| Workspace rules | sbx refuses a workspace that overlaps its own state (the home folder on Windows). The wrappers detect the message and stop | [#64](https://github.com/mookeyj79/Agent-Sandbox/issues/64), PR #78 |
| Disk | sbx keeps every image it pulls and has no prune: about 63 GB, then 45 GB. The wrappers prune by image ID, and #131 is still open | PR #34; [#131](https://github.com/mookeyj79/Agent-Sandbox/issues/131) |
| | Each sandbox's 30 GB of sparse disk files looks full in Explorer | PR #37 |
| | `sbx template rm` removes only the tag. The image stays under `sandbox-kit-assembled` | `docs/sbx-cli.md` "Templates" |
| Workspace litter | sbx leaves `shim-start.lock` in every workspace, so setup tells git to ignore it | PR #35 |
| Lifecycle gaps | There's no `sbx start`, and `sbx exec` starts a stopped sandbox | [#70](https://github.com/mookeyj79/Agent-Sandbox/issues/70) |
| | `sbx run` always adds `--dangerously-skip-permissions`, so the wrappers use `sbx exec` | `docs/sbx-cli.md` "Not captured yet" |
| | Files from `sbx cp` arrive owned by root, so the save step uses `sudo` | ADR 0004 |
| | `template save` needs a stopped sandbox and takes about 72 s | [#117](https://github.com/mookeyj79/Agent-Sandbox/issues/117) |
| Lost work | A failed history save used to force-delete the sandbox. Close now keeps it | PR #5 |
| | A history migration removed a folder that a running sandbox still mounted | [#116](https://github.com/mookeyj79/Agent-Sandbox/issues/116) |
| Credentials | Devin: sbx writes `credentials.toml` as JSON, so every sandbox after the first fails to sign in (open, sbx's bug) | [#126](https://github.com/mookeyj79/Agent-Sandbox/issues/126) |
| | sbx's stored Claude login doesn't reach `claude` in an `opencode` sandbox, so the wrappers carry a login themselves (an exception in ADR 0004) | [#87](https://github.com/mookeyj79/Agent-Sandbox/issues/87), [#106](https://github.com/mookeyj79/Agent-Sandbox/issues/106) |
| | Kiro keeps no sign-in. Docker Agent and Kiro get no skills, so the wrappers copy them in | README Agents/Signing in |
| | Unattended subscription tokens (`CLAUDE_CODE_OAUTH_TOKEN`) are still open upstream, which blocks TaskMaster Runs on a subscription | [sbx-releases#11](https://github.com/docker/sbx-releases/issues/11), [#997](https://github.com/docker/sbx-releases/issues/997); [TaskMaster#2](https://github.com/mookeyj79/TaskMaster/issues/2) |
| Clipboard | Copy and paste need sbx settings. OpenCode needed a Wayland data-control shim, because sbx's bridge reads the selection but doesn't forward it | PR #137, PR #147, PR #151 |
| Proxy quirks | An old deny on `host.docker.internal` makes connections hang rather than fail, and a dead host service answers HTTP 502 from the proxy. Ollama detection works around both | ADR 0005; `docs/sbx-cli.md` "A host service" |
| | Local-network UDP and ICMP are blocked | README Limitations |
| VM deaths | Crashes under load (MikeWasHere, OD-Characters) | [`sbx-vm-resilience.md`](sbx-vm-resilience.md) |
| | Upstream: random guest panics on Linux ([#977](https://github.com/docker/sbx-releases/issues/977)); a dead VM still shown as running, with `stop` hanging ([#908](https://github.com/docker/sbx-releases/issues/908)); PID 1 exit ([#920](https://github.com/docker/sbx-releases/issues/920)); host OOM ([#1011](https://github.com/docker/sbx-releases/issues/1011)); a corrupt runtime record after an OS crash ([#960](https://github.com/docker/sbx-releases/issues/960)) | upstream issues |
| Server use | No Debian package; a per-user daemon with no shipped systemd unit; "all Sandboxes stop when the daemon does" | [TaskMaster#2](https://github.com/mookeyj79/TaskMaster/issues/2) |

Two things are worth saying about this list. Most entries are **integration friction** that has already been paid for:
hidden prompts, disk, lifecycle gaps and credential quirks. Moving to another engine would mean paying a new set of
these. The **VM deaths are the one structural problem**, and the sbx-side fixes for them are still in progress
upstream.

## Part A: what more can be done with sbx

### A.1 New since `sbx-vm-resilience.md`

- **0.56.0 and 0.57.0 change nothing for memory, CPU, swap or crashes.** They added a clearer `/dev/kvm` error,
  network proxy recovery, and fixes for a daemon restart regression that could remove sandboxes. 0.57.0 added named
  sizes for cloud sandboxes and `--ttl none` for cloud sandboxes
  ([release notes](https://docs.docker.com/sandboxes-cli/release-notes/)). No local pause, resume or resize.
- **Host OOM confirmed as a failure mode on Ubuntu**, with the daemon staying silent about it:
  "That caused the OS (Ubuntu 24.04) to kill docker docklet because of OOM. The daemon wasn't able to contact the
  sandbox but did not relay that to the client"
  ([#1011](https://github.com/docker/sbx-releases/issues/1011), open). So the wrapper's `sbx exec` shows exit 255
  with no output, and that is what a host OOM kill looks like from our side.
- **A killed VM wedges the daemon, and recovering hits the other sandboxes.** On 0.57.0 (Windows), killing one
  `docker-docklet.exe` leaves `sbx ls` showing `running (detached)`. `stop`, `run` and `rm --force` hang for 7+
  minutes. `sbx daemon restart` clears them "and stops every other running sandbox too"
  ([#908](https://github.com/docker/sbx-releases/issues/908), comment 2026-12-21). So after one OOM kill, the usual
  fix (`sbx daemon restart`) also stops every healthy sandbox. **Unconfirmed** on a Linux host.
- **#977 (random guest panics on Linux hosts) is still open.** The reporter's tests show that
  `SAILOR_NO_DROP_CACHES=1` doesn't prevent it, and "Fewer vCPUs only makes it happen later". Docker added a
  `SAILOR_NO_PAGE_REPORTING=1` switch to the nightly for diagnosis
  ([#977](https://github.com/docker/sbx-releases/issues/977)). That reporter runs VMware alongside sbx. **Unconfirmed**
  whether nested or co-resident hypervisors make it worse. That matters for TaskMaster, where sbx would run nested
  inside a Proxmox VM.
- **An OS crash can corrupt sbx's runtime record**, so the sandbox disappears from `sbx ls`. Docker says a fix (sync
  before reboot, plus recovery from a backup) "is on the way"
  ([#960](https://github.com/docker/sbx-releases/issues/960)).
- **No cgroup manager inside the guest.** "Sandbox has no cgroup manager, so the only option right now is `ulimit`"
  ([#846](https://github.com/docker/sbx-releases/issues/846), open). The guest does expose a writable cgroup v2 tree
  to root (see A.4).
- **Resize is still create-only.** [#996](https://github.com/docker/sbx-releases/issues/996) asks for
  `sbx update <name> --memory 8g --cpus 4` on a stopped sandbox and has no reply. The wrappers' throwaway model makes
  this matter less: each launch is a new create, so a wrapper setting takes effect on the next launch.
- **No roadmap item found** for local pause and resume, memory snapshots, or a host-pressure policy, in the release
  notes or in issue searches for pause, suspend, hibernate, checkpoint, balloon and oom_score
  ([issue tracker](https://github.com/docker/sbx-releases/issues)). "Paused TTL" in 0.55 is about cloud sandboxes
  only ([release notes 0.55](https://docs.docker.com/sandboxes-cli/release-notes/)).

### A.2 Contain the VMs on the Linux host so pressure slows them instead of killing them

The user asked whether the OS can suspend and resume the VMs instead of killing them. **The kernel has no
"pause instead of OOM kill".** A cgroup can be frozen (`cgroup.freeze`), but freezing "stops" its processes and the
kernel docs don't say it frees any memory ([cgroup-v2](https://docs.kernel.org/admin-guide/cgroup-v2.html)). Freezing
alone therefore doesn't relieve memory pressure. The closest real behaviour is **throttling with reclaim**:

- `memory.high` is a "Memory usage throttle limit". "Going over the high limit never invokes the OOM killer". The
  cgroup is throttled and reclaimed instead ([cgroup-v2](https://docs.kernel.org/admin-guide/cgroup-v2.html)).
  systemd exposes it as `MemoryHigh=`, alongside `MemoryMax=` ("If memory usage cannot be contained under the limit,
  out-of-memory killer is invoked inside the unit"), `MemorySwapMax=`, `CPUWeight=`, `CPUQuota=` and `AllowedCPUs=`
  ([systemd.resource-control](https://www.freedesktop.org/software/systemd/man/latest/systemd.resource-control.html)).
- Reclaim needs somewhere to put a VM's pages. A KVM guest's RAM is ordinary anonymous memory of the VM process, so
  without swap there's nothing to reclaim into and throttling turns into stalls. **Host swap is therefore part of the
  fix.** Ubuntu ships "just 1GB of swap" by default, per its own developers
  ([ubuntu-devel, 2022](https://lists.ubuntu.com/archives/ubuntu-devel/2022-June/042116.html)). That is too small to
  absorb one 7.5 GiB VM. "It's Linux, so swap is already on" is likely true, but check the size: `swapon --show`.
  **Unconfirmed**: Mint 22's default swap size, and whether sbx's VMM locks guest memory, which would stop it being
  swapped. Check with `grep VmLck /proc/$(pgrep -x docker-docklet | head -1)/status`.

**How the processes sit today (to check on the host).** `sandboxd` is started on demand by the `sbx` CLI, and the
package ships no systemd unit ([TaskMaster#2](https://github.com/mookeyj79/TaskMaster/issues/2)). Each VM's host
process is `docker-docklet`, started through `containerd-shim-nerdbox-v1`
([sbx-vm-resilience.md §1](sbx-vm-resilience.md#hypervisor)). So the daemon and every VM most likely sit in the cgroup
of whichever terminal first ran `sbx`. **Unconfirmed.** Check with
`cat /proc/$(pgrep -x sandboxd)/cgroup /proc/$(pgrep -x docker-docklet | head -1)/cgroup`.

**Recipe (untested).** Run the daemon in the foreground (`sbx daemon start` without `-d`,
[reference](https://docs.docker.com/reference/cli/sbx/daemon/start/)) in its own systemd user unit, so it and its VMs
get one cgroup with limits:

```bash
sbx daemon stop
systemd-run --user --unit=sbx-sandboxd \
  -p MemoryHigh=70% -p MemorySwapMax=infinity \
  -p CPUWeight=50 \
  -p ManagedOOMPreference=avoid \
  sbx daemon start
# then check that the VMs landed in it:
systemctl --user status sbx-sandboxd    # lists docker-docklet under the unit's CGroup
```

- `MemoryHigh=70%` keeps all sandboxes together below 70% of host RAM. Past that, they're reclaimed into swap and
  slowed, not killed. Keep `MemoryMax=` unset or well above it, because reaching `MemoryMax` invokes the OOM killer
  inside the unit, and that kills a VM.
- `CPUWeight=50` (the default is 100) lets the desktop, the `sbx exec` client and Ollama win when the CPU is
  contended, without capping the sandboxes when the host is idle
  ([systemd.resource-control](https://www.freedesktop.org/software/systemd/man/latest/systemd.resource-control.html)).
  That fits "8+ cores busy for an hour" better than `--cpus`, which caps a sandbox even when nothing else is running.
- **Unconfirmed**:
  - whether the shims and VMs stay in the unit's cgroup, or containerd moves them;
  - whether `systemd-run --user` can apply memory and CPU limits, which needs those controllers delegated to the
    user manager (check with `cat /sys/fs/cgroup/user.slice/user-$(id -u).slice/user@$(id -u).service/cgroup.controllers`);
  - whether sbx's later `sbx` calls reuse this daemon instead of starting another one.

  If it works, make it a `~/.config/systemd/user/` unit with `loginctl enable-linger`. TaskMaster needs that anyway
  ([TaskMaster#2](https://github.com/mookeyj79/TaskMaster/issues/2)).
- The same `MemoryHigh=` and `CPUWeight=` can go on Ollama's system unit (`systemctl edit ollama`). That way Ollama
  and the sandboxes are throttled before anything is killed.

**"Suspend to swap" by hand (an idea, untested).** When host pressure rises, freeze one sandbox's VM
(`echo 1 > .../cgroup.freeze`, or `kill -STOP` on its `docker-docklet`) and lower its `memory.high`, so the kernel
swaps its pages out. Unfreeze it later. **Unconfirmed**: whether the guest, its vsock session and sbx's daemon put up
with a stopped VM. sbx marks unresponsive sandboxes `running (not responding)`
([troubleshooting](https://docs.docker.com/sandboxes-cli/troubleshooting/#sandbox-is-not-responding)). Whether it
ever acts on that is the open question already recorded in `sbx-vm-resilience.md`.

### A.3 Choose the OOM victim

- **The kernel's own OOM killer** picks by badness, and `oom_score_adj` shifts that
  ([proc.rst](https://docs.kernel.org/filesystems/proc.html)). The docs say only a privileged process may lower the
  value below its last setting, so an ordinary user can make browsers *more* likely victims but can't protect
  `docker-docklet` without root. **Unconfirmed** that this exact rule is in `proc.rst`; it's the kernel's documented
  `CAP_SYS_RESOURCE` rule.
- **earlyoom** acts when both available RAM and free swap fall below 10% (`-m`, `-s`). It sends SIGTERM first, then
  SIGKILL at half the threshold, to the process with the highest `oom_score`. `--avoid REGEX` and `--prefer REGEX`
  steer the choice ([earlyoom README](https://github.com/rfjakob/earlyoom)). For example:
  `earlyoom --avoid '^(docker-docklet|sandboxd|ollama)$' --prefer '^(chrome|firefox|code)$'`. This is the simplest
  lever with a real effect on a desktop. The README doesn't say any distro enables earlyoom by default.
- **systemd-oomd** kills **whole cgroups**, not single processes. Linux Mint left it out of Mint 21 after "negative
  feedback about systemd-oom" ([Mint blog, June 2022](https://blog.linuxmint.com/?p=4336)). **Unconfirmed** for Mint
  22, but likely still off: check with `systemctl status systemd-oomd`. Ubuntu Desktop does enable it, with
  `ManagedOOMSwap=kill` on the root slice ([ubuntu-devel](https://lists.ubuntu.com/archives/ubuntu-devel/2022-June/042116.html))
  and a 50% memory-pressure limit on `user@.service`, per a comment on
  [Launchpad #1972159](https://bugs.launchpad.net/ubuntu/+source/systemd/+bug/1972159) (**Unconfirmed** for 24.04). On an Ubuntu host
  where `sandboxd` shares a terminal's cgroup, oomd would kill the terminal and **every VM in it at once**. The unit
  in A.2 with `ManagedOOMPreference=avoid` is the way out: "systemd-oomd selects this cgroup only if there are no
  other viable candidates". It needs xattr support, and in user units it only counts when the cgroup's owner matches
  the monitored ancestor's
  ([systemd.resource-control](https://www.freedesktop.org/software/systemd/man/latest/systemd.resource-control.html)).

### A.4 Inside the guest: fence the test run, not the agent

**Observed** in this sandbox: the guest has cgroup v2 mounted read-write with the `cpuset cpu io memory hugetlb pids`
controllers, and root (`sudo -n`) can create a child cgroup, set `memory.max`, `cpu.max` and `pids.max`, and move a
shell into it. `systemd-run` is installed, but PID 1 is `sh`, not systemd, so it can't be used. A wrapper the agent's
rules could recommend for heavy suites (**untested at load**):

```bash
sudo mkdir -p /sys/fs/cgroup/heavy
echo "+memory +cpu +pids" | sudo tee /sys/fs/cgroup/cgroup.subtree_control >/dev/null
echo 5G         | sudo tee /sys/fs/cgroup/heavy/memory.max
echo "600000 100000" | sudo tee /sys/fs/cgroup/heavy/cpu.max     # 6 of 8 vCPUs
sudo sh -c 'echo $$ > /sys/fs/cgroup/heavy/cgroup.procs; exec sudo -u agent pytest -n 6'
```

This stops a runaway suite from taking the agent, the `sbx exec` session or PID 1 with it, because the guest OOM
killer acts inside `heavy` ([cgroup-v2](https://docs.kernel.org/admin-guide/cgroup-v2.html)). It does nothing against
a host-side kill. That still needs A.2 and the sizing below.

### A.5 Size the VMs smaller, in the wrappers

This is the direct answer to "can we tune the VMs to be smaller": yes. The only levers are `--cpus` and `--memory` at
create ([`sbx create`](https://docs.docker.com/reference/cli/sbx/create/)), and the wrappers pass neither
([sbx-vm-resilience.md §1](sbx-vm-resilience.md#how-to-change-them)). A concrete proposal for an issue:
`AGENT_SANDBOX_CPUS` and `AGENT_SANDBOX_MEMORY`, passed through on `sbx create` in both wrappers and on the template
prep sandbox. Unset keeps sbx's defaults. A good start on a 16 GB host with Ollama is `--memory 6g --cpus <threads-2>`.
Section 7 tests the combination.

### A.6 Worth asking Docker for

Comment with data on [#1011](https://github.com/docker/sbx-releases/issues/1011) (report OOM kills to the client)
and [#996](https://github.com/docker/sbx-releases/issues/996) (resize). Open new requests for:

- a shipped systemd user unit with resource properties;
- a default `OOMScoreAdjust` or cgroup placement for VMs;
- a local `sbx pause`/`resume` or save-to-disk.

## Part B: alternatives

Each candidate is rated against R1 to R14. "Docker inside" means R5. "Migration cost" is measured from today's
wrappers: two shells over the sbx CLI, `sandbox/setup.sh` inside, and sbx's proxy, kits and secrets.

### B.1 Plain Docker or Podman containers (including devcontainers, rootless, DinD, Sysbox)

- **Isolation: the weakest of the serious options.** Containers share the host kernel, so a kernel exploit escapes.
  Sysbox adds user namespaces to every container, but the project says it "does not (yet) provide the same level of
  isolation as VM-based alternatives or user-space OSes like gVisor" ([Sysbox](https://github.com/nestybox/sysbox)).
  Claude Code's docs accept a container as a boundary for `--dangerously-skip-permissions`
  ([sandbox environments](https://code.claude.com/docs/en/sandbox-environments.md)), but warn that a dev container
  doesn't "prevent a malicious project from exfiltrating anything accessible inside the container"
  ([devcontainer](https://code.claude.com/docs/en/devcontainer.md)). On Windows and macOS, Docker Desktop and Podman
  machine run the containers inside one Linux VM. That VM separates them from the host, but containers in it share
  one kernel. **Unconfirmed** for each product's exact VM layout.
- **Cross-platform:** yes, through Docker Desktop or Podman on Windows and macOS. Licences and Desktop's own VM limits
  apply (**Unconfirmed**: Docker Desktop's current licence terms for personal use).
- **Under memory pressure: the best behaviour of any option.** Processes are ordinary host processes. `--memory` is a
  hard limit, and an OOM "kills processes in a container", not the whole environment
  ([resource constraints](https://docs.docker.com/engine/containers/resource_constraints/)). File cache is the host's
  own, so the "guest holds its page cache" problem from `sbx-vm-resilience.md` doesn't exist. Swap works per
  container (`--memory-swap`). `docker pause` freezes a container. `docker checkpoint` (CRIU) is "experimental"
  ([docs](https://docs.docker.com/reference/cli/docker/checkpoint/)). Podman's `container checkpoint --export`
  supports migration ([podman](https://docs.podman.io/en/latest/markdown/podman-container-checkpoint.1.html)). Docker
  lowers the daemon's OOM score but not the containers' (same page).
- **Docker inside:** privileged `docker:dind` gives a path to root on the host (Coder: "Workspaces will be able to gain
  root access to the host machine"). Sysbox, envbox and rootless Podman avoid that
  ([Coder: Docker in workspaces](https://coder.com/docs/admin/templates/extending-templates/docker-in-workspaces)).
  Sysbox is Linux-only, "not officially supported by Docker", with best-effort support. It's still active: v0.7.2,
  2026-11-23 ([releases](https://github.com/nestybox/sysbox/releases)).
- **Network policy:** build it yourself. Anthropic's reference dev container runs an `init-firewall.sh` default-deny
  iptables script, which needs `NET_ADMIN`/`NET_RAW` ([devcontainer](https://code.claude.com/docs/en/devcontainer.md)).
  There's no domain approval flow and no credential-injecting proxy. Secrets would sit inside the container.
- **Devcontainer CLI** ([devcontainers/cli](https://github.com/devcontainers/cli), MIT, active) is only a front-end for
  the same containers. **DevPod** is unmaintained: "this repo has not been maintained for over a year"
  ([loft-sh/devpod#1992](https://github.com/loft-sh/devpod/issues/1992)). Its last release was v0.6.15 on 2025-03-10.
- **Migration cost: medium.** `docker run/exec/cp/rm` map almost one-to-one onto the wrappers' sbx calls. The cost is
  rebuilding the kits (nine agents' installs and sign-ins), the proxy, the approval flow and secret injection.

### B.2 Incus (LXD's community fork): system containers and VMs

- **Isolation:** two kinds of instance, chosen per instance. Unprivileged system containers share the kernel; the FAQ
  warns that "A privileged container can do things that affect the entire host". VMs run QEMU/KVM with their own
  kernel, which is the same class of boundary as sbx
  ([FAQ](https://linuxcontainers.org/incus/docs/main/faq/)).
- **Cross-platform: Linux servers only.** "The Incus daemon only works on Linux". Windows and macOS get only the
  client ([installing](https://linuxcontainers.org/incus/docs/main/installing/)). Native packages exist in Debian 13
  and Ubuntu 24.04+, and Zabbly has newer ones (same page). Mint isn't mentioned, but it's built on Ubuntu 24.04.
- **Resource control:** `limits.cpu` (count or pinning), `limits.memory`, and for containers
  `limits.cpu.allowance` (soft % or hard time slice), `limits.memory.enforce=soft` and `limits.memory.swap`. VMs get
  memory hotplug, and shrinking goes through the balloon
  ([instance options](https://linuxcontainers.org/incus/docs/main/reference/instance_options/)). These can change on
  a running instance where marked live-updatable. Neither sbx's create-only rule nor
  [#996](https://github.com/docker/sbx-releases/issues/996) applies.
- **Under pressure, and pause or save:** `incus pause` freezes an instance
  ([manpage](https://linuxcontainers.org/incus/docs/main/reference/manpages/incus/pause/)). With
  `migration.stateful=true`, a VM can be stopped and snapshotted **with its memory state**, which is real
  suspend-to-disk. Evacuation has a `stateful-stop` mode. Container state goes through CRIU and is "not fully
  supported" ([search summary of the Incus docs](https://linuxcontainers.org/incus/docs/main/howto/move_instances/);
  **Unconfirmed** in exact wording). The catch is that a stateful VM can't use virtiofs ("`virtiofs` doesn't support
  live migration"), so directory shares fall back to 9p, which is slower
  ([disk devices](https://linuxcontainers.org/incus/docs/main/reference/devices_disk/),
  [performance tuning](https://linuxcontainers.org/incus/docs/main/explanation/performance_tuning/)). A VM is still
  killed whole by a host OOM, as with sbx. A container loses one process.
- **Docker inside:** native in a VM. In a container it needs `security.nesting=true`
  ([FAQ](https://linuxcontainers.org/incus/docs/main/faq/)).
- **Mounts:** `disk` devices with `readonly`. VMs share through virtiofs or 9p, and containers can `shift` UIDs
  ([disk devices](https://linuxcontainers.org/incus/docs/main/reference/devices_disk/)). **Unconfirmed**: that a
  virtiofs share keeps host UID 1000 ownership for the guest's UID 1000 user.
- **Network policy:** ACLs on bridge or OVN networks, by CIDR, protocol and port, default reject, with a logged mode.
  There's no domain matching ([network ACLs](https://linuxcontainers.org/incus/docs/main/howto/network_acls/)).
  Domain allowlists, approvals and credential injection mean running your own egress proxy. Reaching Ollama means
  listening on the bridge address: VM proxy devices are "NAT mode only"
  ([proxy devices](https://linuxcontainers.org/incus/docs/main/reference/devices_proxy/)).
- **Maturity:** v7.8.0 on 2026-12-18, Apache-2.0, about 7k stars, with a REST API that suits a Node service
  ([lxc/incus](https://github.com/lxc/incus)).
- **Migration cost:** high for the desktops (no Windows or macOS server). Medium for TaskMaster: `incus
  launch/exec/file push/pull/delete` map onto R4, and templates become images (`incus publish`). Kits, the proxy and
  secrets must be rebuilt, the same as B.1.

### B.3 Plain VMs: QEMU/libvirt, Multipass, Lima

- **Isolation:** a full VM, with its own kernel.
- **Cross-platform:** libvirt and QEMU are mainly Linux. **Multipass** runs on Linux, macOS and Windows. Its
  `suspend` isn't supported on the Apple Virtualization driver
  ([suspend](https://canonical.com/multipass/docs/latest/reference/command-line-interface/suspend/)). CPU, memory
  and disk change only on a stopped instance
  ([modify an instance](https://canonical.com/multipass/docs/latest/how-to-guides/manage-instances/modify-an-instance/)).
  **Lima** runs on macOS (VZ by default) and Linux (QEMU), and lists a WSL2 VM type for Windows
  ([VM types](https://lima-vm.io/docs/config/vmtype/)). It recommends agents run inside a VM to "prevent agents from
  directly reading, writing, or executing the host files", but describes no network restrictions
  ([AI agents inside Lima](https://lima-vm.io/docs/config/ai/inside/)).
- **Under pressure:** the same memory model as sbx: guest RAM is host process memory. But the tools are mature:
  libvirt's balloon with free page reporting, `virsh suspend`, and `virsh managedsave` to disk
  ([virsh](https://www.libvirt.org/manpages/virsh.html),
  [domain XML memballoon](https://libvirt.org/formatdomain.html#memory-balloon-device)). **Unconfirmed** beyond those
  pages' existence.
- **Docker inside:** native.
- **Network policy and secrets:** build your own.
- **Maturity:** high. Lima is a CNCF incubating project, v2.3.1 on 2026-12-07; Multipass is v1.17.2 on 2026-11-18
  ([GitHub](https://github.com/lima-vm/lima), [GitHub](https://github.com/canonical/multipass)).
- **Migration cost:** high. A VM per launch is slow to boot unless you keep warm VMs, and these tools don't build
  "throwaway per launch" in.

### B.4 Kata Containers and Firecracker-based runners (including E2B self-hosted)

- **Kata:** an OCI runtime that puts each container in a small VM. It's Linux-only and aimed at Kubernetes and
  containerd. Docker can use it as a runtime, but the guide uses "the deprecated Go runtime" and is "tested only with
  QEMU" ([how-to-use-kata-with-docker](https://github.com/kata-containers/kata-containers/blob/main/docs/how-to/how-to-use-kata-with-docker.md)).
  Docker inside Kata needs workarounds, because virtiofs "*cannot* be used as a 'upper layer' of `overlayfs`"
  ([DinD with Kata](https://github.com/kata-containers/kata-containers/blob/main/docs/how-to/how-to-run-docker-with-kata.md)).
  It supports memory resize via virtio-mem on QEMU
  ([virtio-mem](https://github.com/kata-containers/kata-containers/blob/main/docs/how-to/how-to-use-virtio-mem-with-kata.md)).
  Active: 4.5.0, 2026-12-18.
- **Firecracker:** a microVMM, not a product. It can pause and snapshot a VM: "all vCPU threads are paused". Full
  snapshots are supported, while diff snapshots are a developer preview. Network connectivity "is not guaranteed to
  be preserved after resume", and resuming one snapshot twice duplicates secrets
  ([snapshot support](https://github.com/firecracker-microvm/firecracker/blob/main/docs/snapshotting/snapshot-support.md)).
- **E2B Runtime** (Apache-2.0) packages Firecracker with an API. "E2B Embed" runs "the whole stack, real Firecracker
  sandboxes included, on a single Linux host with KVM" via Docker Compose, with PostgreSQL, Redis, ClickHouse and
  object storage. It has pause and resume (memory diffs), auto-pause for idle sandboxes, and fork
  ([e2b-dev/runtime](https://github.com/e2b-dev/runtime)). **Unconfirmed** that Embed includes every one of those
  features.
- **Fit:** Linux only. Strong isolation and the best suspend story. It's a sizeable stack to run, and SDK-driven
  ("agent outside, commands inside") rather than "agent inside with a PTY". **Unconfirmed** how well a long-lived
  interactive Claude TUI fits.

### B.5 gVisor

- **Isolation:** a user-space kernel. Stronger than a container, weaker than a VM. Coder's docs say it's "slower,
  especially for file-heavy work", and that "some Linux features don't work"
  ([Coder sandbox agents](https://coder.com/docs/templates/extending-templates/sandbox-agents/)).
- **Linux only.**
- **Docker inside:** works with Docker 27 to 29, but needs `--net-raw` and `--allow-packet-socket-write` ("allows
  sandboxed code to craft arbitrary network packets"), tmpfs or the classic snapshotter for `/var/lib/docker`, and
  `--iptables=false`. `--expose` doesn't publish ports
  ([Docker in gVisor](https://gvisor.dev/docs/tutorials/docker-in-gvisor/)).
- **Under pressure:** runs inside the host's cgroups like a container. Native checkpoint and restore (`runsc
  checkpoint`). Docker's checkpoint path is limited to restoring into the same container
  ([checkpoint/restore](https://gvisor.dev/docs/user_guide/checkpoint_restore/)).
- **Maturity:** high: weekly releases, release-20261221.0.
- **Fit:** a runtime choice under B.1 or B.2 (Incus doesn't offer it; Docker and Kubernetes do). It isn't a product
  by itself.

### B.6 Claude Code's built-in sandbox, and Anthropic's sandbox-runtime (`srt`)

- **The built-in Bash sandbox is explicitly not a boundary:** "Bash sandboxing isn't a security boundary. Anyone who
  can choose the commands Claude runs ... can get around it." It covers only Bash, PowerShell and Monitor. Hooks and
  MCP servers run outside it. It runs on macOS, Linux and WSL2, not native Windows
  ([sandboxing](https://code.claude.com/docs/en/sandboxing.md)).
- **`srt`** wraps the whole process with Seatbelt (macOS) or bubblewrap (Linux), and has an alpha Windows backend.
  Network access is denied by default with a domain allowlist through host proxies, and `deniedDomains` wins
  ([README](https://github.com/anthropics/sandbox-runtime)). Claude Code accepts it for unattended
  `--dangerously-skip-permissions` runs, as "a beta research preview"
  ([sandbox environments](https://code.claude.com/docs/en/sandbox-environments.md)). On Linux, its deny list of
  sensitive paths "does not cover anything the session creates later, such as `git init`" (same page). Its README
  mentions no CPU or memory limits (**Unconfirmed**: only the first part of the README was read). It blocks nested
  user namespaces, so rootless Podman and Chromium's sandbox fail by default. There's no Docker inside.
- **Fit:** a **layer**, not a replacement. It's fine for the `-local` commands, or inside a sandbox for defence in
  depth. It doesn't meet R5 (Docker), R7 (secrets stay on the host), R9 (it's a beta and shares the host kernel) or
  R13 (no resource isolation). It covers only Claude, not the other eight agents' native tooling. **Unconfirmed**
  whether `srt` can wrap the other agents.

### B.7 Hosted or self-hostable platforms

- **Coder** (AGPL-3.0, v2.39.7, 2026-12-15): workspaces from Terraform templates on Docker or Kubernetes. It offers
  Sysbox, envbox or rootless Podman for Docker inside
  ([docs](https://coder.com/docs/admin/templates/extending-templates/docker-in-workspaces)). Its "Sandbox agents"
  guidance adds a VM, gVisor or Kata per workspace, egress proxies and scoped secrets
  ([sandbox agents](https://coder.com/docs/templates/extending-templates/sandbox-agents/)). Its process-level "Agent
  Firewall" needs Premium and "is being phased out"
  ([Agent Firewall](https://coder.com/docs/ai-coder/agent-boundaries)). It's a whole platform that overlaps
  TaskMaster's own scope (web UI, sessions).
- **Daytona:** the open-source repo is archived. "As of June 2026, Daytona's core development has moved to a private
  codebase" ([daytonaio/daytona](https://github.com/daytonaio/daytona)). Not viable to self-host going forward.
- **E2B:** see B.4. A cloud service, or Embed on one host.
- **Modal-style hosted sandboxes, and Claude Code cloud sessions:** they run off your hardware, so they can't use the
  local Ollama and the GTX 1660 (R8, R14). Claude Code cloud sessions run "in an isolated, Anthropic-managed virtual
  machine" ([sandbox environments](https://code.claude.com/docs/en/sandbox-environments.md)). They're fine for some
  Runs, but not as the sandbox engine.
- **Hermitbox** (TaskMaster [#29](https://github.com/mookeyj79/TaskMaster/issues/29)) is now `v0id-user/hermitbox`:
  v0.3.7, 16 stars, AGPL-3.0 ([GitHub](https://github.com/v0id-user/hermitbox)). Still too young.
- **Proxmox VE itself:** the server already runs on Proxmox
  ([TaskMaster#7](https://github.com/mookeyj79/TaskMaster/issues/7)). Proxmox manages KVM VMs and LXC containers
  through a REST API ([PVE docs](https://pve.proxmox.com/pve-docs/)). TaskMaster could create sandbox VMs directly on
  Proxmox, with no nested virtualization. **Unconfirmed**: per-VM startup time and the API's fit for create-per-session.

## 5. Comparison

✓ = meets it out of the box, ~ = with work or partly, ✗ = no.

| | Isolation | Win / mac / Linux | Caps and live resize | Behaviour under host pressure | Pause or save state | Docker inside | Domain egress + approvals + secret injection | Maturity | Migration cost |
|---|---|---|---|---|---|---|---|---|---|
| **sbx (today)** | VM | ✓ / ✓ / ✓ | at create only | whole VM OOM-killed; daemon goes quiet ([#1011](https://github.com/docker/sbx-releases/issues/1011)) | ✗ (filesystem templates only) | ✓ own daemon | ✓ / ✓ / ✓ | pre-1.0, weekly releases, open crash bugs | none |
| **sbx + Part A** | VM | ✓ / ✓ / ✓ | at create; host cgroup over all | throttled into swap (untested) | ✗ | ✓ | ✓ / ✓ / ✓ | same | small |
| Docker/Podman + Sysbox | shared kernel, user namespaces | ~ (Sysbox Linux-only) | ✓ live | one process OOM-killed; shared page cache | `pause` ✓, CRIU experimental | ✓ Sysbox / ~ | ~ / ✗ / ✗ (build it) | high (Sysbox: best-effort) | medium |
| Incus container | shared kernel | Linux only | ✓ live, soft limits, swap | one process OOM-killed | `pause` ✓, CRIU partial | ✓ nesting | ~ CIDR ACLs / ✗ / ✗ | high | medium (server) |
| **Incus VM** | VM | Linux only | ✓ (hotplug, balloon) | whole VM, cgroup and swap tunable | `pause` ✓, **stateful stop and snapshot ✓** (costs virtiofs) | ✓ | ~ CIDR ACLs / ✗ / ✗ | high | medium (server) |
| libvirt / Multipass / Lima | VM | Multipass ✓✓✓, Lima mac/Linux (+WSL2) | stopped only (Multipass) | whole VM | `suspend`/`managedsave` ✓ (Multipass not on Apple VZ) | ✓ | ✗ / ✗ / ✗ | high | high |
| Kata | VM per container | Linux only | virtio-mem | whole VM | ~ | ~ workarounds | ✗ | high, K8s-oriented | high |
| E2B Embed (Firecracker) | microVM | Linux only | per-template | whole VM | **pause/resume/fork ✓** | **Unconfirmed** | ~ | medium; heavy stack | high |
| gVisor | user-space kernel | Linux only | ✓ (cgroups) | like a container | `runsc checkpoint` ✓ | ~ flags and workarounds | ✗ | high | medium (as a runtime) |
| Claude sandbox / `srt` | process policy, **not a boundary** (built-in) / beta (`srt`) | ✓ / ✓ / ~ (WSL2; srt alpha on Windows) | ✗ | host processes | ✗ | ✗ | ~ domains / ✗ / ✗ | beta | low, Claude only |
| Coder | whatever the template uses | server + any client | template | template | template | ✓ (Sysbox/envbox) | ~ (Premium firewall being phased out) | high | high; overlaps TaskMaster |
| DevPod / Daytona OSS | n/a | n/a | n/a | n/a | n/a | n/a | n/a | **unmaintained / archived** | n/a |

## 6. Recommendation: hybrid. Harden sbx on the desktops, and prove Incus VMs for the server

**Desktops (Windows, Mint, macOS): stay on sbx, and do Part A.** Nothing else gives VM isolation, Docker inside, a
domain allowlist with approvals and host-held credentials on all three OSes. Moving would trade the known pain list
(section 2) for an unknown one. It would also break ADR 0001's two-wrapper design, which assumes one CLI with the
same behaviour everywhere. The crashes have specific causes that Part A goes after, in order of payoff:

1. Find out which of the four causes it was, from the host logs (`sbx-vm-resilience.md` §3).
2. Add `AGENT_SANDBOX_CPUS`/`AGENT_SANDBOX_MEMORY` to both wrappers (A.5).
3. Give the host enough swap and run the daemon in a `MemoryHigh`/`CPUWeight` unit (A.2).
4. Use earlyoom with `--avoid docker-docklet` (A.3).
5. Fence `pytest -n` in a guest cgroup (A.4).

Steps 3 and 4 need a test first: section 7.

**TaskMaster's Linux server: test Incus VMs before committing to sbx there.** The server changes the case:

- R1's cross-platform requirement doesn't apply there.
- The sbx-on-server problems are real: no Debian package, a per-user daemon with no unit, a CLI-only API with
  breaking changes, nested KVM inside Proxmox next to an open guest-panic bug, and no unattended subscription token
  ([TaskMaster#2](https://github.com/mookeyj79/TaskMaster/issues/2)).
- TaskMaster's Runs already plan to keep GitHub work on the host, so the sandbox needs only Anthropic plus read-only
  registries ([TaskMaster#9](https://github.com/mookeyj79/TaskMaster/issues/9)). That makes a self-built egress
  proxy a smaller job.

Incus gives:

- a REST API that fits a Node service;
- live-adjustable limits;
- `pause`, and stateful stop and snapshot for idle Sessions, which is the suspend the user asked for;
- VMs with Docker inside;
- Debian 13 packages.

What has to be built: an egress proxy with domain rules, credential injection (or Host-side GitHub as in #9), and
Ollama on the bridge. Incus *containers* are the fallback if nested-VM performance inside Proxmox disappoints. They
trade kernel isolation for much better behaviour under memory pressure. Creating VMs directly on Proxmox is the other
fallback.

**Keep the Agent Environment engine-neutral either way.** `sandbox/setup.sh`, `launch.sh` and the staging folder
contract (ADR 0002, ADR 0004) need nothing sbx-specific except the kits' agent installs and sign-in wiring. Keeping it
that way is what makes the hybrid cheap.

**Not recommended as the engine:**

- `srt` and the built-in sandbox: not a boundary, or a beta.
- gVisor and Kata: Docker inside needs workarounds, and both are Linux-only runtimes rather than products.
- E2B Embed: strong, but a heavy stack, and SDK-shaped. Revisit for unattended Runs.
- DevPod and Daytona OSS: unmaintained or archived.
- Hermitbox: too young.
- Plain DinD: a root path to the host.

## 7. Proof of concept: the same heavy load that kills sbx

Goal: under the workload that killed MikeWasHere and OD-Characters, find out which setups survive and how they fail.
Run it on the same Linux Mint host.

**Workload, the same for every arm:**

- `pytest -n 8` (or the crashing project's real suite) in a loop for 60 minutes;
- at the same time, a script on the host calling Ollama `/api/generate` every 10 s with the usual model and context;
- optionally a third run with `stress-ng --vm 1 --vm-bytes 60%` on the host, to force memory pressure.

**Arms:**

1. sbx with defaults (control; expected to fail).
2. sbx with `--cpus <threads-2> --memory 6g`.
3. Arm 2 plus the A.2 unit (`MemoryHigh=70%`, `CPUWeight=50`), host swap of 2× the largest sandbox, and earlyoom
   with `--avoid`.
4. **Incus VM**: `incus launch images:debian/13 poc --vm -c limits.cpu=<threads-2> -c limits.memory=6GiB`, the
   project as a `disk` device at the same path, Docker installed, `sandbox/setup.sh` run by hand. Ollama is reached at
   the `incusbr0` gateway address, with `OLLAMA_HOST` bound there.
5. *(Optional)* an Incus container with `security.nesting=true`, same limits.

**Record, every minute:**

- the host's `/proc/pressure/{memory,cpu}`, `free -m` and `swapon --show`;
- the RSS of each VM process (`docker-docklet` or `qemu-system-x86_64`);
- the guest's `MemAvailable`;
- whether the test loop's iterations finish, and how long each takes;
- Ollama latency;
- at the end: `journalctl -k | grep -i -E 'oom|killed process'`, `journalctl -u earlyoom`, and the `sbx daemon logs`
  markers from `sbx-vm-resilience.md` §3.

For arm 4, also run `incus pause poc` and `incus resume poc` mid-run, and a stateful stop/start with
`migration.stateful=true`. That instance needs a 9p share, so time its effect on the test suite.

**Pass:** 60 minutes with no VM lost and no OOM kill of a VM process. The suite runs at most about 1.5× slower than
an unloaded baseline, and Ollama answers within 2× its baseline latency.

**Decision rule:**

- Arm 3 passes: ship Part A in the wrappers and keep sbx everywhere.
- Arm 3 fails and arm 4 passes: Incus for TaskMaster, Part A on the desktops.
- Both fail: the host is undersized for this load; cut parallelism or add RAM.

## 8. Open questions

- Do `sandboxd`'s shims and VMs stay in the cgroup of a `systemd-run --user` unit, and does sbx then reuse that
  daemon? (A.2)
- Is the user manager's memory controller delegated on Mint 22? Is systemd-oomd off there? How big is Mint 22's
  default swap?
- Does sbx lock guest memory (`VmLck`), which would stop host swap from helping?
- Does a frozen (`SIGSTOP` or `cgroup.freeze`) `docker-docklet` survive, with its sessions, or does sbx tear it down?
- Was the MikeWasHere crash a host OOM, a guest panic (#977), PID 1, or an auto-stop? Still unread from the host logs.
- Is `#977`-style instability worse with sbx nested inside a Proxmox VM? TaskMaster#15 should measure it.
- For Incus VMs: virtiofs UID mapping for the project mount, boot time per Session, and the cost of 9p when
  `migration.stateful` is on.
- Egress for a non-sbx engine: which proxy (Squid, mitmproxy, or `srt`'s proxy run on the host), and how to inject
  `x-api-key` and the GitHub token without the sandbox seeing them? Is there an existing open-source
  credential-injecting proxy worth adopting? None was found.
- Would Docker give the local socket API early access ([#884](https://github.com/docker/sbx-releases/issues/884)) for
  TaskMaster, which would remove the CLI-adapter risk?
