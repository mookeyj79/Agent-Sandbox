# Runs a coding agent inside a throwaway Docker Sandbox (sbx) instead of directly on Windows.
#
# Install: add this line to your PowerShell profile (open it with `notepad $PROFILE`):
#     . C:\path\to\Agent-Sandbox\agent-sandbox.ps1
#
# Usage: agent-sandbox --agent <id> [args...]   runs agent <id> (any in the table below), passing
#        every later argument to it unchanged. Nothing may come before --agent: that place is
#        kept for wrapper flags.
#   agent-sandbox --allow-all-network [sandbox]   approves the blocked network requests waiting
#                                      now, in every sandbox or only that one; later ones still ask
#   <id> [args...]                     the same, for each chosen agent: the ids in
#                                      $env:AGENT_SANDBOX_AGENTS (comma-separated; unset means claude)
#   So with Claude chosen, cd into a project and run `claude`, `claude --resume`, `claude "fix the bug"`, ...
#   - Every run gets a fresh sandbox that is deleted when the agent exits.
#   - Session history is saved on the host and restored into the next sandbox, so --resume works.
#   - Several windows (same or different folders) each get their own sandbox.
#
# Defaults: $env:AGENT_SANDBOX_CLAUDE_MODEL, $env:AGENT_SANDBOX_CLAUDE_EFFORT and
# $env:AGENT_SANDBOX_CLAUDE_PERMISSION_MODE override the ones in sandbox/setup.sh; set one to
# 'unset' to keep the sandbox's own setting.
#   $env:AGENT_SANDBOX_OPENCODE_CLAUDE_SUBSCRIPTION = '1'   OpenCode uses your Claude subscription
#                                    through claude-agent (docs/opencode.md: "Claude subscription"),
#                                    and there is one more command, if it's set before this file loads:
#   opencode-claude-login [sandbox]    logs Claude in, in the OpenCode sandbox that's running
#
# opencode-remote-control [sandbox] [--address <ip>]   open the running OpenCode session on another
#                                  device; --stop ends it (docs/opencode.md: "Remote control")
#
# Earlier sessions from every project are mounted read-only so the agent can look things up in them.
#   $env:AGENT_SANDBOX_SHARE_HISTORY    = '0'        # keep them out (this folder's own sessions are still restored)
#
# $env:AGENT_SANDBOX_OPENCODE_PERMISSION_MODE: 'auto' (default) has a model judge each of
# OpenCode's actions (allow, ask or deny); 'allow' or 'unset' keeps the sandbox's allow-all.
#
# $env:AGENT_SANDBOX_OPENCODE_MODEL = '<provider>/<model>' is OpenCode's default model; not set,
# setup picks one that works (docs/opencode.md: "Model and providers"); 'unset' keeps OpenCode's own.
#
# $env:AGENT_SANDBOX_OLLAMA = '<host>:<port>' gives OpenCode an ollama provider for that Ollama
# server (localhost reaches this machine). sandbox/setup.sh warns and skips it when the server is down.
# Not set, setup detects a server at this machine's localhost:11434, silently when there's none;
# 'unset' turns Ollama off. $env:AGENT_SANDBOX_OLLAMA_CONTEXT = '<tokens>' tells OpenCode the
# server's OLLAMA_CONTEXT_LENGTH, which Ollama doesn't report.
#
# Each new sandbox gets $env:AGENT_SANDBOX_CPUS CPUs (default 4, at most the host's) and
# $env:AGENT_SANDBOX_MEMORY memory (default 4g); 'unset' leaves that one to sbx.
#
# Escape hatches:
#   <id>-local ...                  run the agent on the host (an error if it isn't installed there)
#   claude.exe ...                  the same, without the wrapper
#   $env:AGENT_SANDBOX_NO_SANDBOX = '1'   make `<id>` use the host for this shell session
#
# Self-update: once a day, the first command fast-forwards this clone when it's on its remote's
# default branch with no local changes or commits. However this file changed since the shell
# loaded it (that update, one in another window, a git pull), a command reruns on the new version.
#   $env:AGENT_SANDBOX_NO_UPDATE = '1'   turn it off

$script:AgentSandboxDir   = $PSScriptRoot
$script:AgentSandboxLoaded = (Get-FileHash -LiteralPath $PSCommandPath).Hash   # the version this shell runs
# The history store: one folder per agent and project, history\<agent>\<key>.
$script:AgentSandboxStore = Join-Path $env:LOCALAPPDATA 'agent-sandbox' | Join-Path -ChildPath 'history'

# ---- Messages and the log -------------------------------------------------------------------
# Every line starts with a marker: [*] progress, [!] worth knowing, [X] failed, [D] detail, which
# is on screen only with $env:AGENT_SANDBOX_DEBUG = '1' (a flag would be the agent's). Only the
# marker has a color, one of the terminal's own sixteen; with NO_COLOR there is none. All of it,
# and what the commands behind it print, goes to %LOCALAPPDATA%\agent-sandbox\launch.log
# (docs/adr/0006).
$script:AgentSandboxLog    = $env:_AGENT_SANDBOX_LOG   # install.ps1 passes its own on
$script:AgentSandboxLogMax = 5MB
$script:AgentSandboxLine   = $false                    # a line on screen waits for its result
$script:AgentSandboxColors = @{ '*' = 'Green'; '!' = 'Yellow'; 'X' = 'Red'; '?' = 'Magenta'; 'D' = 'Cyan' }

function Write-AgentSandboxLog {
    param([string]$Text)
    if (-not $script:AgentSandboxLog) { return }
    try { [IO.File]::AppendAllText($script:AgentSandboxLog, "$Text$([Environment]::NewLine)") } catch { $null = $_ }
}

function Open-AgentSandboxLog {
    # Start this run's part of launch.log, under a header with the wrapper's commit, so a stale
    # checkout shows. At 5 MB the log becomes launch.log.1; .1 to .5 are kept. Windows can share it.
    param([string]$What)
    $dir = Join-Path $env:LOCALAPPDATA 'agent-sandbox'
    $log = Join-Path $dir 'launch.log'
    $script:AgentSandboxLog = $null
    try {
        New-Item -ItemType Directory -Force -Path $dir -ErrorAction Stop | Out-Null
        if ((Test-Path $log) -and (Get-Item $log).Length -ge $script:AgentSandboxLogMax) {
            foreach ($n in 4, 3, 2, 1) {
                if (Test-Path "$log.$n") { Move-Item "$log.$n" "$log.$($n + 1)" -Force -ErrorAction SilentlyContinue }
            }
            Move-Item $log "$log.1" -Force -ErrorAction SilentlyContinue
        }
        [IO.File]::AppendAllText($log, '')
        $script:AgentSandboxLog = $log
    } catch { return }
    $rev = $null
    if (Get-Command git -CommandType Application -ErrorAction SilentlyContinue) {
        $rev = & git -C $script:AgentSandboxDir rev-parse --short HEAD 2>$null
    }
    if (-not $rev) { $rev = 'unknown' }
    Write-AgentSandboxLog ''
    Write-AgentSandboxLog "=== $(Get-Date -Format 'yyyy-MM-dd HH:mm:ss') agent-sandbox ($rev): $What ==="
}

function Write-AgentSandboxMarker {
    param([string]$Sign)
    if ($env:NO_COLOR) { Write-Host "[$Sign]" -NoNewline }
    else { Write-Host "[$Sign]" -NoNewline -ForegroundColor $script:AgentSandboxColors[$Sign] }
}

function Write-AgentSandboxMessage {
    param([string]$Sign, [string]$Text)
    if ($Sign -eq 'D' -and $env:AGENT_SANDBOX_DEBUG -ne '1') { Write-AgentSandboxLog "[D] $Text"; return }
    Write-AgentSandboxLog "[$Sign] $Text"
    if ($script:AgentSandboxLine) { Write-Host "`r$(' ' * 30)`r" -NoNewline }
    $script:AgentSandboxLine = $false
    Write-AgentSandboxMarker $Sign
    Write-Host " $Text"
}

function Write-AgentSandboxOutput {
    # What a command printed, for the log. With -Failed, after the [X] or [!] line of one that
    # failed, its last 10 lines go on screen too.
    param([object[]]$Lines, [switch]$Failed)
    $text = @($Lines | ForEach-Object { "$_" -split "`r?`n" } | Where-Object { "$_".Trim() } | ForEach-Object { "    $_" })
    if ($text) { Write-AgentSandboxLog ($text -join [Environment]::NewLine) }
    if ($Failed) {
        $text | Select-Object -Last 10 | ForEach-Object { Write-Host $_ }
        if ($script:AgentSandboxLog) { Write-Host "    Log: $($script:AgentSandboxLog)" }
    }
    elseif ($env:AGENT_SANDBOX_DEBUG -eq '1') { $text | ForEach-Object { Write-Host $_ } }
}

function Test-AgentSandboxSignedOut {
    # Whether `sbx create`'s output says the Docker sign-in is missing or has expired, which no other
    # way of creating the sandbox gets past; says how to sign in again. It isn't done here: signing
    # out stops sbx's daemon, and other windows' sandboxes with it.
    param([string]$Agent, [object[]]$Lines)
    if (($Lines | Out-String) -notmatch 'not signed in to Docker') { return $false }
    Write-AgentSandboxMessage 'X' "Your Docker sign-in is missing or has expired. Run sbx logout, then sbx login, and start $Agent again. sbx login alone can say you're signed in when you aren't. Signing out stops any sandboxes that are open."
    Write-AgentSandboxOutput $Lines
    return $true
}

# Skill-sync markers. Tests set the variable, as $HOME can't be moved for a PowerShell they start.
$script:AgentSandboxStateDir      = if ($env:_AGENT_SANDBOX_STATE_DIR) { $env:_AGENT_SANDBOX_STATE_DIR } else { $HOME }
$script:AgentSandboxSkillTimeoutSec = 120
$script:AgentSandboxUpdateTimeoutSec = 15
# Our own skills (github.com/mookeyj79/Skills), installed whole. Reinstalled with --force once a
# day, because `sbx skills update` never installs a skill added to a repo since.
$script:AgentSandboxOwnSkills = 'mookeyj79/Skills'
# Other skill repos every sandbox gets in full. Each is installed once; after that the daily
# `sbx skills update` keeps it current.
$script:AgentSandboxSkillRepos = @('mattpocock/skills')

# The agent table: every agent the wrapper can run, by sbx agent id, in table order. Host: its
# host binaries (alternatives split by '|', the first installed one wins; one may carry
# arguments, as 'docker agent'). Defines: whether it gets a plain `<id>` command (no for IDE
# launchers). Skills: kit (sbx mounts them) or copy (prepare copies them in). Settings: the user
# settings passed to sandbox/setup.sh. tests/agents.tsv holds the same table, which the bash
# wrapper must match too.
$script:AgentSandboxAgents = [ordered]@{
    claude = @{ Host = 'claude'; Defines = $true; Skills = 'kit'
                Settings = @('AGENT_SANDBOX_CLAUDE_MODEL', 'AGENT_SANDBOX_CLAUDE_EFFORT', 'AGENT_SANDBOX_CLAUDE_PERMISSION_MODE') }
    opencode = @{ Host = 'opencode'; Defines = $true; Skills = 'kit'
                  Settings = @('AGENT_SANDBOX_OPENCODE_PERMISSION_MODE', 'AGENT_SANDBOX_OLLAMA', 'AGENT_SANDBOX_OLLAMA_CONTEXT',
                               'AGENT_SANDBOX_OPENCODE_CLAUDE_SUBSCRIPTION', 'AGENT_SANDBOX_OPENCODE_MODEL') }
    codex    = @{ Host = 'codex';    Defines = $true; Skills = 'kit'; Settings = @('AGENT_SANDBOX_OLLAMA') }
    copilot  = @{ Host = 'copilot';  Defines = $true; Skills = 'kit'; Settings = @('AGENT_SANDBOX_OLLAMA') }
    cursor   = @{ Host = 'cursor-agent|agent'; Defines = $false; Skills = 'kit'; Settings = @() }
    devin    = @{ Host = 'devin';    Defines = $true; Skills = 'kit'; Settings = @() }
    'docker-agent' = @{ Host = 'docker-agent|docker agent'; Defines = $true; Skills = 'copy'; Settings = @('AGENT_SANDBOX_OLLAMA') }
    droid    = @{ Host = 'droid';    Defines = $true; Skills = 'kit'; Settings = @() }
    kiro     = @{ Host = 'kiro-cli'; Defines = $false; Skills = 'copy'; Settings = @() }
}

