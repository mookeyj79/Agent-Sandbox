# Keeping sbx sandbox VMs alive under heavy load

Research notes, December 2026, against sbx 0.55.x to 0.57.0. Sources are Docker's docs, Docker's own blog, the
[docker/sbx-releases](https://github.com/docker/sbx-releases) issue tracker (where Docker staff answer), Linux kernel
docs and the upstream docs of the other tools involved. Anything marked **Unconfirmed** has no primary source.
**Observed** means measured inside a sandbox on this setup on 2026-12-21, not taken from a document.

## Summary

- A local sandbox gets **all host CPUs** and **half of host RAM** (up to 32 GiB) by default, **no swap**, a 20 GB root
  disk and a 10 GB Docker disk. `--cpus` and `--memory` change CPU and RAM, but only when the sandbox is created.
  There's no setting that changes them for every sandbox.
- Guest RAM is taken from the host only as the guest uses it, and the guest's file cache counts too. So several
  sandboxes at 50% each, plus Ollama, can promise the host more memory than it has. Nothing stops that.
- There are four known ways a VM goes down: a guest kernel panic (an open Linux-host bug, #977), the sandbox's PID 1
  exiting (#920), auto-stop 30 s after the last session disconnects, and the VM process being killed on the host
  (#908). The first three leave lines in `daemon.log`. A host OOM kill leaves its line in the host kernel log.
- The guest's console (`kmsg`) is already copied into the host's `daemon.log`. So the guest kernel log *does* survive
  a crash, on the host.
- Inside this sandbox's guest, sbx's "host memory pressure" signal fired at 06:15:27 CST on 2026-12-21. That is about
  14 s after the OD-Characters sandbox's last session record. This supports the host-memory hypothesis for that
  crash. It doesn't prove it.

## 1. Virtualisation and default resources

### Hypervisor

- Docker's own VMM sits on each OS's native hypervisor: "Apple's Hypervisor.framework, Windows Hypervisor Platform,
  and Linux KVM". Docker "built a new VMM" rather than adapting Firecracker
  ([Docker blog](https://www.docker.com/blog/why-microvms-the-architecture-behind-docker-sandboxes/)). Upstream
  docs: [KVM API](https://docs.kernel.org/virt/kvm/api.html),
  [Windows Hypervisor Platform](https://learn.microsoft.com/en-us/virtualization/api/). Neither upstream says
  anything specific to sbx.
- Docker's docs only say "lightweight virtual machine (microVM)"
  ([architecture](https://docs.docker.com/sandboxes/architecture/),
  [isolation](https://docs.docker.com/sandboxes/security/isolation/)).
- The host-side process for each VM is `docker-docklet` (`docker-docklet.exe` on Windows). It's started through the
  containerd shim `containerd-shim-nerdbox-v1`. The VMM library is "sailor" (`libsailor.so`), and the guest kernel is
  `7.0.14-sailor.N` ([#977](https://github.com/docker/sbx-releases/issues/977),
  [#908](https://github.com/docker/sbx-releases/issues/908),
  [#630](https://github.com/docker/sbx-releases/issues/630)). `sbx diagnose` names Windows' backend `WHPX` (#908).
- Before the current VMM, Windows used `com.docker.openvmm.exe`
  ([#37](https://github.com/docker/sbx-releases/issues/37)), "the VM runtime we used previously"
  ([#736](https://github.com/docker/sbx-releases/issues/736), Docker staff).

### Defaults

| Resource | Default | Source |
|---|---|---|
| vCPU | `--cpus 0`, meaning all host CPUs (capped at 16 on Linux arm64) | [`sbx create`](https://docs.docker.com/reference/cli/sbx/create/), [`sandboxOptions`](https://docs.docker.com/sandboxes-cli/configuration/environment-files/#sandboxoptions) |
| RAM | 50% of host memory, clamped to 512 MiB–32 GiB | [`sbx create`](https://docs.docker.com/reference/cli/sbx/create/) |
| Swap | none (guest `SwapTotal: 0`; `CONFIG_SWAP=y`, `CONFIG_ZRAM=y`, `CONFIG_ZSWAP=y`) | Observed. Docs don't mention swap. zram built in since v0.42.0 ([#447](https://github.com/docker/sbx-releases/issues/447)) |
| Root `/` | 20 GB, sparse | [CLI troubleshooting](https://docs.docker.com/sandboxes-cli/troubleshooting/#sandbox-runs-out-of-disk-space) |
| `/var/lib/docker` | 10 GB | same, and [settings](https://docs.docker.com/ai/sandboxes/configuration/settings/) |

On this setup the guest sees 8 vCPUs and 7.5 GiB. That fits a host with 8 logical CPUs and about 16 GB of RAM. So
by default **one busy sandbox can use every core on the host**. **Unconfirmed**: the host's real CPU count and RAM.

Memory is taken lazily. Docker staff say the runtime "only takes host memory as the sandbox actually uses it, so a
large limit doesn't reserve that memory up front", and that the old 75% cap "applied to each sandbox separately, so
two sandboxes at 75% could already commit 150%" ([#736](https://github.com/docker/sbx-releases/issues/736)). Since
v0.51, sbx only warns when a single sandbox's limit is above 75%. The guest hands freed pages back with virtio-balloon
free page reporting: the kernel command line has `page_reporting.page_reporting_order=0` and
`page_reporting_delay_ms=500` (observed, and [#447](https://github.com/docker/sbx-releases/issues/447)). **Guest page
cache stays in the VM process's host RSS.** The host only reclaims it by telling the guest to drop caches when the
host is under memory pressure ([#828](https://github.com/docker/sbx-releases/issues/828), fixed in v0.54.0). A guest
showing 5 GB `MemAvailable` can still hold several GB of host RAM.

### How to change them

| What | How | Scope |
|---|---|---|
| CPU | `sbx create --cpus N` / `sbx run --cpus N` | per sandbox, at creation |
| RAM | `sbx create -m 8g` / `--memory 8g` (min 512 MiB, max host RAM, warns above 75%) | per sandbox, at creation |
| CPU and RAM from a file | `sandboxOptions: {cpus: 4, memory: 8g}` in an `sbxenv.yaml` used with `sbx env run` (experimental) | per environment file ([docs](https://docs.docker.com/sandboxes-cli/configuration/environment-files/#sandboxoptions)) |
| Root disk | `DOCKER_SANDBOXES_ROOT_SIZE=40g sbx run …` | env var when the sandbox is created ([docs](https://docs.docker.com/sandboxes-cli/troubleshooting/#sandbox-runs-out-of-disk-space)) |
| Docker disk | `sbx settings set sandbox.disk.dockerVolume 20g` ([settings](https://docs.docker.com/ai/sandboxes/configuration/settings/)), or `DOCKER_SANDBOXES_DOCKER_SIZE=20g` ([troubleshooting](https://docs.docker.com/sandboxes-cli/troubleshooting/#sandbox-runs-out-of-disk-space)) | new sandboxes; doesn't resize existing ones |
| Clone-mode disk | `DOCKER_SANDBOXES_CLONED_WORKSPACE_SIZE` | Docker staff in [#426](https://github.com/docker/sbx-releases/issues/426) |
| Swap | none in sbx | see section 4 |

- No `sbx settings` key sets CPU or RAM for every sandbox
  ([settings](https://docs.docker.com/ai/sandboxes/configuration/settings/)).
- An existing sandbox can't be resized. The request is open as
  [#996](https://github.com/docker/sbx-releases/issues/996).
- There's no pids cap ([#426](https://github.com/docker/sbx-releases/issues/426)).
- 0.55 stopped reading a list of `DOCKER_SANDBOXES_*` variables. The size variables aren't on that list
  ([release notes](https://docs.docker.com/sandboxes-cli/release-notes/#055)), and the current troubleshooting page
  still documents them.
- This repo's wrappers call `sbx create` without `--cpus` or `--memory` (`agent-sandbox.sh` lines 736–845), so every
  sandbox gets the defaults.

## 2. What can kill or freeze a sandbox VM

| Mechanism | Evidence it exists | Leaves a trace | Fits the local evidence? |
|---|---|---|---|
| **Host OOM killer kills `docker-docklet`** | The kernel picks the task with the highest badness, which is roughly its share of RAM plus swap; `oom_score_adj` shifts that ([proc.rst §3.1](https://docs.kernel.org/filesystems/proc.html)). A 7.5 GB VM process is usually the biggest task on a 16 GB host. Docker's docs don't mention it. A macOS user reports VMs dying "repeatedly under host memory pressure" ([#353](https://github.com/docker/sbx-releases/issues/353)). | Host `journalctl -k`: `Out of memory: Killed process … (docker-docklet)`. In `daemon.log`: `shim disconnected` / `cleaning up dead shim` with no stop request ([#908](https://github.com/docker/sbx-releases/issues/908)) | **Strong for OD-Characters** (Ollama on the same host, plus the drop-cache signal at the time of the crash, see below). Possible for MikeWasHere if other sandboxes or Ollama were holding RAM. |
| **systemd-oomd / earlyoom** | systemd-oomd SIGKILLs a whole cgroup when PSI or swap crosses a limit ([man](https://www.freedesktop.org/software/systemd/man/latest/systemd-oomd.service.html)). The daemon runs as the user (a systemd user unit in [#630](https://github.com/docker/sbx-releases/issues/630)), so it can be killed together with the user session's other processes. **Unconfirmed**: whether Linux Mint turns oomd on by default. | `journalctl -u systemd-oomd`, `oomctl` | Same as above |
| **Guest kernel panic or hang** | Open: on a Linux host, guests running `7.0.14-sailor.8/.9/.16` oops or panic at random, under load and at idle. After a panic `docker-docklet` spins at 100% of one core and `sbx stop` hangs. Docker is testing whether free page reporting or `drop_caches` is involved ([#977](https://github.com/docker/sbx-releases/issues/977)). | Guest console in `daemon.log` (`target: kmsg`). The guest runs `kernel.panic = 0` (observed), so a panicked guest **halts and stays up**; it doesn't reboot. | Partly. Our guest is `sailor.15`. A panic would show as a hung VM, not one that's gone, and its oops would be in `daemon.log`. |
| **The sandbox's PID 1 exits** | PID 1 is `sh -c "trap 'kill -TERM -1; wait' TERM; sleep infinity & wait"`, owned by `agent` (observed). If that `sh` or its `sleep infinity` child dies, `wait` returns, the container exits and the VM goes down with it. One reporter's test SIGKILLed every process owned by the sandbox user and killed the VM this way ([#920](https://github.com/docker/sbx-releases/issues/920)). Inside its PID namespace, init only gets signals it has a handler for ([pid_namespaces(7)](https://man7.org/linux/man-pages/man7/pid_namespaces.7.html)). SIGTERM has one here, so `kill 1` or a broad `pkill`/`killall sh`/`killall sleep` would stop the VM. | `daemon.log`: `guest event stream ended: guest connection closed`, then `shim disconnected`, with no kmsg panic (#920). Docker said a line giving the exit status (`status 137 (128 + signal 9)`) was in review. **Unconfirmed** whether it has shipped. | Possible for the crash during a `sed`, and for any cleanup step that kills processes broadly |
| **Auto-stop after the last session ends** | A non-detached local sandbox "normally stops after its last session ends" ([lifecycle](https://docs.docker.com/sandboxes/lifecycle/), [usage](https://docs.docker.com/sandboxes-cli/usage/#keep-a-sandbox-running-in-the-background)). Grace period: 30 s (`session disconnected, deferring auto-stop` delay 30s, then `auto-stop grace period expired, stopping runtime`, [#920](https://github.com/docker/sbx-releases/issues/920)). The wrappers attach with `sbx exec -it`, so if that host-side client dies or loses its connection, the VM stops 30 s later. | Those two `daemon.log` lines | Possible: the host-side `sbx exec` client could be OOM-killed or starved, or its terminal could close |
| **Daemon thinks a dead VM is still running** | On Windows a VM died while idle. `sbx ls` still said `running (detached)` and `sbx stop` hung. `sbx daemon restart` recovered it ([#908](https://github.com/docker/sbx-releases/issues/908)). Killing `docker-docklet.exe` reproduces it. | `shim disconnected`, `ttrpc: closed` | Relevant on the Windows host |
| **Watchdog or health check stops an unresponsive VM** | sbx detects an unresponsive sandbox and *shows* `running (not responding)`; the docs tell **you** to stop and start it ([troubleshooting](https://docs.docker.com/sandboxes-cli/troubleshooting/#sandbox-is-not-responding)). Nothing documented kills it. **Unconfirmed** whether any vsock heartbeat timeout stops a VM. | `sbx ls` status | Nothing points to it |
| **Idle timeout or TTL** | Local sandboxes have "no expiration timer". TTL and `--on-timeout` are cloud only ([lifecycle](https://docs.docker.com/sandboxes/lifecycle/)) | n/a | No |
| **Disk full** | Root is 20 GB ([docs](https://docs.docker.com/sandboxes-cli/troubleshooting/#sandbox-runs-out-of-disk-space)). A full disk fails writes inside the guest. **Unconfirmed** that it ever stops the VM. A full *host* disk under the sparse image files could, but that's not documented either. | `sbx df`, guest `df` | No: 18 GB was free |
| **Stalled TCP connections** | `egress.stalledConnectionTimeoutSeconds` (default 30) closes an outbound connection that stalls ([settings](https://docs.docker.com/ai/sandboxes/configuration/settings/)). That breaks a connection, not the VM. | n/a | Could make slow Ollama calls fail. It doesn't kill the VM. |

### Is the host killing the VM? What the evidence says

- **Supports a host-side cause.** The guest recorder showed no memory pressure, plenty of `MemAvailable` and free
  disk. The guest doesn't reboot on panic, and an in-guest OOM kills a process, not the VM.
- **Observed.** In *this* sandbox's guest (same `sailor.15` kernel, `Intel Xeon` vCPUs, up since about
  2026-12-19 14:20 CST), `dmesg` shows sbx's host-memory-pressure signal (`sailor-drop-cac: drop_caches: 3`) six times:
  2026-12-20 02:00, 13:39, 14:57, 15:03, 15:13, and 2026-12-21 06:15:27 CST. Times are converted from guest uptime,
  so allow a few seconds of error. sbx sends this signal when host memory PSI crosses its trigger
  ([#630](https://github.com/docker/sbx-releases/issues/630), [#828](https://github.com/docker/sbx-releases/issues/828);
  the trigger is `some 150000 1000000`, see [PSI](https://docs.kernel.org/accounting/psi.html)).
  - The OD-Characters sandbox's last session record is 2026-12-21 12:15:13Z (06:15:13 CST), 14 s before the
    06:15:27 signal.
  - The MikeWasHere sandbox (`mikewashere-9885d04d`) has its session files dated 13:39 on 2026-12-20, the same minute
    as a signal. Its last record is 13:18:49 CST.
  - **Unconfirmed**: that this sandbox runs on the same host as those two.
- **Against a pure memory story for MikeWasHere.** Its crashes followed CPU saturation. With `--cpus` at the default,
  a guest at load 9 takes every host core, which starves `sandboxd`, the `sbx exec` client, Ollama and the desktop. No
  source shows sbx killing a VM for that. The OOM killer only acts on memory.
- **What would settle it:**
  - a host OOM or oomd kill line naming `docker-docklet` at the crash time;
  - a kmsg panic in `daemon.log`, which points at #977;
  - `guest event stream ended` with no panic, which means PID 1 exited (#920);
  - `auto-stop grace period expired`, which means the session was lost.

## 3. Host-side logs

| What | Linux | Windows |
|---|---|---|
| Daemon log, including the guest console as `target: kmsg` lines ([#977](https://github.com/docker/sbx-releases/issues/977)) | `sbx daemon logs --tail 5000` ([docs](https://docs.docker.com/sandboxes-cli/troubleshooting/#view-daemon-logs)). File: `~/.local/state/sandboxes/sandboxes/sandboxd/daemon.log` (path from a user report, [#444](https://github.com/docker/sbx-releases/issues/444)) | `sbx daemon logs`. File: **Unconfirmed**, probably `%LOCALAPPDATA%\DockerSandboxes\sandboxes\state\sandboxd\daemon.log` (the state folder is from the [docs](https://docs.docker.com/sandboxes-cli/troubleshooting/#removing-all-state) and [#228](https://github.com/docker/sbx-releases/issues/228)) |
| Rotation | `daemon.log` rotates at `daemon.log.maxSizeMB` (50) and keeps `daemon.log.maxBackups` (3) ([settings](https://docs.docker.com/ai/sandboxes/configuration/settings/)). Raise these so a crash from hours ago is still in the log. | same |
| Crash markers | `crashes/crash-*.log`, written when the daemon restarts ([#908](https://github.com/docker/sbx-releases/issues/908)). **Unconfirmed** which folder holds them. | same |
| Support bundle | `sbx diagnose --upload` (daemon logs, checks, system info) ([docs](https://docs.docker.com/sandboxes-cli/troubleshooting/#report-an-issue)) | same |
| Debug logging | `sbx daemon stop`, then start it with `SANDBOXD_LOG_LEVEL=debug` (Docker staff, [#977](https://github.com/docker/sbx-releases/issues/977)) | same |

Commands to run on the Linux host after a crash. Change the times to match the crash:

```bash
sbx version; sbx ls; sbx diagnose
sbx daemon logs --tail 20000 > ~/sbx-daemon-$(date +%F).log
grep -n -E 'kmsg|shim disconnected|dead shim|guest event stream ended|auto-stop|not responding|drop-caches|memory pressure|panic|Oops' ~/sbx-daemon-$(date +%F).log | tail -100
ls -la ~/.local/state/sandboxes/sandboxes/sandboxd/        # find daemon.log.* backups and crashes/

# Host kernel: OOM killer, KVM and hung-task messages
journalctl -k --since "2026-12-21 06:00" --until "2026-12-21 06:30" | grep -i -E 'oom|killed process|out of memory|kvm|docklet|hung_task|blocked for more'
journalctl -k -b -1 | grep -i -E 'oom|killed process'      # the boot before, if the host rebooted
# Userspace OOM daemons
systemctl status systemd-oomd earlyoom 2>/dev/null; journalctl -u systemd-oomd --since today; oomctl 2>/dev/null
# Live state of each VM process
ps -o pid,rss,vsz,pcpu,etime,cmd -C docker-docklet
for p in $(pgrep -x docker-docklet); do echo "$p score=$(cat /proc/$p/oom_score) adj=$(cat /proc/$p/oom_score_adj)"; done
free -h; swapon --show; cat /proc/pressure/memory /proc/pressure/cpu
coredumpctl list docker-docklet 2>/dev/null
```

On Windows: `sbx daemon logs`, the Application and System event logs (`Get-WinEvent -LogName System -MaxEvents 200`),
and `Get-Process docker-docklet`. On Windows the daemon may keep showing a dead VM as running; restart it with
`sbx daemon restart` ([#908](https://github.com/docker/sbx-releases/issues/908)).

## 4. Mitigations, ranked by expected value

1. **Read `daemon.log` and the host kernel log for each crash before changing anything.** It costs minutes and tells
   apart the four causes in section 2. Raise the log retention first:
   `sbx settings set daemon.log.maxSizeMB 200` and `sbx settings set daemon.log.maxBackups 10`
   ([settings](https://docs.docker.com/ai/sandboxes/configuration/settings/)).
2. **Size sandboxes to fit together with Ollama.** Memory is overcommitted, and each sandbox defaults to half of the
   host's RAM ([#736](https://github.com/docker/sbx-releases/issues/736)). Budget like this: host RAM ≥ host OS and
   desktop + Ollama (model weights + KV cache, which grows with `OLLAMA_CONTEXT_LENGTH` and
   `OLLAMA_NUM_PARALLEL`, [Ollama FAQ](https://docs.ollama.com/faq)) + Σ sandbox `--memory`. On a 16 GB host with a
   local model, use something like `--memory 6g` and one busy sandbox at a time. That needs a `--memory` (and
   `--cpus`) option in the wrappers, because no global setting exists. It can only change at creation (#996).
   - Keep Ollama's footprint fixed. The README's `OLLAMA_MAX_LOADED_MODELS=1` and `OLLAMA_NUM_PARALLEL=1` already do
     that.
   - Add host swap or host zram, so pressure slows things down instead of triggering a kill.
   - **Unconfirmed**: whether to protect the VM with `oom_score_adj`. Writing a negative value to `docker-docklet`'s
     `/proc/<pid>/oom_score_adj` ([proc.rst](https://docs.kernel.org/filesystems/proc.html)) needs root, has to be
     redone for every VM process, and moves the kill onto Ollama or the desktop. Docker doesn't document it.
3. **Leave the host some CPU.** Create sandboxes with `--cpus <host threads − 2>`, and run parallel work at or below
   the guest's vCPU count. Use `pytest -n` below the vCPU count rather than `-n auto`; with `-n 2` the suite
   survived. Cap parallel subagents too. **Unconfirmed**: that starving the host *kills* a VM. It plausibly delays
   the `sbx exec` session and the host proxy, and the docs say nothing about it.
4. **Stop losing the VM when a session drops.** A sandbox started with `sbx run -d` keeps running after every session
   ends ([usage](https://docs.docker.com/sandboxes-cli/usage/#keep-a-sandbox-running-in-the-background)). That
   switches it to detached mode for good, so it would be a deliberate wrapper change. It only helps if `daemon.log`
   shows `auto-stop grace period expired` at a crash.
5. **Don't kill the sandbox's PID 1.** Keep `kill`/`pkill` patterns narrow: no `pkill sh`, `killall sleep` or
   `kill -1` as the agent user (#920). The user's CLAUDE.md already warns about `pkill -f` matching its own shell.
6. **Upgrade and follow #977.** It's open, and Docker is still adding diagnostic switches for it
   (`SAILOR_NO_PAGE_REPORTING=1`, `SAILOR_NO_DROP_CACHES=1`, both on the daemon's environment). If kmsg shows oopses
   like those, add the logs to that issue.
7. **Swap or zram inside the guest. Low value here.** The guest recorder showed no memory pressure, and guest swap
   doesn't stop a host-side kill. If a workload does run out of memory in the guest: the kernel has `CONFIG_ZRAM=y`
   and `/sys/block/zram0` exists (observed), but `/dev/zram0` doesn't, and the agent user isn't root. A root recipe
   such as `sbx exec -u root <sandbox> sh -c 'echo 4G > /sys/block/zram0/disksize; mknod /dev/zram0 b 252 0; mkswap
   /dev/zram0; swapon /dev/zram0'` ([zram docs](https://docs.kernel.org/admin-guide/blockdev/zram.html)) is
   **untested**. It would have to be redone after every VM start. A swapfile on `/var/lib/docker` is the other route
   ([#447](https://github.com/docker/sbx-releases/issues/447)).

### Getting the guest's kernel log out

- **It's already on the host.** The guest console (`console=hvc0`, observed) goes into `daemon.log` as `target: kmsg`
  lines ([#977](https://github.com/docker/sbx-releases/issues/977)). That's the first place to look.
- **To the workspace.** `dmesg` needs root (`kernel.dmesg_restrict = 1`; `sudo -n dmesg` works, observed). Run
  `sudo dmesg -w --time-format iso >> /path/in/workspace/guest-kmsg.log &`. A guest panic stops guest writes, so the
  host copy is better.
- **pstore/ramoops and netconsole aren't available.** `CONFIG_PSTORE` and `CONFIG_NETCONSOLE` are not set (observed).
  ramoops would also need RAM that survives a restart ([ramoops](https://docs.kernel.org/admin-guide/ramoops.html)),
  and a new VM process starts with fresh memory. Netconsole sends UDP, which sandboxes block by default
  ([isolation](https://docs.docker.com/sandboxes/security/isolation/)).

## What to check next on the host

- [ ] `sbx version` on the Linux host. Is it the 0.55.x behind the `sailor.15` guest?
- [ ] The host's CPU threads, RAM, swap, and how many sandboxes run at once.
- [ ] `daemon.log` and its backups around each crash: MikeWasHere (3+ times) and OD-Characters (about 2026-12-21
  06:15 CST). Which of `kmsg` oops, `guest event stream ended`, `auto-stop grace period expired`,
  `shim disconnected` and `host memory pressure: signalled guest drop-caches` appears?
- [ ] `journalctl -k` at those times: an `Out of memory: Killed process … docker-docklet` or `ollama` line?
- [ ] `systemctl status systemd-oomd earlyoom`. Is either one running, and did it act?
- [ ] Ollama's RSS while serving (`ps -o rss -C ollama`), and whether it runs on the GPU or the CPU.
- [ ] Each running VM's `docker-docklet` RSS against the host's free memory, during a heavy run.
- [ ] Windows host: same checks with `sbx daemon logs` and `Get-Process docker-docklet`.

## Open questions

- Is the `main process exited, status N` line (#920) in a release yet?
- Does a vsock or guest-agent heartbeat ever make sbx stop or restart a VM, or does it only set
  `running (not responding)`?
- Exactly where are `daemon.log` and `crashes/` on Windows?
- Can `swapon` succeed inside the sandbox (capabilities, `/dev` nodes), and does sbx keep it across a restart?
- Does Linux Mint enable systemd-oomd by default, and does it cover the user slice where `sandboxd` runs?
- Does saturating the host CPU ever make sbx time out and stop a VM? Nothing found says so.
- Is #977 Intel-specific or AMD-specific? It was reported on AMD Zen 3 with VMware alongside; our guest shows an Intel
  Xeon.