function Sync-AgentSandboxSkill {
    # Skill sync: make sure our own skills, and every repo in $script:AgentSandboxSkillRepos, are
    # installed in sbx, and refresh installed skills at most once a day. Never stops the agent
    # from starting: a failed or stuck install prints how to retry, and the next run tries again.
    # The record can outlive the skills (sbx reinstalled, its state deleted): when sbx says it has
    # none at all, forget the record and install them again. One skill removed by hand stays removed.
    # State in $script:AgentSandboxStateDir: .agent-sandbox-skills-added (installed skill repos,
    # one per line) and .agent-sandbox-skills-updated (time of the last refresh).
    $added = Join-Path $script:AgentSandboxStateDir '.agent-sandbox-skills-added'
    $stamp = Join-Path $script:AgentSandboxStateDir '.agent-sandbox-skills-updated'
    $sbx   = (Get-Command sbx -CommandType Application | Select-Object -First 1).Source
    $own   = $script:AgentSandboxOwnSkills

    $have = @(if (Test-Path $added) { Get-Content $added })
    if ($have) {
        $list = @($null | & $sbx skills ls 2>$null) -join "`n"
        if ($list -cmatch 'No skills found in ') {
            Remove-Item $added -Force
            $have = @()
        }
    }
    if ($have -notcontains $own) {
        # --force: copies installed from this repo, where these skills used to live, have to be
        # replaced, or `sbx skills update` keeps looking for them here.
        Add-AgentSandboxSkill $sbx $added $own @($own, '--force')
        # Those copies were recorded by bare name. Forget them once they're replaced.
        $now = @(if (Test-Path $added) { Get-Content $added })
        if ($now -contains $own) { Set-Content -Path $added -Value @($now -match '/') }
    }
    foreach ($src in $script:AgentSandboxSkillRepos) {
        if ($have -notcontains $src) { Add-AgentSandboxSkill $sbx $added $src @($src) }
    }

    if (-not (Test-Path $stamp) -or (Get-Item $stamp -Force).LastWriteTime -lt (Get-Date).AddHours(-24)) {
        Set-Content -Path $stamp -Value (Get-Date -Format o)
        # One after the other, in one hidden cmd: both write to sbx's skills store.
        Start-Process $env:ComSpec -WindowStyle Hidden -ArgumentList (
            "/d /s /c `"`"$sbx`" skills add $own --force --no-input & `"$sbx`" skills update`"")
    }
}

# Image cleanup: see Invoke-AgentSandboxImagePrune. Days an agent's images outlive its last start.
$script:AgentSandboxImageDays = 7

function Get-AgentSandboxDataDir { Join-Path $env:LOCALAPPDATA 'agent-sandbox' }

function Write-AgentSandboxStarted {
    # Record the agent's start, time of the file: <data>\agent-sandbox\started\<agent>.
    param([string]$Agent)
    $dir = Join-Path (Get-AgentSandboxDataDir) 'started'
    New-Item -ItemType Directory -Force -Path $dir | Out-Null
    Set-Content -Path (Join-Path $dir $Agent) -Value $null
}

function Invoke-AgentSandboxImagePrune {
    # Image cleanup: sbx keeps every image it has pulled, and never deletes one, so a new
    # sbx/claude image every few days adds up to tens of GB (docs/sbx-cli.md). At every start,
    # remove each image no sandbox uses, running or stopped, unless it is the newest image of an
    # agent started in the last $script:AgentSandboxImageDays days: that agent's kit (sbx/<agent>)
    # and template (agent-sandbox-<agent>) stay, so its next start pulls and builds nothing. An
    # agent not started for that long loses both, and its template is forgotten, so its next start
    # goes the normal way. Called just after this window's sandbox is created, so the image it runs
    # on is in use and kept. Starts at the same time don't get in each other's way: each start
    # records its agent before creating its sandbox (Write-AgentSandboxStarted), and one cleanup runs
    # at a time (a lock older than 10 minutes is from one that died); a start that finds the lock
    # taken skips it. State in <data>\agent-sandbox, shared with the bash wrapper: started\<agent>
    # (time of the agent's last start), images.lock.
    $dir = Get-AgentSandboxDataDir
    $startedDir = Join-Path $dir 'started'
    New-Item -ItemType Directory -Force -Path $startedDir | Out-Null
    # The lock is a file made only if it doesn't exist (CreateNew), as the bash wrapper's.
    $lock = Join-Path $dir 'images.lock'
    if ((Test-Path $lock) -and (Get-Item $lock -Force).LastWriteTime -lt (Get-Date).AddMinutes(-10)) {
        Remove-Item $lock -Force -ErrorAction SilentlyContinue
    }
    try { [IO.File]::Open($lock, [IO.FileMode]::CreateNew).Dispose() } catch { return }
    try {
        $since = (Get-Date).AddDays(-$script:AgentSandboxImageDays)
        $recent = @(Get-ChildItem -File -Force $startedDir | Where-Object { $_.LastWriteTime -gt $since } | ForEach-Object Name)
        $df = @(& sbx df --verbose 2>$null)
        if (-not ($df -match 'Images space usage')) { return }
        $ids = @(Get-AgentSandboxUnusedImage $df $recent)
        if ($ids) {
            Write-AgentSandboxMessage 'D' "Removing $($ids.Count) unused sandbox images"
            foreach ($id in $ids) {
                & sbx template rm --force --no-input $id *> $null
                if ($LASTEXITCODE -ne 0) {
                    Write-AgentSandboxMessage '!' "Couldn't remove image $id. To try now: sbx template rm $id"
                }
            }
        }
        # A template whose agent isn't recent was just removed, or soon will be.
        $tdir = Join-Path $dir 'templates'
        if (Test-Path $tdir) {
            foreach ($f in @(Get-ChildItem -File -Force $tdir | Where-Object { $_.Name -notmatch '\.' })) {
                if ($recent -cnotcontains $f.Name) { Remove-Item $f.FullName -Force -ErrorAction SilentlyContinue }
            }
        }
    }
    finally {
        Remove-Item $lock -Force -ErrorAction SilentlyContinue
        $global:LASTEXITCODE = 0
    }
}

function Get-AgentSandboxImageAge {
    # Seconds in a CREATED age of `sbx df --verbose`, such as 3h or 2w; 0 (new) if unreadable.
    param([string]$Created)
    if ($Created -notmatch '^([0-9]+)(s|m|h|d|w|mo|y)$') { return [long]0 }
    $unit = @{ s = 1; m = 60; h = 3600; d = 86400; w = 604800; mo = 2592000; y = 31536000 }[$Matches[2]]
    [long]$Matches[1] * $unit
}

function Get-AgentSandboxUnusedImage {
    # Image IDs to remove, from $Df, the lines of `sbx df --verbose`, whose Images table is
    # REPOSITORY TAG IMAGE-ID CREATED SIZE SHARED-SIZE UNIQUE-SIZE CONTAINERS. $Recent holds the
    # agents started recently. One image can show on several rows (a tag and an untagged one, as
    # sandbox-kit-assembled and the kit's sbx/<agent>); it's in use if any of them has containers.
    # A repository belongs to an agent by its last part: <agent> (the kit) or
    # agent-sandbox-<agent> (its template); sandbox-kit-assembled, which every kit shares, belongs
    # to none. An image is kept if in use, or if it is the newest by CREATED in a repository of a
    # recent agent. Read the way the bash wrapper reads it.
    param([object[]]$Df, [string[]]$Recent)
    $on = $false
    $used = @{}
    $age = @{}
    $repos = @{}
    $order = [Collections.Generic.List[string]]::new()
    foreach ($line in @($Df)) {
        if ($line -match 'Images space usage') { $on = $true; continue }
        if ($line -match 'space usage') { $on = $false; continue }
        $f = -split $line
        if (-not $on -or $f.Count -lt 8 -or $f[2] -notmatch '^[0-9a-f]+$' -or $f[-1] -notmatch '^[0-9]+$') { continue }
        $id = $f[2]
        if (-not $age.ContainsKey($id)) { $order.Add($id); $age[$id] = Get-AgentSandboxImageAge $f[3]; $repos[$id] = @() }
        if ([int]$f[-1] -gt 0) { $used[$id] = $true }
        $agent = ($f[0] -split '/')[-1] -creplace '^agent-sandbox-', ''
        if ($f[0] -notmatch 'sandbox-kit-assembled$' -and @($Recent) -ccontains $agent) { $repos[$id] += $f[0] }
    }
    $newest = @{}
    foreach ($id in $order) {
        foreach ($r in $repos[$id]) {
            if (-not $newest.ContainsKey($r) -or $age[$id] -lt $newest[$r]) { $newest[$r] = $age[$id] }
        }
    }
    foreach ($id in $order) {
        if ($used.ContainsKey($id)) { continue }
        if (-not @($repos[$id] | Where-Object { $age[$id] -eq $newest[$_] })) { $id }
    }
}

function Add-AgentSandboxSkill {
    # One `sbx skills add`, recorded in the added file if it worked. $What is the name recorded
    # and reported; $SbxArgs go after `sbx skills add`.
    # Empty stdin and a time limit, so a stuck install can't keep the agent from starting.
    # Runs with --no-input. If the skill is already installed (say, by an earlier manual
    # `sbx skills add`), sbx would ask before overwriting it; --no-input makes it fail with
    # "prompts are disabled by --no-input" instead. That's the only question it asks, so the
    # skill is there and counts as installed.
    param([string]$Sbx, [string]$Added, [string]$What, [string[]]$SbxArgs)
    $in  = New-TemporaryFile
    $log = New-TemporaryFile
    $err = New-TemporaryFile
    try {
        $p = Start-Process $Sbx -ArgumentList (@('skills', 'add') + $SbxArgs + '--no-input') -NoNewWindow -PassThru `
            -RedirectStandardInput $in -RedirectStandardOutput $log -RedirectStandardError $err
        $null = $p.Handle   # without this, ExitCode can come back empty
        if (-not $p.WaitForExit($script:AgentSandboxSkillTimeoutSec * 1000)) {
            # Whole tree: sbx (or a .cmd shim) may have started children that hold the logs open.
            try { $p.Kill($true) } catch { $p | Stop-Process -Force -ErrorAction SilentlyContinue }
            $null = $p.WaitForExit(5000)
            Write-AgentSandboxMessage '!' "Installing skill $What took over $($script:AgentSandboxSkillTimeoutSec)s, skipped."
            $timedOut = $true
        } else {
            $timedOut = $false
        }
        $out = (Get-Content $log, $err -Raw -ErrorAction SilentlyContinue) -join ''
        if (-not $timedOut -and ($p.ExitCode -eq 0 -or $out -match 'prompts are disabled by --no-input')) {
            Add-Content -Path $Added -Value $What
        } else {
            Write-AgentSandboxMessage '!' "Couldn't install skill $What, will retry next run. To try now: sbx skills add $($SbxArgs -join ' ')"
            Write-AgentSandboxOutput @($out) -Failed
        }
    } finally {
        Remove-Item $in, $log, $err -ErrorAction SilentlyContinue
    }
}

function Invoke-AgentSandboxSelfUpdate {
    # Self-update: fast-forward the clone to its remote's default branch, at most once a day, when
    # it's on that branch with no local changes or commits (untracked files don't count). With
    # local changes or commits it says how to update by hand; on another branch, or outside a
    # clone with an origin/HEAD, it does nothing. A failed or stuck fetch warns, and this run keeps
    # its version. Returns $true only when the clone moved.
    # State in $script:AgentSandboxStateDir: .agent-sandbox-updated (time of the last check).
    # $env:AGENT_SANDBOX_NO_UPDATE = '1' turns it off. -Now checks even when it already did today.
    # Sets $script:AgentSandboxUpdateFailed to whether it couldn't check or take an update.
    param([string]$Dir, [switch]$Now)
    $script:AgentSandboxUpdateFailed = $false
    if ($env:AGENT_SANDBOX_NO_UPDATE -eq '1') { return $false }
    $stamp = Join-Path $script:AgentSandboxStateDir '.agent-sandbox-updated'
    if (-not $Now -and (Test-Path $stamp) -and (Get-Item $stamp -Force).LastWriteTime -gt (Get-Date).AddHours(-24)) { return $false }
    $git = Get-Command git -CommandType Application -ErrorAction SilentlyContinue | Select-Object -First 1
    if (-not $git -or -not (Test-Path -LiteralPath $Dir -PathType Container)) { return $false }
    # The clone itself, not some repo that happens to hold the folder.
    $top = & $git -C $Dir rev-parse --show-toplevel 2>$null
    if ($LASTEXITCODE -ne 0 -or -not $top) { return $false }
    $here = (Resolve-Path -LiteralPath $Dir).ProviderPath.TrimEnd('\', '/')
    $there = (Resolve-Path -LiteralPath $top).ProviderPath.TrimEnd('\', '/')
    if ($here -ne $there) { return $false }
    # The remote's default branch, as `git clone` recorded it.
    $upstream = & $git -C $Dir symbolic-ref --quiet --short refs/remotes/origin/HEAD 2>$null
    if ($LASTEXITCODE -ne 0 -or -not $upstream) { return $false }
    $branch = & $git -C $Dir symbolic-ref --quiet --short HEAD 2>$null
    if ($LASTEXITCODE -ne 0 -or $branch -ne ($upstream -replace '^origin/', '')) { return $false }

    # Before the fetch, so a network that's down costs one timeout a day, not one a run.
    Set-Content -Path $stamp -Value (Get-Date -Format o)
    Open-AgentSandboxLog 'self-update'
    $limit = $script:AgentSandboxUpdateTimeoutSec
    $in  = New-TemporaryFile
    $log = New-TemporaryFile
    $err = New-TemporaryFile
    $prompt = $env:GIT_TERMINAL_PROMPT
    $fetched = $false
    try {
        $env:GIT_TERMINAL_PROMPT = '0'
        $p = Start-Process $git.Source -ArgumentList '-C', "`"$Dir`"", 'fetch', '--quiet', 'origin' -NoNewWindow -PassThru `
            -RedirectStandardInput $in -RedirectStandardOutput $log -RedirectStandardError $err
        $null = $p.Handle   # without this, ExitCode can come back empty
        if ($p.WaitForExit($limit * 1000)) {
            $fetched = $p.ExitCode -eq 0
        } else {
            try { $p.Kill($true) } catch { $p | Stop-Process -Force -ErrorAction SilentlyContinue }
            $null = $p.WaitForExit(5000)
        }
    } finally {
        $env:GIT_TERMINAL_PROMPT = $prompt
        Remove-Item $in, $log, $err -ErrorAction SilentlyContinue
    }
    if (-not $fetched) {
        $script:AgentSandboxUpdateFailed = $true
        Write-AgentSandboxMessage '!' "Couldn't check for updates to $Dir (git fetch failed or took over ${limit}s), so this run keeps the version you have; it checks again tomorrow. To update now: git -C '$Dir' pull --ff-only"
        return $false
    }
    $n = [int](& $git -C $Dir rev-list --count "HEAD..$upstream" 2>$null)
    if ($LASTEXITCODE -ne 0 -or $n -le 0) { return $false }
    $ahead = [int](& $git -C $Dir rev-list --count "$upstream..HEAD" 2>$null)
    & $git -C $Dir diff --quiet HEAD -- 2>$null
    if ($ahead -gt 0 -or $LASTEXITCODE -ne 0) {
        $script:AgentSandboxUpdateFailed = $true
        Write-AgentSandboxMessage '!' "Updates available, but $Dir has local changes or commits, so it was left as it is. To update when ready: git -C '$Dir' pull"
        return $false
    }
    $old = & $git -C $Dir rev-parse --short HEAD
    & $git -C $Dir merge --ff-only --quiet $upstream *> $null
    if ($LASTEXITCODE -ne 0) {
        $script:AgentSandboxUpdateFailed = $true
        Write-AgentSandboxMessage '!' "Updates available, but couldn't fast-forward $Dir, so it was left as it is. To update by hand: git -C '$Dir' pull --ff-only"
        return $false
    }
    $new = & $git -C $Dir rev-parse --short HEAD
    $commits = if ($n -eq 1) { '1 commit' } else { "$n commits" }
    Write-AgentSandboxMessage '*' "Updated Agent-Sandbox $old -> $new ($commits)"
    return $true
}

function Invoke-AgentSandboxUpdateModule {
    # What the update module that install.ps1 writes for Nowhere's update-system runs: self-update
    # this clone now. Returns the module's exit code: 0 updated, 100 nothing to update, 1 failed.
    if (Invoke-AgentSandboxSelfUpdate $script:AgentSandboxDir -Now) { return 0 }
    if ($script:AgentSandboxUpdateFailed) { return 1 }
    100
}

function Get-AgentSandboxWrapperFile { Join-Path $script:AgentSandboxDir 'agent-sandbox.ps1' }

function Test-AgentSandboxChanged {
    # Self-update this clone, then say whether the wrapper on disk isn't the one this shell loaded.
    $null = Invoke-AgentSandboxSelfUpdate $script:AgentSandboxDir
    $now = (Get-FileHash -LiteralPath (Get-AgentSandboxWrapperFile) -ErrorAction SilentlyContinue).Hash
    if (-not $now -or $now -eq $script:AgentSandboxLoaded) { return $false }
    $script:AgentSandboxLoaded = $now   # now, so a file that can't be loaded isn't tried forever
    return $true
}

function Publish-AgentSandboxReload {
    # When the wrapper changed, the command that found it dot-sources the new wrapper into its own scope
    # and reruns from there, so the whole command runs on the new version: going on with the old
    # functions would copy the new sandbox/ into sandboxes the old wrapper prepares. A function
    # can't dot-source into its caller's scope (InvokeScript doesn't either), so when the shell
    # loaded the wrapper globally, as a profile does, this copies the new functions, which it sees
    # through that caller's scope, to global, and later commands in this shell run them too.
    $file = Get-AgentSandboxWrapperFile
    if (-not (Test-Path function:global:agent-sandbox)) { return }
    foreach ($f in @(Get-ChildItem function: | Where-Object { $_.ScriptBlock.File -eq $file })) {
        Set-Item "function:global:$($f.Name)" $f.ScriptBlock
    }
}

# ---- History store ------------------------------------------------------------------------
# Session history lives on the host, one folder per agent and project, so --resume works across
# throwaway sandboxes. Callers only need: Get-AgentSandboxProjectKey, Get-AgentSandboxNewName,
# Initialize-AgentSandbox, Close-AgentSandbox (and Move-AgentSandboxLegacyHistory). The
# sandbox name carries the agent and project key, so a leftover sandbox can be traced to its
# folder.

function Get-AgentSandboxProjectKey {
    # Project key for a folder: <leaf>-<hash>, with no agent in it. Must match the bash wrapper
    # exactly, since Git Bash and PowerShell share the history store (see tests/project-keys.tsv).
    param([string]$Path, [switch]$Legacy)
    $norm = ($Path -replace '/', '\').TrimEnd('\')
    # Lowercase A-Z only, as Git Bash's `tr` does. Before this matched, PowerShell lowercased
    # every letter (-Legacy), so a path with non-ASCII capitals got a different key.
    $norm = if ($Legacy) { $norm.ToLowerInvariant() }
            else { [regex]::Replace($norm, '[A-Z]', { param($m) $m.Value.ToLowerInvariant() }) }
    $sha  = [System.Security.Cryptography.SHA256]::Create().ComputeHash([System.Text.Encoding]::UTF8.GetBytes($norm))
    $hash = (-join ($sha[0..3] | ForEach-Object { '{0:x2}' -f $_ }))
    $leaf = $norm.Substring($norm.LastIndexOfAny([char[]]'\/') + 1) -replace '[^a-z0-9-]+', '-'
    $leaf = $leaf.Trim('-')
    if ($leaf.Length -gt 24) { $leaf = $leaf.Substring(0, 24).TrimEnd('-') }
    if (-not $leaf) { $leaf = 'root' }
    "$leaf-$hash"
}

function Move-AgentSandboxLegacyHistory {
    # One-time move of a project's history saved under its -Legacy key (see
    # Get-AgentSandboxProjectKey), so --resume still finds it. Only when the new folder doesn't
    # exist yet; otherwise both are left alone.
    param([string]$Path)
    $claude = Join-Path $script:AgentSandboxStore 'claude'
    $new = Join-Path $claude (Get-AgentSandboxProjectKey $Path)
    $old = Join-Path $claude (Get-AgentSandboxProjectKey $Path -Legacy)
    if ($old -ne $new -and (Test-Path $old) -and -not (Test-Path $new)) {
        Move-Item $old $new -ErrorAction SilentlyContinue
    }
}

# The VM size flags for `sbx create`. Left to sbx, a sandbox gets every host CPU and half the
# host's RAM, so a few busy sandboxes and a local model can run the host out of memory, and its
# OOM killer takes a whole VM (docs/research/sbx-vm-resilience.md).
# $env:AGENT_SANDBOX_CPUS (default 4, at most the host's CPUs) and $env:AGENT_SANDBOX_MEMORY
# (default 4g); 'unset' leaves that one to sbx.
function Get-AgentSandboxSizeFlag {
    param([switch]$Quiet)
    $flags = @()
    $cpus = if ($null -ne $env:AGENT_SANDBOX_CPUS) { $env:AGENT_SANDBOX_CPUS } else { '4' }
    $mem = if ($null -ne $env:AGENT_SANDBOX_MEMORY) { $env:AGENT_SANDBOX_MEMORY } else { '4g' }
    if ($cpus -ne 'unset') {
        if ($cpus -match '^[1-9][0-9]*$') {
            $n = [int]$cpus
            if ($n -gt [Environment]::ProcessorCount) { $n = [Environment]::ProcessorCount }
            $flags += '--cpus', "$n"
        }
        elseif (-not $Quiet) {
            Write-AgentSandboxMessage '!' "AGENT_SANDBOX_CPUS=$cpus isn't a whole number of CPUs, so sbx picks the sandbox's CPUs"
        }
    }
    if ($mem -ne 'unset') {
        if ($mem -match '^[1-9][0-9]*[mMgG]$') { $flags += '--memory', $mem }
        elseif (-not $Quiet) {
            Write-AgentSandboxMessage '!' "AGENT_SANDBOX_MEMORY=$mem isn't a size like 4g or 6144m, so sbx picks the sandbox's memory"
        }
    }
    return ,$flags
}

function Get-AgentSandboxHere {
    # The project folder as its key is built from: on Linux and macOS with symlinks resolved, as
    # the bash wrapper's `pwd -P`, so a folder reached by two paths has one key and one history.
    $path = (Get-Location).ProviderPath
    if ($PSVersionTable.PSEdition -eq 'Core' -and -not $IsWindows) {
        $resolved = & /bin/pwd -P 2>$null
        if ($resolved) { $path = "$resolved" }
    }
    $path
}

function Merge-AgentSandboxMovedHistory {
    # One-time merge of history saved under the key of the path as typed ($OldKey), from before
    # keys used the resolved path, into the resolved path's key ($NewKey), for every agent. A move
    # when the new folder doesn't exist yet; otherwise files the new folder lacks are copied over
    # and the old folder is marked done, so it's merged once and nothing is overwritten.
    param([string]$OldKey, [string]$NewKey)
    if ($OldKey -eq $NewKey) { return }
    foreach ($agent in @(Get-ChildItem -Directory -LiteralPath $script:AgentSandboxStore -ErrorAction SilentlyContinue)) {
        $old = Join-Path $agent.FullName $OldKey
        $new = Join-Path $agent.FullName $NewKey
        if (-not (Test-Path -LiteralPath $old) -or (Test-Path -LiteralPath (Join-Path $old '.merged'))) { continue }
        if (-not (Test-Path -LiteralPath $new)) {
            Move-Item -LiteralPath $old $new -ErrorAction SilentlyContinue
            continue
        }
        $ok = $true
        foreach ($f in @(Get-ChildItem -Recurse -File -Force -LiteralPath $old)) {
            $dest = Join-Path $new $f.FullName.Substring($old.Length)
            if (Test-Path -LiteralPath $dest) { continue }
            try {
                New-Item -ItemType Directory -Force (Split-Path $dest) -ErrorAction Stop | Out-Null
                Copy-Item -LiteralPath $f.FullName $dest -ErrorAction Stop
            } catch { $ok = $false }
        }
        if ($ok) { New-Item -ItemType File (Join-Path $old '.merged') | Out-Null }
    }
}

function Get-AgentSandboxNewName {
    # A fresh sandbox name: <agent>-<key>-<4 random chars>, so several windows can share a folder.
    param([string]$Agent, [string]$Key)
    "$Agent-$Key-" + (-join ((48..57) + (97..122) | Get-Random -Count 4 | ForEach-Object { [char]$_ }))
}

function Get-AgentSandboxAgent {
    # The agent a sandbox runs, from its name, or $null if the sandbox isn't one of ours. Every id
    # in the table is tried, longest first, so an id that starts another one can't take its
    # sandboxes. Sandboxes from the wrappers before the rename were claude-<leaf>-<hash>[-<rand>]:
    # the same shape, so a leftover one is claude's too. (Names without the random part come from
    # older versions still.)
    param([string]$Sandbox)
    foreach ($id in @($script:AgentSandboxAgents.Keys | Sort-Object { $_.Length } -Descending)) {
        if ($Sandbox -cmatch "^$([regex]::Escape($id))-(.+-[0-9a-f]{8})(-[a-z0-9]{4})?$") { return $id }
    }
    $null
}

function Get-AgentSandboxStore {
    # The history store folder a sandbox saves to, history\<agent>\<key>, or $null if the sandbox
    # isn't one of ours.
    param([string]$Sandbox)
    $id = Get-AgentSandboxAgent $Sandbox
    if (-not $id) { return $null }
    $null = $Sandbox.Substring($id.Length + 1) -cmatch '^(.+-[0-9a-f]{8})(-[a-z0-9]{4})?$'
    Join-Path $script:AgentSandboxStore $id | Join-Path -ChildPath $Matches[1]
}

# Where a new sandbox gets this repo's sandbox/ folder, with the project's history in history/.
# sandbox/setup.sh finds everything relative to itself, so this is the one path both sides share.
$script:AgentSandboxStage = '/tmp/agent-sandbox'

function ConvertTo-AgentSandboxSetting {
    # One user setting for sandbox/setup.sh: 'NAME-' if the variable isn't set, else
    # 'NAME=<value>' (so "set but empty", possible from PowerShell 7.5, survives as 'NAME=').
    param([string]$Name)
    $item = Get-Item "env:$Name" -ErrorAction SilentlyContinue
    if ($null -ne $item) { "$Name=$($item.Value)" } else { "$Name-" }
}

function Initialize-AgentSandbox {
    # Prepare a new sandbox: copy in sandbox/ and the project's history, then run setup once with
    # the agent's settings. Returns $false, having said why, if any step failed; the agent
    # shouldn't start in a half-prepared sandbox.
    param([string]$Sandbox)
    $id = Get-AgentSandboxAgent $Sandbox
    $store = Get-AgentSandboxStore $Sandbox
    New-Item -ItemType Directory -Force -Path $store | Out-Null
    # sandbox/ first: copied to a path that doesn't exist yet, it lands as the folder itself.
    & sbx cp (Join-Path $script:AgentSandboxDir 'sandbox') "${Sandbox}:$($script:AgentSandboxStage)" *> $null
    $ok = $LASTEXITCODE -eq 0
    if ($ok) {
        & sbx cp $store "${Sandbox}:$($script:AgentSandboxStage)/history" *> $null
        $ok = $LASTEXITCODE -eq 0
    }
    if (-not $ok) {
        Write-AgentSandboxMessage 'X' "Couldn't copy setup files and history into $Sandbox, so $id wasn't started. Run it again to retry."
        return $false
    }
    if ($script:AgentSandboxAgents[$id].Skills -eq 'copy' -and -not (Copy-AgentSandboxSkill $Sandbox)) {
        Write-AgentSandboxMessage 'X' "Couldn't copy the host's skills into $Sandbox, so $id wasn't started. Run it again to retry; to see why, run: sbx skills ls"
        return $false
    }
    $settings = @(foreach ($v in $script:AgentSandboxAgents[$id].Settings) { ConvertTo-AgentSandboxSetting $v })
    if ($id -eq 'opencode') {
        $secrets = Get-AgentSandboxSecret $Sandbox
        if ($null -ne $secrets) { $settings += "SBX_SECRETS=$secrets" }
    }
    # The project's path on the host, so setup can name its folder of host Claude sessions.
    $settings += "HOST_DIR=$(Get-AgentSandboxHere)"
    Copy-AgentSandboxSubscriptionIn $Sandbox $id
    # setup.sh reports progress on stderr; its stdout is for requests to the wrapper.
    # Its marked lines become ours as they come; anything else there is a command's own output.
    $said = [Collections.Generic.List[string]]::new()
    $raw = [Collections.Generic.List[string]]::new()
    $ErrorActionPreference = 'Continue'   # a line on stderr isn't an error here
    & sbx exec $Sandbox bash "$($script:AgentSandboxStage)/setup.sh" --agent $id @settings 2>&1 | ForEach-Object {
        if ($_ -isnot [Management.Automation.ErrorRecord]) { $said.Add("$_") }
        elseif ("$_" -cmatch '^\[([*!XD])\] (.*)$') { Write-AgentSandboxMessage $Matches[1] $Matches[2] }
        else { $raw.Add("$_"); Write-AgentSandboxOutput "$_" }
    }
    $rc = $LASTEXITCODE
    Write-AgentSandboxSetupSaid $Sandbox $said
    if ($rc -ne 0) {
        Write-AgentSandboxMessage 'X' "Setting up $Sandbox failed, so $id wasn't started. Run it again to retry."
        Write-AgentSandboxOutput $raw -Failed
        return $false
    }
    return $true
}

function Get-AgentSandboxSecret {
    # The host's sbx secrets that reach $Sandbox, for OpenCode's setup to tell which providers have
    # a real key: the global rows of `sbx secret ls` and those scoped to $Sandbox
    # (docs/sbx-cli.md), as '<name>[:oauth],...', :oauth for '(oauth configured)'. $null if sbx
    # couldn't list them.
    param([string]$Sandbox)
    $list = @(& sbx secret ls 2>$null)
    if ($LASTEXITCODE -ne 0) { return $null }
    $names = [Collections.Generic.List[string]]::new()
    $on = $false
    foreach ($line in $list) {
        $words = @("$line".Trim() -split '\s+', 4)
        if (-not $on) { $on = $words[0] -eq 'SCOPE' -and $words.Count -ge 3 -and $words[2] -eq 'NAME'; continue }
        if ($words.Count -lt 4 -or ($words[0] -ne '(global)' -and $words[0] -ne $Sandbox)) { continue }
        $name = if ($words[3].StartsWith('(oauth configured)')) { "$($words[2]):oauth" } else { $words[2] }
        if (-not $names.Contains($name)) { $names.Add($name) }
    }
    $names -join ','
}

function Copy-AgentSandboxSkill {
    # For an agent whose kit doesn't mount sbx's skills store: copy the store into the staging
    # skills/, from where sandbox/setup.sh puts it in the agent's own skills folder. The store is
    # the STORE column of `sbx skills ls` (docs/sbx-cli.md): each row is a skill name, which has no
    # spaces, then the store path, which can. No skills installed means nothing to copy. Returns
    # $false if sbx couldn't list the skills or the copy failed.
    param([string]$Sandbox)
    $list = @(& sbx skills ls 2>$null)
    if ($LASTEXITCODE -ne 0) { return $false }
    $store = $null
    $on = $false
    foreach ($line in $list) {
        $words = @("$line".Trim() -split '\s+', 2)
        if (-not $on) { $on = $words[0] -eq 'SKILL' -and $words.Count -eq 2 -and $words[1] -eq 'STORE'; continue }
        if ($words.Count -eq 2 -and $words[1]) { $store = $words[1].Trim(); break }
    }
    if (-not $store) { return $true }
    & sbx cp $store "${Sandbox}:$($script:AgentSandboxStage)/skills" *> $null
    return $LASTEXITCODE -eq 0
}

function Write-AgentSandboxSetupSaid {
    # What sandbox/setup.sh printed on stdout while preparing $Sandbox: claude-login-needed asks
    # for the login warning, which only the wrapper can give (it knows the sandbox's name), and
    # agent-updated sets $script:AgentSandboxAgentUpdated. Anything else is passed on.
    param([string]$Sandbox, [object[]]$Lines)
    foreach ($line in $Lines) {
        if ($line -ceq 'claude-login-needed') {
            Write-AgentSandboxMessage '!' "Claude isn't logged in in $Sandbox, so OpenCode's claude-agent models won't work until it is; OpenCode starts anyway. To log in, run this in a new terminal and finish in the browser: opencode-claude-login (or: sbx exec -it $Sandbox claude auth login)"
        } elseif ($line -ceq 'agent-updated') {
            $script:AgentSandboxAgentUpdated = $true
        } else {
            Write-Output $line | Out-Host
        }
    }
}

# Claude subscription (OpenCode). With $env:AGENT_SANDBOX_OPENCODE_CLAUDE_SUBSCRIPTION = '1',
# OpenCode runs on the user's Claude subscription through its claude-agent provider, which runs
# claude inside the sandbox. Its login and a cached claude binary for the sandbox live in a
# per-user folder beside the history store, never in it: prepare copies them in, close keeps what
# the sandbox's save step wrote. The host's own Claude login is never copied in.
function Get-AgentSandboxSubscriptionDir {
    Join-Path $env:LOCALAPPDATA 'agent-sandbox' | Join-Path -ChildPath 'claude-subscription'
}

function Test-AgentSandboxSubscriptionOn {
    param([string]$Agent)
    $Agent -eq 'opencode' -and $env:AGENT_SANDBOX_OPENCODE_CLAUDE_SUBSCRIPTION -eq '1'
}

function Copy-AgentSandboxSubscriptionIn {
    # Copy the saved login and claude into new sandbox $Sandbox running $Agent, if there are any.
    # A failed copy only warns: setup then installs claude and asks for a login.
    param([string]$Sandbox, [string]$Agent)
    if (-not (Test-AgentSandboxSubscriptionOn $Agent)) { return }
    $dir = Get-AgentSandboxSubscriptionDir
    if (-not (Test-Path $dir -PathType Container) -or -not (Get-ChildItem -Force $dir)) { return }
    & sbx cp $dir "${Sandbox}:$($script:AgentSandboxStage)/claude-subscription" *> $null
    if ($LASTEXITCODE -ne 0) {
        Write-AgentSandboxMessage '!' "Couldn't copy the saved Claude login into $Sandbox; starting anyway, and OpenCode's claude-agent may need a new login (the next start retries)."
    }
}

function Get-AgentSandboxExpiresAt {
    # When the access token in Claude credentials file $Path expires (0 if unknown), which says
    # which of two saved logins is newer: a refresh moves expiresAt forward but leaves
    # refreshTokenExpiresAt where login set it (docs/sbx-cli.md), and rotates the refresh token,
    # so the older file's no longer works. Read the way the bash wrapper reads it.
    param([string]$Path)
    if (-not (Test-Path $Path)) { return [long]0 }
    $m = [regex]::Match((Get-Content -Raw $Path), '"expiresAt"\s*:\s*(\d+)')
    if ($m.Success) { return [long]$m.Groups[1].Value }
    [long]0
}

function Save-AgentSandboxSubscription {
    # Keep what $Sandbox's save step wrote to claude-subscription-out/: its claude, and its login
    # unless the one kept already expires later (another window may have saved a newer one).
    param([string]$Sandbox)
    if (-not (Test-AgentSandboxSubscriptionOn (Get-AgentSandboxAgent $Sandbox))) { return }
    $dir = Get-AgentSandboxSubscriptionDir
    $tmp = Join-Path ([IO.Path]::GetTempPath()) "agent-sandbox-sub-$Sandbox"
    Remove-Item $tmp -Recurse -Force -ErrorAction SilentlyContinue
    New-Item -ItemType Directory -Force -Path $tmp | Out-Null
    $keep = Join-Path $tmp 'keep'
    & sbx cp "${Sandbox}:$($script:AgentSandboxStage)/claude-subscription-out" $keep *> $null
    $ok = $LASTEXITCODE -eq 0 -and (Test-Path $keep -PathType Container)
    if ($ok) {
        try {
            New-Item -ItemType Directory -Force -Path $dir | Out-Null
            $claude = Join-Path $keep 'claude'
            if (Test-Path $claude) { Copy-Item -Force $claude (Join-Path $dir 'claude') -ErrorAction Stop }
            $new = Join-Path $keep '.credentials.json'
            $kept = Join-Path $dir '.credentials.json'
            if ((Test-Path $new) -and (-not (Test-Path $kept) -or (Get-AgentSandboxExpiresAt $new) -gt (Get-AgentSandboxExpiresAt $kept))) {
                Copy-Item -Force $new $kept -ErrorAction Stop
            }
        } catch { $ok = $false }
    }
    if (-not $ok) {
        Write-AgentSandboxMessage '!' "Couldn't keep the Claude login from $Sandbox, so the next OpenCode sandbox may ask for a new one (sbx exec -it <sandbox> claude auth login)."
    }
    Remove-Item $tmp -Recurse -Force -ErrorAction SilentlyContinue
}

function Get-AgentSandboxOpenCodeBox {
    # The running OpenCode sandboxes, for command $Command; none, after saying why, if there are none.
    param([string]$Command)
    $ErrorActionPreference = 'Continue'   # Windows PowerShell turns redirected stderr into errors
    $out = & sbx ls --json 2>$null
    if ($LASTEXITCODE -ne 0) {
        Write-AgentSandboxMessage 'X' "Couldn't list the sandboxes; to see why, run: sbx ls"
        return
    }
    $list = $out | ConvertFrom-Json -ErrorAction SilentlyContinue
    $boxes = @(foreach ($s in @($list)) {
        if ($s.status -eq 'running' -and (Get-AgentSandboxAgent $s.name) -eq 'opencode') { $s.name }
    })
    if (-not $boxes) {
        Write-AgentSandboxMessage 'X' "No OpenCode session is running. Start opencode in a project and leave it open, then run $Command in a new terminal."
    }
    $boxes
}

function Invoke-AgentSandboxClaudeLogin {
    # What opencode-claude-login runs: log Claude in, in the running OpenCode sandbox: the one
    # named if given, else the only one, else this folder's only one. $LASTEXITCODE is 1 when
    # there was none to pick or the login failed.
    param([object[]]$LoginArgs)
    if (Test-AgentSandboxChanged) {
        . (Get-AgentSandboxWrapperFile)   # here, not in a helper: see Publish-AgentSandboxReload
        Publish-AgentSandboxReload
        Invoke-AgentSandboxClaudeLogin $LoginArgs
        return
    }
    $only = if ($LoginArgs) { "$($LoginArgs[0])" } else { '' }
    if (@($LoginArgs).Count -gt 1 -or $only.StartsWith('-')) {
        Write-AgentSandboxUsageError 'opencode-claude-login takes at most a sandbox name. Run: opencode-claude-login [sandbox]'
        return
    }
    if (-not (Get-Command sbx -CommandType Application -ErrorAction SilentlyContinue)) {
        $global:LASTEXITCODE = 127
        Write-Error "[X] 'sbx' not found. Install with: winget install -h Docker.sbx"
        return
    }
    Open-AgentSandboxLog ("opencode-claude-login $only".TrimEnd())
    $ErrorActionPreference = 'Continue'   # Windows PowerShell turns redirected stderr into errors
    $boxes = @(Get-AgentSandboxOpenCodeBox 'opencode-claude-login')
    if (-not $boxes) { $global:LASTEXITCODE = 1; return }
    $picked = $boxes
    if ($only) { $picked = @($boxes | Where-Object { $_ -ceq $only }) }
    elseif ($boxes.Count -gt 1) {
        $here = "opencode-$(Get-AgentSandboxProjectKey (Get-AgentSandboxHere))-"
        $picked = @($boxes | Where-Object { $_.StartsWith($here, [StringComparison]::Ordinal) })
    }
    if ($picked.Count -ne 1) {
        $why = if ($only) { "$only isn't a running OpenCode sandbox" } else { 'Several OpenCode sessions are running' }
        Write-AgentSandboxMessage 'X' "$why. Run opencode-claude-login with one of these:"
        foreach ($b in $boxes) { Write-Host "    $b" }
        $global:LASTEXITCODE = 1
        return
    }
    $box = $picked[0]
    Write-AgentSandboxMessage '*' "Logging in to Claude in $box; finish in your browser"
    & sbx exec -it $box claude auth login
    if ($LASTEXITCODE -ne 0) {
        Write-AgentSandboxMessage 'X' "The Claude login in $box didn't finish. If OpenCode is still starting, wait until it's open, then run opencode-claude-login again."
        $global:LASTEXITCODE = 1
        return
    }
    Write-AgentSandboxMessage '*' "Claude is logged in. Exit OpenCode normally when you're done, which saves the login for later sandboxes"
}

# ---- Sharing an OpenCode sandbox ------------------------------------------------------------
# opencode-remote-control publishes OpenCode's server, through the relay sandbox/share.sh runs, on
# one of this machine's addresses, so its web app opens on another device. The server's password
# protects it, and is never printed or logged.
$script:AgentSandboxSharePort = 49380   # the relay's (sandbox/share.sh)

function Get-AgentSandboxAddress {
    # This machine's IPv4 addresses, each with its interface: '192.168.1.5 Wi-Fi'. First the one on
    # the default route, marked '(default)', if it's a private address: never a public one by itself.
    $list = @(); $main = $null
    if (Get-Command Get-NetIPAddress -ErrorAction SilentlyContinue) {
        $list = @(Get-NetIPAddress -AddressFamily IPv4 -ErrorAction SilentlyContinue |
            Where-Object { $_.IPAddress -notlike '127.*' -and $_.IPAddress -notlike '169.254.*' } |
            ForEach-Object { "$($_.IPAddress) $($_.InterfaceAlias)" })
        $route = Get-NetRoute -DestinationPrefix '0.0.0.0/0' -ErrorAction SilentlyContinue |
            Sort-Object { $_.RouteMetric + $_.InterfaceMetric } | Select-Object -First 1
        if ($route) {
            $main = (Get-NetIPAddress -InterfaceIndex $route.InterfaceIndex -AddressFamily IPv4 -ErrorAction SilentlyContinue |
                Select-Object -First 1).IPAddress
        }
    }
    if ($main -notmatch '^(10|192\.168|172\.(1[6-9]|2\d|3[01]))\.') { $main = $null }
    if ($main) { $list | Where-Object { ($_ -split ' ')[0] -eq $main } | Select-Object -First 1 | ForEach-Object { "$_ (default)" } }
    $list | Where-Object { ($_ -split ' ')[0] -ne $main }
}

function Get-AgentSandboxHttpStatus {
    # What answers at http://${Address}:$Port/api/info: 'free' when nothing listens there, else the
    # HTTP status ('000': something that isn't HTTP). OpenCode without its password answers 401. By
    # socket, so no proxy setting is used and a 401 isn't an exception.
    param([string]$Address, [int]$Port)
    $client = New-Object Net.Sockets.TcpClient
    try {
        try {
            if (-not $client.ConnectAsync($Address, $Port).Wait(3000)) { return '000' }
        } catch {
            $inner = $_.Exception.GetBaseException()
            if ($inner -is [Net.Sockets.SocketException] -and $inner.SocketErrorCode -eq 'ConnectionRefused') { return 'free' }
            return '000'
        }
        $stream = $client.GetStream()
        $stream.ReadTimeout = 3000
        $ask = [Text.Encoding]::ASCII.GetBytes("GET /api/info HTTP/1.1`r`nHost: ${Address}:$Port`r`nConnection: close`r`n`r`n")
        $stream.Write($ask, 0, $ask.Length)
        $line = (New-Object IO.StreamReader $stream).ReadLine()
        if ($line -match '^HTTP/\S+ (\d{3})') { return $Matches[1] }
        return '000'
    } catch { return '000' } finally { $client.Close() }
}

function Test-AgentSandboxCanAsk { [Environment]::UserInteractive -and -not [Console]::IsInputRedirected }

function Read-AgentSandboxChoice {
    # Ask which of $Options is meant, by number. Enter takes the first with -Default. With -Other,
    # anything else typed is the answer as it is.
    param([string]$Question, [string[]]$Options, [switch]$Default, [switch]$Other)
    Write-AgentSandboxMessage '?' $Question
    for ($i = 0; $i -lt $Options.Count; $i++) { Write-Host "    $($i + 1)) $($Options[$i])" }
    $ask = '    Number' + $(if ($Other) { ', or another IP address' }) + $(if ($Default) { ' [1]' })
    while ($true) {
        $reply = "$(Read-Host $ask)".Trim()
        if (-not $reply -and $Default) { $reply = '1' }
        if ($reply -match '^\d{1,3}$') {
            if ([int]$reply -ge 1 -and [int]$reply -le $Options.Count) { return $Options[[int]$reply - 1] }
        } elseif ($reply -and $reply -notmatch '^\d+$' -and $Other) { return $reply }
    }
}

function Test-AgentSandboxIPv4 {
    param([string]$Address)
    $parts = $Address -split '\.'
    $parts.Count -eq 4 -and -not ($parts | Where-Object { $_ -notmatch '^\d{1,3}$' -or [int]$_ -gt 255 })
}

function Get-AgentSandboxShare {
    # Where a sandbox is shared, as '<address>:<port>' strings.
    param([string]$Sandbox)
    foreach ($line in @(& sbx port ls $Sandbox 2>$null)) {
        $f = @("$line".Trim() -split '\s+')
        if ($f.Count -ge 3 -and $f[2] -eq "$($script:AgentSandboxSharePort)") { "$($f[0]):$($f[1])" }
    }
}

function Invoke-AgentSandboxUnshare {
    # Stop sharing a sandbox at each of $Shares; $false if one couldn't be stopped.
    param([string]$Sandbox, [string[]]$Shares)
    $ok = $true
    foreach ($at in $Shares) {
        $spec = "${at}:$($script:AgentSandboxSharePort)"
        $out = @(& sbx port unpublish $Sandbox $spec 2>&1)
        if ($LASTEXITCODE -ne 0) {
            Write-AgentSandboxMessage 'X' "Couldn't stop sharing $Sandbox at $at. To retry: sbx port unpublish $Sandbox $spec"
            Write-AgentSandboxOutput $out -Failed
            $ok = $false
        }
    }
    $ok
}

function Invoke-AgentSandboxRemoteControl {
    # What opencode-remote-control runs: share a running OpenCode sandbox, or with --stop, stop.
    param([object[]]$ShareArgs)
    if (Test-AgentSandboxChanged) {
        . (Get-AgentSandboxWrapperFile)   # here, not in a helper: see Publish-AgentSandboxReload
        Publish-AgentSandboxReload
        Invoke-AgentSandboxRemoteControl $ShareArgs
        return
    }
    $usage = 'Run: opencode-remote-control [sandbox] [--address <ip>], or opencode-remote-control [sandbox] --stop'
    $only = ''; $address = ''; $stop = $false
    $rest = @($ShareArgs | ForEach-Object { "$_" })
    for ($i = 0; $i -lt $rest.Count; $i++) {
        $arg = $rest[$i]
        if ($arg -eq '--stop') { $stop = $true }
        elseif ($arg -eq '--address') {
            $i++
            $address = if ($i -lt $rest.Count) { $rest[$i] } else { '' }
            if (-not (Test-AgentSandboxIPv4 $address)) {
                Write-AgentSandboxUsageError "--address takes an IPv4 address of this machine. $usage"
                return
            }
        }
        elseif ($arg.StartsWith('-')) { Write-AgentSandboxUsageError "Unknown option $arg. $usage"; return }
        elseif ($only -or -not $arg) { Write-AgentSandboxUsageError "opencode-remote-control takes one sandbox. $usage"; return }
        else { $only = $arg }
    }
    if ($stop -and $address) { Write-AgentSandboxUsageError "--stop takes no --address. $usage"; return }
    if (-not (Get-Command sbx -CommandType Application -ErrorAction SilentlyContinue)) {
        $global:LASTEXITCODE = 127
        Write-Error "[X] 'sbx' not found; opencode-remote-control needs it"
        return
    }
    Open-AgentSandboxLog (@('opencode-remote-control', $only, $(if ($address) { "--address $address" }), $(if ($stop) { '--stop' }) | Where-Object { $_ }) -join ' ')
    $ErrorActionPreference = 'Continue'   # Windows PowerShell turns redirected stderr into errors
    $boxes = @(Get-AgentSandboxOpenCodeBox 'opencode-remote-control')
    if (-not $boxes) { $global:LASTEXITCODE = 1; return }

    $box = ''
    if ($only) { $box = $boxes | Where-Object { $_ -ceq $only } | Select-Object -First 1 }
    elseif ($boxes.Count -eq 1) { $box = $boxes[0] }
    elseif (Test-AgentSandboxCanAsk) {
        # This folder's first, so Enter takes one of them.
        $here = "opencode-$(Get-AgentSandboxProjectKey (Get-AgentSandboxHere))-"
        $mine = @($boxes | Where-Object { $_.StartsWith($here, [StringComparison]::Ordinal) } | ForEach-Object { "$_ (this folder)" })
        $others = @($boxes | Where-Object { -not $_.StartsWith($here, [StringComparison]::Ordinal) })
        $box = (Read-AgentSandboxChoice 'Which OpenCode session?' ($mine + $others) -Default:($mine.Count -gt 0)) -replace ' .*'
    }
    if (-not $box) {
        $why = if ($only) { "$only isn't a running OpenCode sandbox" } else { 'Several OpenCode sessions are running' }
        Write-AgentSandboxMessage 'X' "$why. Run opencode-remote-control with one of these:"
        foreach ($b in $boxes) { Write-Host "    $b" }
        $global:LASTEXITCODE = 1
        return
    }

    $shares = @(Get-AgentSandboxShare $box)
    if ($stop) {
        $global:LASTEXITCODE = 0
        if (-not $shares) { Write-AgentSandboxMessage '*' "$box isn't shared"; return }
        if (-not (Invoke-AgentSandboxUnshare $box $shares)) { $global:LASTEXITCODE = 1; return }
        & sbx exec $box bash "$($script:AgentSandboxStage)/share.sh" stop 2>&1 | Out-Null
        Write-AgentSandboxMessage '*' "Stopped sharing $box; OpenCode keeps running"
        $global:LASTEXITCODE = 0
        return
    }

    # Shared already: the same address and port again, unless another address is asked for.
    $port = 0
    $at = $shares | Where-Object { -not $address -or ($_ -split ':')[0] -eq $address } | Select-Object -First 1
    if ($at) { $address, $port = $at -split ':' }
    if (-not $address) {
        $question = "Which of this machine's addresses should the other device use?"
        $list = @(Get-AgentSandboxAddress)
        if (-not (Test-AgentSandboxCanAsk)) {
            Write-AgentSandboxMessage 'X' "$question Run opencode-remote-control with --address and one of these:"
            foreach ($a in $list) { Write-Host "    $a" }
            $global:LASTEXITCODE = 1
            return
        }
        while ($true) {
            $address = (Read-AgentSandboxChoice $question $list -Default:("$list" -like '*(default)*') -Other) -replace ' .*'
            if (Test-AgentSandboxIPv4 $address) { break }
            Write-AgentSandboxMessage '!' "$address isn't an IPv4 address"
        }
    }

    $out = @(& sbx exec $box bash "$($script:AgentSandboxStage)/share.sh" start 2>&1)
    $rc = $LASTEXITCODE
    if ($rc -ne 0) {
        Write-AgentSandboxMessage 'X' $(switch ($rc) {
            3 { "OpenCode is still starting in $box. Wait until it's open, then run opencode-remote-control again." }
            127 { "$box was started by an older Agent-Sandbox, which can't share it. Exit OpenCode, run opencode -c to carry on in a new sandbox, then run opencode-remote-control again." }
            default { "Couldn't make OpenCode's server in $box reachable. To retry, run opencode-remote-control again." }
        })
        Write-AgentSandboxOutput $out -Failed
        $global:LASTEXITCODE = 1
        return
    }

    $new = $false
    if (-not $port) {
        # sbx says "Published" even for a port another program has, so look first.
        $port = 4096..4105 | Where-Object { (Get-AgentSandboxHttpStatus $address $_) -eq 'free' } | Select-Object -First 1
        if (-not $port) {
            Write-AgentSandboxMessage 'X' "Ports 4096 to 4105 are all in use on $address. Stop sharing another sandbox, or close what uses them, then run opencode-remote-control again."
            $global:LASTEXITCODE = 1
            return
        }
        $out = @(& sbx port publish $box "${address}:${port}:$($script:AgentSandboxSharePort)" 2>&1)
        if ($LASTEXITCODE -ne 0) {
            Write-AgentSandboxMessage 'X' "Couldn't share $box at ${address}:$port"
            Write-AgentSandboxOutput $out -Failed
            $global:LASTEXITCODE = 1
            return
        }
        Write-AgentSandboxOutput $out
        $new = $true
        # Asked for another address: the earlier ones stop once this one is there.
        if ($shares) { $null = Invoke-AgentSandboxUnshare $box $shares }
    }
    foreach ($n in 1..5) {
        $got = Get-AgentSandboxHttpStatus $address $port
        if ($got -eq '401') { break }
        Start-Sleep -Seconds 1
    }
    if ($got -ne '401') {
        Write-AgentSandboxMessage 'X' "OpenCode doesn't answer at http://${address}:$port (got: $got), so $box isn't shared. To retry, run opencode-remote-control again."
        $null = Invoke-AgentSandboxUnshare $box @("${address}:$port")
        $global:LASTEXITCODE = 1
        return
    }

    Write-AgentSandboxMessage '*' "Sharing $box at http://${address}:$port. It's plain HTTP, so use it only on a network you trust"
    Write-AgentSandboxMessage '*' "Open the link in the other device's browser. The QR code is for the OpenCode app (https://opencode.ai/mobile); a camera can't open it"
    # Straight to the screen: the link signs a device in, so it stays out of the log.
    $tty = @(if (Test-AgentSandboxCanAsk) { '-it' })
    & sbx exec @tty $box opencode pair --url "http://${address}:$port"
    if ($LASTEXITCODE -ne 0) {
        Write-AgentSandboxMessage 'X' "OpenCode couldn't make a link for the other device. To retry, run opencode-remote-control again."
        if ($new) { $null = Invoke-AgentSandboxUnshare $box @("${address}:$port") }
        $global:LASTEXITCODE = 1
        return
    }
    Write-AgentSandboxMessage '*' "If the other device can't connect, allow TCP port $port in this machine's firewall: https://github.com/mookeyj79/Agent-Sandbox/blob/main/docs/opencode.md#firewall"
    Write-AgentSandboxMessage '*' "From a terminal: OPENCODE_PASSWORD=<password> opencode --server http://${address}:$port (the password: sbx exec $box opencode service get password)"
    Write-AgentSandboxMessage '*' "To stop: opencode-remote-control $box --stop. Closing OpenCode stops it too"
}

function Save-AgentSandboxHistory {
    # Save a sandbox's history into the store for its project: the agent's save step writes it to
    # the staging out/ (sandbox/setup.sh --save), which is then merged into the store. Returns
    # $false if the save step or the copy failed.
    param([string]$Sandbox)
    $id = Get-AgentSandboxAgent $Sandbox
    if (-not $id) { return $false }
    $store = Get-AgentSandboxStore $Sandbox
    $ErrorActionPreference = 'Continue'   # a line on stderr isn't an error here
    $said = @(& sbx exec $Sandbox bash "$($script:AgentSandboxStage)/setup.sh" --agent $id --save 2>&1)
    $rc = $LASTEXITCODE
    Write-AgentSandboxOutput $said
    if ($rc -ne 0) { return $false }
    $tmp = Join-Path ([IO.Path]::GetTempPath()) "agent-sandbox-$Sandbox"
    Remove-Item $tmp -Recurse -Force -ErrorAction SilentlyContinue
    New-Item -ItemType Directory -Force -Path $tmp, $store | Out-Null
    $out = Join-Path $tmp 'out'
    & sbx cp "${Sandbox}:$($script:AgentSandboxStage)/out" $out *> $null
    $ok = $LASTEXITCODE -eq 0 -and (Test-Path $out -PathType Container)
    if ($ok) {
        # Merge (session files have unique names, so concurrent windows don't clobber each other)
        robocopy $out $store /E /NFL /NDL /NJH /NJS /NP | Out-Null
        if ($LASTEXITCODE -ge 8) { $ok = $false }   # robocopy: 0-7 mean success, 8 and up mean failure
        $global:LASTEXITCODE = 0
    }
    Remove-Item $tmp -Recurse -Force -ErrorAction SilentlyContinue
    return $ok
}

function Close-AgentSandbox {
    # Close a sandbox: save its history, then delete it. If the save fails the sandbox is kept,
    # stopped, so the next run's sweep retries it; nothing is lost. Returns $true if deleted.
    param([string]$Sandbox)
    if (Save-AgentSandboxHistory $Sandbox) {
        Save-AgentSandboxSubscription $Sandbox
        & sbx rm --force $Sandbox *> $null
        return $true
    }
    & sbx stop $Sandbox *> $null
    Write-AgentSandboxMessage '!' "Couldn't save history from $Sandbox, so the sandbox was kept. The next launch will retry. To give up on it and delete it: sbx rm --force $Sandbox"
    return $false
}

function Complete-AgentSandbox {
    # Close a sandbox as its agent ends, on one line: "Saving history...done."
    param([string]$Sandbox)
    if (-not [Console]::IsOutputRedirected -and $env:AGENT_SANDBOX_DEBUG -ne '1') {
        Write-AgentSandboxMarker '*'
        Write-Host ' Saving history...' -NoNewline
        $script:AgentSandboxLine = $true
    }
    if (Close-AgentSandbox $Sandbox) { Write-AgentSandboxMessage '*' 'Saving history...done.' }   # else it said why
}

function Invoke-AgentSandboxSweep {
    # Sweep: close sandboxes left behind (window closed with X, crash).
    # Only *stopped* ones are touched; a running one may belong to another open window.
    # Also removes a template build's prep sandbox that outlived its build (a crash or reboot): one
    # whose agent's build lock is gone, or over an hour old, as the build itself counts it.
    $list = & sbx ls --json 2>$null | ConvertFrom-Json -ErrorAction SilentlyContinue
    foreach ($s in @($list)) {
        if ($s.name -cmatch '^agent-sandbox-template-(.+)$') {
            $lock = Join-Path (Get-AgentSandboxTemplateDir) "$($Matches[1]).lock"
            if ((Test-Path $lock) -and (Get-Item $lock -Force).LastWriteTime -ge (Get-Date).AddHours(-1)) { continue }
            Write-AgentSandboxMessage 'D' "Removing leftover template build sandbox $($s.name)"
            & sbx rm --force $s.name *> $null
            continue
        }
        if ($s.status -ne 'stopped' -or -not (Get-AgentSandboxAgent $s.name)) { continue }
        Write-AgentSandboxMessage '*' "Cleaning up leftover sandbox $($s.name)"
        $null = Close-AgentSandbox $s.name
    }
}

# ---- Templates ----------------------------------------------------------------------------
# Each agent's sandboxes start from a template: a sandbox from the agent's kit with the tooling
# installed and the agent updated, saved as an image (docs/sbx-cli.md, "Templates"), so setup has
# nothing to install. The tag names the kit and the tooling it was built from, and the day,
# agent-sandbox-<agent>:<kit digest>-<hash of sandbox/tools.sh>-<yyyymmdd>, and the one in use is
# kept in %LOCALAPPDATA%\agent-sandbox\templates\<agent>, shared with the bash wrapper. A start whose kit
# or tooling differs from the template's, or with no template, goes the normal way and then
# rebuilds it, without waiting for the build. A template problem never stops a start: it falls
# back to the kit, with a warning. A start that finds the agent has a newer version uses the
# template, updates the agent for itself and rebuilds the template the same way, unless it was
# built today. $env:_AGENT_SANDBOX_TEMPLATE_MODE is for the tests: off (no
# templates), sync (build in the foreground); anything else builds in the background.

function Get-AgentSandboxTemplateDir { Join-Path $env:LOCALAPPDATA 'agent-sandbox' | Join-Path -ChildPath 'templates' }

function Test-AgentSandboxTemplateOn { $env:_AGENT_SANDBOX_TEMPLATE_MODE -ne 'off' }

function Get-AgentSandboxKit {
    # The kit digest on the Kit: line of `sbx create`'s output, cut to 12 characters; $null if
    # there's none.
    param([object[]]$Out)
    foreach ($line in @($Out)) {
        if ("$line" -match '^\s*Kit:\s.*@sha256:([0-9a-f]{12})') { return $Matches[1] }
    }
    $null
}

function Get-AgentSandboxToolsSuffix {
    # "-" and the first 8 characters of the hash of sandbox/tools.sh, which installs the tooling;
    # empty if git can't hash it.
    $h = "$(& git -C $script:AgentSandboxDir hash-object sandbox/tools.sh 2>$null)"
    $global:LASTEXITCODE = 0
    if ($h.Length -ge 8) { '-' + $h.Substring(0, 8) } else { '' }
}

function Get-AgentSandboxToday { [DateTime]::Now.ToString('yyyyMMdd', [Globalization.CultureInfo]::InvariantCulture) }

function Get-AgentSandboxTemplateBase {
    # The agent's template tag for kit $Kit and today's tooling, without the '-<date>' it was
    # built on.
    param([string]$Agent, [string]$Kit)
    "agent-sandbox-${Agent}:$Kit$(Get-AgentSandboxToolsSuffix)"
}

function Get-AgentSandboxTemplateCurrent {
    # The agent's template tag, $null if it has none.
    param([string]$Agent)
    $f = Join-Path (Get-AgentSandboxTemplateDir) $Agent
    if (Test-Path $f -PathType Leaf) { "$(Get-Content -Raw $f)".Trim() } else { $null }
}

function Write-AgentSandboxTemplateWarning {
    # Pass on the warning the agent's last template build left, once.
    param([string]$Agent)
    $f = Join-Path (Get-AgentSandboxTemplateDir) "$Agent.warning"
    if (-not (Test-Path $f)) { return }
    Write-AgentSandboxMessage '!' ("$(Get-Content -Raw $f)".Trim())
    Remove-Item $f -Force -ErrorAction SilentlyContinue
}

function Invoke-AgentSandboxTemplateRebuild {
    # Start rebuilding the agent's template from kit $Kit, without waiting for it: the session
    # starts meanwhile. A hidden PowerShell of the same kind runs the build, so closing this
    # window doesn't stop it. -EncodedCommand, as Start-Process doesn't quote its arguments.
    # $Seen is the template it had when this start began (empty: none).
    param([string]$Agent, [string]$Kit, [string]$Seen)
    if (-not (Test-AgentSandboxTemplateOn) -or -not $Kit) { return }
    if ($env:_AGENT_SANDBOX_TEMPLATE_MODE -eq 'sync') { Invoke-AgentSandboxTemplateBuild $Agent $Kit $Seen; return }
    $q = { param($s) "'" + ($s -replace "'", "''") + "'" }
    $cmd = ". $(& $q (Join-Path $script:AgentSandboxDir 'agent-sandbox.ps1')); " +
           "Invoke-AgentSandboxTemplateBuild $(& $q $Agent) $(& $q $Kit) $(& $q $Seen)"
    $encoded = [Convert]::ToBase64String([Text.Encoding]::Unicode.GetBytes($cmd))
    Start-Process (Get-Process -Id $PID).Path -ArgumentList '-NoProfile', '-NonInteractive', '-EncodedCommand', $encoded -WindowStyle Hidden
}

function Invoke-AgentSandboxTemplateBuild {
    # Build the agent's template from its kit ($Kit the digest seen at start; the prep sandbox's
    # own create says which kit it really got): create a prep sandbox with no workspace or mounts,
    # install the tooling with setup.sh --template (which also clears the staging folder), stop it,
    # save it, and remove it. The prep sandbox never runs the agent or logs in, so the template
    # holds nothing private. On success the new tag becomes current and the agent's older
    # templates are removed; on failure it leaves a warning for the next start, and keeps the
    # install's log as <id>.failed.log. One build per agent at a time: a lock older than an hour
    # is from a build that died. It builds nothing when another window has saved a template for
    # this kit since the start ($Seen the template there was then).
    param([string]$Agent, [string]$Kit, [string]$Seen)
    $dir = Get-AgentSandboxTemplateDir
    New-Item -ItemType Directory -Force -Path $dir | Out-Null
    $lock = Join-Path $dir "$Agent.lock"
    # The lock is a file made only if it doesn't exist (CreateNew), as the bash wrapper's.
    if ((Test-Path $lock) -and (Get-Item $lock -Force).LastWriteTime -lt (Get-Date).AddHours(-1)) {
        Remove-Item $lock -Force -ErrorAction SilentlyContinue
    }
    try { [IO.File]::Open($lock, [IO.FileMode]::CreateNew).Dispose() } catch { return }
    # Not a session sandbox's name, so the sweep never takes it for one.
    $prep = "agent-sandbox-template-$Agent"
    $why = $null
    $tag = $null
    $log = Join-Path $dir "$Agent.log"
    $failedLog = Join-Path $dir "$Agent.failed.log"
    $where = ''
    try {
        $now = "$(Get-AgentSandboxTemplateCurrent $Agent)"
        if ($now -cne $Seen -and ($now -replace '-[^-]*$') -ceq (Get-AgentSandboxTemplateBase $Agent $Kit)) { return }
        & sbx rm --force $prep *> $null   # left by a build that died
        $size = Get-AgentSandboxSizeFlag -Quiet
        $out = & sbx create --no-input @size --name $prep $Agent 2>&1
        if ($LASTEXITCODE -ne 0) { $why = "sbx create --no-input $($size -join ' ') --name $prep $Agent" }
        else {
            $seen = Get-AgentSandboxKit $out
            if ($seen) { $Kit = $seen }
            $tag = "$(Get-AgentSandboxTemplateBase $Agent $Kit)-$(Get-AgentSandboxToday)"
            & sbx cp (Join-Path $script:AgentSandboxDir 'sandbox') "${prep}:$($script:AgentSandboxStage)" *> $null
            if ($LASTEXITCODE -ne 0) { $why = "sbx cp of sandbox/ into $prep" }
            if (-not $why) {
                & sbx exec $prep bash "$($script:AgentSandboxStage)/setup.sh" --template $Agent *> $log
                if ($LASTEXITCODE -ne 0) {
                    # install_tools ends with the names of what failed.
                    $names = @(Get-Content $log | ForEach-Object { if ($_ -match '^exit status 1: failed to install: *(.+?)\s*$') { $Matches[1] } })
                    $why = if ($names) { "installing $($names[-1])" } else { 'installing the tooling' }
                    $where = "; log: $failedLog"
                    Move-Item -Force $log $failedLog
                }
            }
            if (-not $why) {
                & sbx stop $prep *> $null
                if ($LASTEXITCODE -ne 0) { $why = "sbx stop $prep" }
            }
            if (-not $why) {
                & sbx template save --no-input $prep $tag *> $null
                if ($LASTEXITCODE -ne 0) { $why = "sbx template save --no-input $prep $tag" }
            }
        }
        & sbx rm --force $prep *> $null
        if (-not $why) {
            Set-Content -Path (Join-Path $dir "$Agent.tmp") -Value $tag
            Move-Item -Force (Join-Path $dir "$Agent.tmp") (Join-Path $dir $Agent)
            Remove-Item (Join-Path $dir "$Agent.warning") -Force -ErrorAction SilentlyContinue
            Invoke-AgentSandboxTemplatePrune $Agent $tag
        }
        elseif ($now -and ($now -replace '-[^-]*$') -ceq (Get-AgentSandboxTemplateBase $Agent $Kit)) {
            Set-Content -Path (Join-Path $dir "$Agent.warning") -Value "Couldn't rebuild $Agent's template ($why failed$where), so $Agent sandboxes still start from the earlier one."
        }
        else {
            Set-Content -Path (Join-Path $dir "$Agent.warning") -Value "Couldn't build $Agent's template ($why failed$where), so $Agent sandboxes still install their tooling at each start. The next $Agent start tries again."
        }
    }
    finally {
        Remove-Item $lock -Force -ErrorAction SilentlyContinue
    }
}

function Invoke-AgentSandboxTemplatePrune {
    # Remove the agent's templates other than $Tag (repository:tag) that no sandbox uses, from
    # the Images table of `sbx df --verbose` (see Get-AgentSandboxUnusedImage), by image ID, as
    # removing a tag leaves the image behind under sandbox-kit-assembled (docs/sbx-cli.md). One
    # in use stays; the image prune at a later start removes it, as it isn't its repository's newest.
    param([string]$Agent, [string]$Tag)
    $repo = "agent-sandbox-$Agent"
    $keep = ($Tag -split ':')[-1]
    $on = $false
    $used = @{}
    $old = [Collections.Generic.List[string]]::new()
    foreach ($line in @(& sbx df --verbose 2>$null)) {
        if ($line -match 'Images space usage') { $on = $true; continue }
        if ($line -match 'space usage') { $on = $false; continue }
        $f = -split $line
        if (-not $on -or $f.Count -lt 8 -or $f[2] -notmatch '^[0-9a-f]+$' -or $f[-1] -notmatch '^[0-9]+$') { continue }
        if ([int]$f[-1] -gt 0) { $used[$f[2]] = $true }
        if ($f[0] -cne $repo -and -not $f[0].EndsWith("/$repo")) { continue }
        if ($f[1] -ceq $keep) { $used[$f[2]] = $true } elseif (-not $old.Contains($f[2])) { $old.Add($f[2]) }
    }
    foreach ($image in $old) {
        if (-not $used.ContainsKey($image)) { & sbx template rm --force --no-input $image *> $null }
    }
    $global:LASTEXITCODE = 0
}

function Test-AgentSandboxChosen {
    # Whether an agent is chosen: in $env:AGENT_SANDBOX_AGENTS (ids separated by commas or
    # spaces), which install writes. Unset means claude only.
    param([string]$Id)
    $chosen = if (Test-Path env:AGENT_SANDBOX_AGENTS) { $env:AGENT_SANDBOX_AGENTS } else { 'claude' }
    @($chosen -split '[,\s]+') -contains $Id
}

function Write-AgentSandboxUsageError {
    # One of agent-sandbox's usage errors: an error record, and $LASTEXITCODE 2.
    param([string]$Message)
    $global:LASTEXITCODE = 2
    Write-Error -Message "[X] $Message" -Category InvalidArgument
}

function Invoke-AgentSandboxNetworkApproval {
    # agent-sandbox --allow-all-network [sandbox]: allow every network request waiting for
    # approval, in every sandbox or only the named one. sbx keeps each as a rule for that
    # destination and sandbox; a request made later still asks, and one a deny rule blocks never
    # waits here. $LASTEXITCODE is 1 when the list or any approval failed.
    param([string]$Only)
    Open-AgentSandboxLog ("--allow-all-network $Only".TrimEnd())
    $ErrorActionPreference = 'Continue'   # Windows PowerShell turns redirected stderr into errors
    $out = @(& sbx policy approval ls --no-input 2>&1 | ForEach-Object { "$_" })
    if ($LASTEXITCODE -ne 0) {
        Write-AgentSandboxMessage 'X' "Couldn't list the waiting requests; retry with: sbx policy approval ls. sbx said: $($out -join ' ')"
        $global:LASTEXITCODE = 1
        return
    }
    $failed = 0
    $found = $false
    foreach ($line in $out) {
        $id, $box, $title = @($line.Trim() -split '\s+')[0..2]
        if ($id -cnotlike 'network:*' -or ($Only -and $box -cne $Only)) { continue }
        $found = $true
        $said = @(& sbx policy approval respond $id --option allow --no-input 2>&1 | ForEach-Object { "$_" })
        if ($LASTEXITCODE -eq 0) {
            Write-AgentSandboxMessage '*' "Allowed $title in $box"
        }
        else {
            Write-AgentSandboxMessage 'X' "Couldn't allow $title in $box; retry with: sbx policy approval respond $id --option allow. sbx said: $($said -join ' ')"
            $failed = 1
        }
    }
    if (-not $found) { Write-AgentSandboxMessage '*' "No network requests are waiting for approval$(if ($Only) { " in $Only" })" }
    $global:LASTEXITCODE = $failed
}

function agent-sandbox {
    # The entry point: agent-sandbox --agent <id> [args...]. Every argument after the id goes to
    # the agent unchanged. Nothing else may come before --agent: that place is kept for wrapper flags.
    # A usage error is an error record plus $LASTEXITCODE 2, as close to bash's exit 2 as a function
    # gets without closing the user's shell, so a script can tell. The caller's
    # $ErrorActionPreference decides whether the error is thrown; $LASTEXITCODE is set first.
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseApprovedVerbs', '')]
    param()
    if ($args.Count -gt 0 -and ($args[0] -ceq '--allow-all-network' -or $args[0] -ceq '--agent') -and
        (Test-AgentSandboxChanged)) {
        . (Get-AgentSandboxWrapperFile)   # here, not in a helper: see Publish-AgentSandboxReload
        Publish-AgentSandboxReload
        agent-sandbox @args
        return
    }
    $ids = @($script:AgentSandboxAgents.Keys)
    if ($args.Count -gt 0 -and $args[0] -ceq '--allow-all-network') {
        if ($args.Count -gt 2 -or "$($args[1])".StartsWith('-')) {
            Write-AgentSandboxUsageError "--allow-all-network takes at most a sandbox name, and can't be combined with --agent. Run: agent-sandbox --allow-all-network [sandbox]"
            return
        }
        Invoke-AgentSandboxNetworkApproval "$($args[1])"
        return
    }
    if ($args.Count -eq 0 -or $args[0] -cne '--agent') {
        if ($args -ccontains '--agent') {
            Write-AgentSandboxUsageError "'$($args[0])' before --agent is reserved for wrapper flags, and that isn't one. Put --agent first: agent-sandbox --agent <id> [args...]"
            return
        }
        # The list first: with $ErrorActionPreference = 'Stop' the error ends the function.
        Write-Host 'Agents (* = chosen, with their own <id> command):'
        foreach ($id in $ids) {
            if (Test-AgentSandboxChosen $id) { Write-Host "  * $id" } else { Write-Host "    $id" }
        }
        Write-AgentSandboxUsageError 'Missing --agent. Run: agent-sandbox --agent <id> [args...]'
        return
    }
    $id = if ($args.Count -gt 1) { "$($args[1])" } else { '' }
    if (-not $id -or -not $script:AgentSandboxAgents.Contains($id)) {
        Write-AgentSandboxUsageError "Unknown agent '$id'. Valid ids: $($ids -join ', ')"
        return
    }
    $rest = @(if ($args.Count -gt 2) { $args[2..($args.Count - 1)] })
    Invoke-AgentSandbox $id $rest
}

function Invoke-AgentSandbox {
    # One launch: agent $Agent in a fresh sandbox for the current folder, with $AgentArgs.
    param([string]$Agent, [object[]]$AgentArgs)
    if (-not (Get-Command sbx -CommandType Application -ErrorAction SilentlyContinue)) {
        $global:LASTEXITCODE = 127
        Write-Error "[X] 'sbx' not found. Install with: winget install -h Docker.sbx  (or use $Agent-local)"
        return
    }

    Open-AgentSandboxLog "--agent $Agent"
    Sync-AgentSandboxSkill
    Invoke-AgentSandboxSweep
    # Before the create, so a cleanup in another window keeps this agent's images.
    Write-AgentSandboxStarted $Agent

    $path = Get-AgentSandboxHere
    Move-AgentSandboxLegacyHistory $path
    Merge-AgentSandboxMovedHistory (Get-AgentSandboxProjectKey (Get-Location).ProviderPath) (Get-AgentSandboxProjectKey $path)
    $name = Get-AgentSandboxNewName $Agent (Get-AgentSandboxProjectKey $path)

    # Read-only views of earlier sessions. sandbox/setup.sh tells the agent where they are.
    $mounts = @()
    if ($env:AGENT_SANDBOX_SHARE_HISTORY -ne '0') {
        # sbx asks before creating a missing mount folder, and with --no-input fails instead.
        New-Item -ItemType Directory -Force -Path $script:AgentSandboxStore | Out-Null
        $mounts += "${script:AgentSandboxStore}:/agent-sandbox-history:ro"
        $hostSessions = Join-Path $HOME '.claude\projects'
        if (Test-Path $hostSessions) { $mounts += "${hostSessions}:/claude-history-host:ro" }
    }

    Write-AgentSandboxMessage '*' "Starting $name..."
    $size = Get-AgentSandboxSizeFlag
    Write-AgentSandboxTemplateWarning $Agent
    # From the agent's template if it has one for today's tooling and the kit sbx resolves now; else the normal way,
    # after which the template is rebuilt ($rebuildKit holds that start's kit).
    $tag = if (Test-AgentSandboxTemplateOn) { Get-AgentSandboxTemplateCurrent $Agent } else { $null }
    # Built with other tooling: setup would install what's missing at every start.
    if ($tag -and -not ($tag -replace '-[^-]*$').EndsWith((Get-AgentSandboxToolsSuffix))) { $tag = $null }
    # A template the agent has outgrown still starts this session, which has just updated the
    # agent, and is rebuilt too, at most once a day.
    $rebuildKit = $null
    $hadTag = $tag
    $kit = $null
    $script:AgentSandboxAgentUpdated = $false
    if ($tag) {
        $out = & sbx create --no-input @size --name $name -t $tag $Agent $path @mounts 2>&1
        if ($LASTEXITCODE -eq 0) {
            $kit = Get-AgentSandboxKit $out
            if ($kit -and (Get-AgentSandboxTemplateBase $Agent $kit) -cne ($tag -replace '-[^-]*$')) {
                # The kit has changed since the template was built.
                & sbx rm --force $name *> $null
                $tag = $null
            }
        }
        else {
            if (Test-AgentSandboxSignedOut $Agent $out) { return }
            # A workspace sbx refuses fails the kit's create too, which says why.
            $refused = ($out | Out-String) -match 'overlaps Sandboxes configuration'
            # sbx writes its error to stderr and the rest to stdout, so the error line isn't always last.
            $said = @($out | ForEach-Object { "$_".Trim() } | Where-Object { $_ })
            [array]::Reverse($said)
            if (-not $refused) { Write-AgentSandboxMessage '!' "Couldn't create $name from template $tag, so it starts from $Agent's kit instead and installs its tooling; the template is rebuilt afterwards. sbx said: $(@(@($said | Where-Object { $_ -like 'error:*' }) + $said)[0])" }
            & sbx rm --force $name *> $null
            $tag = $null
        }
    }
    if (-not $tag) { $out = & sbx create --no-input @size --name $name $Agent $path @mounts 2>&1 }
    if ($LASTEXITCODE -ne 0 -and (Test-AgentSandboxSignedOut $Agent $out)) { return }
    # sbx refuses a workspace that holds its own state: the home folder or anything above it.
    if ($LASTEXITCODE -ne 0 -and ($out | Out-String) -match 'overlaps Sandboxes configuration') {
        Write-AgentSandboxMessage 'X' "$path can't be a sandbox workspace: it holds sbx's own settings and credentials (your home folder, or a folder above it). Run $Agent from a project folder, or $Agent-local to run it on the host."
        return
    }
    if ($LASTEXITCODE -ne 0 -and $mounts.Count -gt 0) {
        # Earlier sessions are a convenience: a bad mount shouldn't stop the agent from starting.
        Write-AgentSandboxMessage '!' "Couldn't mount earlier sessions, starting without them: $out"
        Write-AgentSandboxMessage '!' "These mounts need sbx 0.51.0 or newer. Check with: sbx version. Upgrade with: winget upgrade Docker.sbx"
        & sbx rm --force $name *> $null
        $out = & sbx create --no-input @size --name $name $Agent $path 2>&1
    }
    if ($LASTEXITCODE -ne 0) {
        Write-AgentSandboxMessage 'X' "Couldn't create $name"
        Write-AgentSandboxOutput $out -Failed
        return
    }
    Write-AgentSandboxOutput $out
    if (-not $tag) { $rebuildKit = Get-AgentSandboxKit $out }

    try {
        Invoke-AgentSandboxImagePrune
        if (-not (Initialize-AgentSandbox $name)) { return }
        # The current template, not $tag: another window may have rebuilt it since.
        if ($tag -and $script:AgentSandboxAgentUpdated -and
            -not "$(Get-AgentSandboxTemplateCurrent $Agent)".EndsWith("-$(Get-AgentSandboxToday)")) { $rebuildKit = $kit }
        # After setup, so the build's install doesn't slow this one's.
        Invoke-AgentSandboxTemplateRebuild $Agent $rebuildKit $hadTag

        # `sbx exec`, not `sbx run`: run always adds --dangerously-skip-permissions, which overrides
        # the permission mode set in settings.json. exec runs exactly the command we give it.
        $tty = if ([Console]::IsInputRedirected -or [Console]::IsOutputRedirected) { '-i' } else { '-it' }
        & sbx exec $tty $name bash "$($script:AgentSandboxStage)/launch.sh" --agent $Agent @AgentArgs
    }
    finally {
        Complete-AgentSandbox $name
    }
}

function Test-AgentSandboxDockerPlugin {
    # Whether Docker's CLI has plugin docker-$Name, by a look in the folders it loads plugins from
    # (not by running docker, which is slow and may start Docker Desktop).
    param([string]$Name)
    $config = if ($env:DOCKER_CONFIG) { $env:DOCKER_CONFIG } else { Join-Path $HOME '.docker' }
    $dirs = @((Join-Path $config 'cli-plugins'))
    foreach ($base in @($env:ProgramData, $env:ProgramFiles) | Where-Object { $_ }) { $dirs += Join-Path $base 'Docker' | Join-Path -ChildPath 'cli-plugins' }
    $dirs += '/usr/local/lib/docker/cli-plugins', '/usr/local/libexec/docker/cli-plugins', '/usr/lib/docker/cli-plugins',
             '/usr/libexec/docker/cli-plugins', '/Applications/Docker.app/Contents/Resources/cli-plugins'
    foreach ($d in $dirs) {
        foreach ($f in "docker-$Name.exe", "docker-$Name") {
            if (Test-Path -PathType Leaf (Join-Path $d $f)) { return $true }
        }
    }
    $false
}

function Test-AgentSandboxStub {
    # A stub that only says its agent isn't installed: VS Code puts one named copilot on PATH, in
    # a copilot-shim folder (on Linux through a link in /usr/bin). agent-sandbox.sh and both
    # installers treat it the same.
    param([string]$Path)
    $paths = @($Path)
    $item = Get-Item -LiteralPath $Path -ErrorAction SilentlyContinue
    if ($item -and $item.Target) { $paths += @($item.Target) }
    [bool]($paths | Where-Object { $_ -match '[\\/]copilot-shim[\\/]' })
}

function Get-AgentSandboxHostCommand {
    # The host command for an agent: the first of its row's host binaries that is installed, as
    # the binary's path followed by any arguments that go with it (as 'docker agent', which also
    # needs that Docker CLI plugin); $null if none is.
    param([string]$Agent)
    foreach ($alt in ($script:AgentSandboxAgents[$Agent].Host -split '\|')) {
        $words = @($alt -split ' ')
        if ($words[0] -eq 'docker' -and $words.Count -gt 1 -and -not (Test-AgentSandboxDockerPlugin $words[1])) { continue }
        $real = Get-Command $words[0] -CommandType Application -ErrorAction SilentlyContinue | Select-Object -First 1
        if ($real -and -not (Test-AgentSandboxStub $real.Source)) { return , (@($real.Source) + @($words | Select-Object -Skip 1)) }
    }
    return $null
}

function Invoke-AgentSandboxHost {
    # Run an agent's host command with the given arguments; fails like a missing command if none
    # of its host binaries is installed.
    param([string]$Agent, [object[]]$AgentArgs)
    $cmd = Get-AgentSandboxHostCommand $Agent
    if (-not $cmd) {
        $first = ($script:AgentSandboxAgents[$Agent].Host -split '\|')[0]
        Get-Command $first -CommandType Application -ErrorAction Stop | Out-Null
        # Only a stub (Test-AgentSandboxStub) is there: run it, so it says what's missing.
        $cmd = @($first)
    }
    $rest = @($cmd | Select-Object -Skip 1) + @($AgentArgs)
    & $cmd[0] @rest
}

function Invoke-AgentSandboxLocal {
    # What `<id>-local` runs: the agent's host binary, after any update. With none installed it only
    # says so: it never installs one.
    param([string]$Agent, [object[]]$AgentArgs)
    if (Test-AgentSandboxChanged) {
        . (Get-AgentSandboxWrapperFile)   # here, not in a helper: see Publish-AgentSandboxReload
        Publish-AgentSandboxReload
        Invoke-AgentSandboxLocal $Agent $AgentArgs
        return
    }
    if (-not (Get-AgentSandboxHostCommand $Agent)) {
        $row = $script:AgentSandboxAgents[$Agent]
        $run = if ($row.Defines) { $Agent } else { "agent-sandbox --agent $Agent" }
        $global:LASTEXITCODE = 127
        Write-Error "[X] $Agent isn't installed on this machine: no $($row.Host -replace '\|', ' or ') on your PATH. To run it in a sandbox instead: $run"
        return
    }
    Invoke-AgentSandboxHost $Agent $AgentArgs
}

function Invoke-AgentSandboxCommand {
    # What `<id>` runs: the same as agent-sandbox --agent <id>, or with
    # $env:AGENT_SANDBOX_NO_SANDBOX = '1' the host binary.
    param([string]$Agent, [object[]]$AgentArgs)
    if (Test-AgentSandboxChanged) {
        . (Get-AgentSandboxWrapperFile)   # here, not in a helper: see Publish-AgentSandboxReload
        Publish-AgentSandboxReload
        Invoke-AgentSandboxCommand $Agent $AgentArgs
        return
    }
    if ($env:AGENT_SANDBOX_NO_SANDBOX -eq '1') {
        Invoke-AgentSandboxHost $Agent $AgentArgs
        return
    }
    Invoke-AgentSandbox $Agent $AgentArgs
}

# `<id>` for each chosen agent whose row defines it: the same as agent-sandbox --agent <id>.
# `<id>-local` for each chosen agent: its host binary with the same arguments.
# An agent that isn't chosen keeps its plain command as the host binary. Defined here, not in a
# function, so they land in the scope that loads this file.
foreach ($agentSandboxId in $script:AgentSandboxAgents.Keys) {
    $agentSandboxRow = $script:AgentSandboxAgents[$agentSandboxId]
    Remove-Item "function:$agentSandboxId-local" -ErrorAction SilentlyContinue
    if (-not (Test-AgentSandboxChosen $agentSandboxId)) {
        Remove-Item "function:$agentSandboxId" -ErrorAction SilentlyContinue
        continue
    }
    if ($agentSandboxRow.Defines) {
        Set-Item "function:$agentSandboxId" ([scriptblock]::Create("Invoke-AgentSandboxCommand '$agentSandboxId' `$args"))
    }
    Set-Item "function:$agentSandboxId-local" ([scriptblock]::Create("Invoke-AgentSandboxLocal '$agentSandboxId' `$args"))
}
Remove-Variable agentSandboxId, agentSandboxRow -ErrorAction SilentlyContinue
Remove-Item function:opencode-remote-control -ErrorAction SilentlyContinue
if (Test-AgentSandboxChosen 'opencode') {
    Set-Item function:opencode-remote-control ([scriptblock]::Create('Invoke-AgentSandboxRemoteControl $args'))
}
# With OpenCode on the Claude subscription only.
Remove-Item function:opencode-claude-login -ErrorAction SilentlyContinue
if (Test-AgentSandboxSubscriptionOn 'opencode') {
    Set-Item function:opencode-claude-login ([scriptblock]::Create('Invoke-AgentSandboxClaudeLogin $args'))
}
