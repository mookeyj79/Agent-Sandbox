# =============================================================================
#  install.ps1: the install for Windows (see GLOSSARY.md).
#
#    & ([scriptblock]::Create((irm https://raw.githubusercontent.com/mookeyj79/Agent-Sandbox/main/install.ps1)))
#
#  or from a clone: powershell -ExecutionPolicy Bypass -File install.ps1
#  Runs in Windows PowerShell 5.1 or PowerShell 7.
#
#  First it asks which agents to choose (-Agents a,b chooses them instead, and
#  skips the question), so the rest needs no input. Then:
#
#    1. Windows Hypervisor Platform must be on; when it isn't, says how and stops
#    2. tools with winget: PowerShell 7, Git, the GitHub CLI and sbx
#    3. the clone: AGENT_SANDBOX_DIR, else the clone your shell already loads
#       the wrapper from (when it's still there), else ~\.agent-sandbox; cloned
#       when absent, fast-forwarded when not. Running this script from a clone
#       doesn't make that clone the install: set AGENT_SANDBOX_DIR to it for that.
#    4. sign-ins: gh auth login and sbx login, each only when not signed in
#    5. sandbox settings: sbx policy init balanced when there is no global
#       policy yet, and the github secret as the command 'gh auth token'
#       Then sbx's own settings, off by default: copying text to this machine's
#       clipboard, pasting images from it, and Claude's /remote-control. Every
#       sandbox gets them; -NoSbxSettings leaves them as they are.
#       Then the skills every sandbox gets (mookeyj79/Skills, mattpocock/skills), when
#       sbx is signed in; otherwise the first run of an agent installs them.
#    6. the wrapper in new shells: a marked block, with the chosen agents as
#       AGENT_SANDBOX_AGENTS, in Nowhere's local override
#       (~\.config\nowhere\local.ps1, with a 'goto as' bookmark) when Nowhere is
#       bootstrapped, else in PowerShell 7's profile, even when run from 5.1
#       (docs/adr/0003-install-is-nowhere-aware-not-nowhere-dependent.md)
#       With Nowhere, also an update module, ~\.config\nowhere\update.d\Agent-Sandbox.ps1,
#       so its Update-System updates the clone
#
#  Safe to re-run: a step that is already done is skipped, and the block is
#  rewritten in place, with the agents it holds asked about again. Steps 4 and 5 never stop the install: what they couldn't
#  do is listed at the end, with the commands to run. Anything else that fails
#  stops it with an error, without closing the window.
#
#  What each command prints goes to %LOCALAPPDATA%\agent-sandbox\install.log; -Debug
#  shows it on screen too (docs/adr/0006).
#
#  AGENT_SANDBOX_REPO points it at another remote. The tests move the home
#  folder and PowerShell 7's profile with AGENT_SANDBOX_HOME and
#  AGENT_SANDBOX_PROFILE, and set AGENT_SANDBOX_TTY to 'none' for no terminal
#  to ask in (any other value: there is one). Keep this file ASCII: 5.1 reads it as ANSI.
# =============================================================================
[CmdletBinding()]
param(
    # The agents to choose, replacing the current set, without asking: -Agents claude,opencode
    [string[]]$Agents,
    # Answer "Use your Claude subscription in OpenCode?" without asking: yes, or no
    [switch]$OpenCodeClaudeSubscription,
    [switch]$NoOpenCodeClaudeSubscription,
    # Leave sbx's clipboard and remote-control settings as they are
    [switch]$NoSbxSettings
)

$ErrorActionPreference = 'Stop'
$DebugPreference = 'SilentlyContinue'   # -Debug is ours, not every cmdlet's
$ShowOutput = [bool]$PSBoundParameters['Debug']

$Repo = $env:AGENT_SANDBOX_REPO
if (-not $Repo) { $Repo = 'https://github.com/mookeyj79/Agent-Sandbox.git' }
$InstallHome = $env:AGENT_SANDBOX_HOME
if (-not $InstallHome) { $InstallHome = $HOME }
$BeginMark = '# >>> agent-sandbox >>>'
$EndMark = '# <<< agent-sandbox <<<'
# The agents, in table order: id = host binary (the first of the row's host binaries). The
# wrappers hold the full table; tests/agents.tsv keeps all three in step.
$AgentTable = [ordered]@{ claude = 'claude'; opencode = 'opencode'; codex = 'codex'; copilot = 'copilot'; cursor = 'cursor-agent'
    devin = 'devin'; 'docker-agent' = 'docker-agent'; droid = 'droid'; kiro = 'kiro-cli' }
# Agents whose row defines no plain <id> command: on the host that name is their IDE's launcher.
$NoPlainCommand = @('cursor', 'kiro')
$SbxMin = [version]'0.51.0'
$Left = New-Object System.Collections.Generic.List[string]   # commands left for you, listed at the end

# --- Messages and the log ----------------------------------------------------------------
# [*] progress, [!] worth knowing, [X] failed, [?] waiting for you. Only the marker has a color,
# one of the terminal's own sixteen; with NO_COLOR there is none.
$Log = $null
function Write-LogText([string]$Text) { if ($Log) { try { [IO.File]::AppendAllText($Log, "$Text`r`n") } catch { $null = $_ } } }
function Write-Marker([string]$Sign, [string]$Color) {
    if ($env:NO_COLOR) { Write-Host "[$Sign]" -NoNewline } else { Write-Host "[$Sign]" -NoNewline -ForegroundColor $Color }
}
function Write-Step([string]$Message) { Write-LogText "[*] $Message"; Write-Marker '*' Green; Write-Host " $Message" }
function Write-InstallWarning([string]$Message) { Write-LogText "[!] $Message"; Write-Marker '!' Yellow; Write-Host " $Message" }
function Write-InstallError([string]$Message) { Write-LogText "[X] $Message"; Write-Marker 'X' Red; Write-Host " $Message" }
function Write-Question([string]$Message, [switch]$NoNewline) { Write-LogText "[?] $Message"; Write-Marker '?' Magenta; Write-Host " $Message" -NoNewline:$NoNewline }
# A throw, not an exit, which would close the window of someone who pasted the one line
# (PowerShell prints it, after the log's path)
function Exit-Install([string]$Message) { Write-LogText "[X] $Message"; Show-Log; throw "[X] $Message" }
# The last line of every install: where its log is
function Show-Log { if ($Log) { Write-Step "Log: $Log" } }

function Open-Log {
    # At 5 MB the log becomes install.log.1; .1 to .5 are kept. Without a log the install goes on.
    if (-not $env:LOCALAPPDATA) { return }
    $dir = Join-Path $env:LOCALAPPDATA 'agent-sandbox'
    $file = Join-Path $dir 'install.log'
    try {
        $null = New-Item -ItemType Directory -Force -Path $dir
        if ((Test-Path -LiteralPath $file) -and (Get-Item -LiteralPath $file).Length -ge 5MB) {
            foreach ($n in 4, 3, 2, 1) {
                if (Test-Path -LiteralPath "$file.$n") { Move-Item -LiteralPath "$file.$n" -Destination "$file.$($n + 1)" -Force }
            }
            Move-Item -LiteralPath $file -Destination "$file.1" -Force
        }
        [IO.File]::AppendAllText($file, "`r`n=== $(Get-Date -Format 'yyyy-MM-dd HH:mm:ss') install.ps1 ===`r`n")
        $file
    } catch { $null = $_ }
}
$Log = Open-Log

function Invoke-Quiet {
    # Runs a command with its output and errors captured as text. Windows PowerShell turns
    # redirected stderr into errors, which would stop the script, so errors don't stop here.
    param([scriptblock]$Command)
    $ErrorActionPreference = 'Continue'
    $global:LASTEXITCODE = 0
    $text = & $Command 2>&1 | ForEach-Object { "$_" } | Out-String
    [pscustomobject]@{ Output = $text; ExitCode = $global:LASTEXITCODE }
}

function Invoke-Run([string]$Text, [scriptblock]$Command, [switch]$Optional) {
    # One line for one command: "[*] <text>...done." What it prints goes to the log; when it fails,
    # its last 10 lines are shown too. $true when it worked. -Optional is for a command the install
    # goes on without: a [!], not an [X].
    $r = Invoke-Quiet $Command
    $lines = @($r.Output -split '\r?\n' | Where-Object { $_.Trim() } | ForEach-Object { "    $(($_ -split "`r")[-1])" })
    foreach ($l in $lines) { Write-LogText $l; if ($ShowOutput) { Write-Host $l } }
    if ($r.ExitCode -eq 0) { Write-Step "$Text...done."; return $true }
    if ($Optional) { Write-InstallWarning "$Text...failed (exit $($r.ExitCode))." } else { Write-InstallError "$Text...failed (exit $($r.ExitCode))." }
    $lines | Select-Object -Last 10 | ForEach-Object { Write-Host $_ }
    if ($Log) { Write-Host "    Log: $Log" }
    $false
}

function ConvertTo-Literal([string]$s) { "'" + $s.Replace("'", "''") + "'" }
function Test-Tool([string]$Name) { [bool](Get-Command $Name -ErrorAction SilentlyContinue) }

function Test-HostAgent([string]$Name) {
    # The agent's host binary is on PATH, and isn't a stub that only says the agent isn't
    # installed (VS Code's copilot, in a copilot-shim folder; agent-sandbox.ps1's
    # Test-AgentSandboxStub).
    $found = Get-Command $Name -ErrorAction SilentlyContinue | Select-Object -First 1
    if (-not $found) { return $false }
    $paths = @($found.Source)
    $item = if ($found.Source) { Get-Item -LiteralPath $found.Source -ErrorAction SilentlyContinue }
    if ($item -and $item.Target) { $paths += @($item.Target) }
    -not ($paths | Where-Object { $_ -match '[\\/]copilot-shim[\\/]' })
}

function ConvertTo-AgentSet {
    # The agents in $Answer (ids, and unless -IdsOnly their numbers too, separated by commas or
    # spaces), comma-separated in table order. Fails with .Bad, the first unknown entry, or with
    # .Bad empty when it names no agent.
    param([string]$Answer, [switch]$IdsOnly)
    $ids = @($AgentTable.Keys)
    $pick = @{}
    foreach ($item in ($Answer -split '[,\s]+')) {
        if (-not $item) { continue }
        $n = 0
        if (-not $IdsOnly -and [int]::TryParse($item, [ref]$n) -and $n -ge 1 -and $n -le $ids.Count) { $pick[$ids[$n - 1]] = $true }
        elseif ($ids -ccontains $item) { $pick[$item] = $true }
        else { return [pscustomobject]@{ Set = $null; Bad = $item } }
    }
    $set = @($ids | Where-Object { $pick[$_] }) -join ','
    [pscustomobject]@{ Set = $(if ($set) { $set } else { $null }); Bad = '' }
}
$agentList = @($AgentTable.Keys) -join ', '
$fromFlag = $PSBoundParameters.ContainsKey('Agents')
$chosen = $null
# Checked before any step runs, so a typo leaves nothing half done
if ($fromFlag) {
    $r = ConvertTo-AgentSet ($Agents -join ',') -IdsOnly
    if ($r.Bad) { Exit-Install "Unknown agent '$($r.Bad)' in -Agents; the agents are: $agentList" }
    if (-not $r.Set) { Exit-Install "-Agents needs at least one agent; the agents are: $agentList" }
    $chosen = $r.Set
}

function Add-RegistryPath {
    # winget puts new tools on the machine and user PATH; pick them up in this session too.
    $sep = [IO.Path]::PathSeparator
    foreach ($scope in 'Machine', 'User') {
        $value = [Environment]::GetEnvironmentVariable('Path', $scope)
        if (-not $value) { continue }
        foreach ($dir in ([Environment]::ExpandEnvironmentVariables($value) -split ';')) {
            if ($dir -and (($env:PATH -split $sep) -notcontains $dir)) { $env:PATH = $env:PATH + $sep + $dir }
        }
    }
}

function Install-WingetTool([string]$Command, [string]$Id) {
    if (Test-Tool $Command) { return }
    if (-not (Invoke-Run "Installing $Id" { winget install --id $Id --exact --silent --accept-package-agreements --accept-source-agreements })) {
        Exit-Install "winget couldn't install $Id; run: winget install --id $Id --exact, then re-run"
    }
    Add-RegistryPath
    if (-not (Test-Tool $Command)) { Exit-Install "$Id is installed, but $Command isn't on PATH yet; open a new terminal and re-run" }
}

# --- Platform -------------------------------------------------------------------------
if (-not (Test-Tool winget)) {
    Exit-Install "winget not found. Install App Installer from the Microsoft Store, or follow Setup by hand in docs/setup.md."
}

# --- Agents ---------------------------------------------------------------------------
# Where the block goes (step 6) decides where the current set is read from.
$nowhereLocal = Join-Path $InstallHome '.config/nowhere/local.ps1'
$pwshProfile = $env:AGENT_SANDBOX_PROFILE
if (-not $pwshProfile) {
    $pwshProfile = Join-Path ([Environment]::GetFolderPath('MyDocuments')) 'PowerShell\Microsoft.PowerShell_profile.ps1'
}
$nowhere = Test-Path -LiteralPath $nowhereLocal -PathType Leaf   # Nowhere's bootstrap creates it
if ($nowhere) {
    $target = $nowhereLocal
    $files = @($nowhereLocal, $pwshProfile)   # the profile is Nowhere's stub, which bootstrap rewrites
    Write-Step 'Nowhere found: loading the wrapper from its local override'
} else {
    $target = $pwshProfile
    $files = @($pwshProfile)
}

function Read-TextFile([string]$Path) {
    # The text, its lines (the last one without its newline), its newline and its encoding, so
    # a rewrite keeps a BOM, UTF-16 or CRLF the file already had.
    $text = ''
    $encoding = New-Object Text.UTF8Encoding($false)
    if (Test-Path -LiteralPath $Path) {
        $reader = New-Object IO.StreamReader($Path, $encoding, $true)
        try { $text = $reader.ReadToEnd(); $encoding = $reader.CurrentEncoding } finally { $reader.Dispose() }
    }
    $newline = if ($text -match '\r\n') { "`r`n" } elseif ($text -match '\n') { "`n" } else { [Environment]::NewLine }
    $lines = New-Object System.Collections.Generic.List[string]
    if ($text) {
        $lines.AddRange([string[]]($text -split '\r?\n'))
        if ($lines[$lines.Count - 1] -eq '') { $lines.RemoveAt($lines.Count - 1) }
    }
    [pscustomobject]@{ Text = $text; Lines = $lines; Newline = $newline; Encoding = $encoding }
}

function Get-OutsideBlock($Lines) {
    # Each line outside our block, with its line number. A block's first line
    # comes back too, marked .Block, so a rewrite can put the new block where it was.
    $end = $null
    for ($i = 0; $i -lt $Lines.Count; $i++) {
        if ($end) { if ($Lines[$i] -eq $end) { $end = $null }; continue }
        if ($Lines[$i] -eq $BeginMark) { $end = $EndMark }
        [pscustomobject]@{ Number = $i + 1; Text = $Lines[$i]; Block = [bool]$end }
    }
}

function Get-RecordedAgent([string]$Path) {
    # The set recorded in our block in the file, as written there; $null when there is none
    $inBlock = $false
    foreach ($l in (Read-TextFile $Path).Lines) {
        if ($l -eq $BeginMark) { $inBlock = $true; continue }
        if ($inBlock -and $l -eq $EndMark) { $inBlock = $false; continue }
        if ($inBlock -and $l -match '^\$env:AGENT_SANDBOX_AGENTS\s*=\s*(.*)$') { return $Matches[1].Trim().Trim("'", '"') }
    }
}
$recorded = Get-RecordedAgent $target

$tty = $env:AGENT_SANDBOX_TTY
$haveTerminal = if ($tty) { $tty -ne 'none' } else { [Environment]::UserInteractive -and -not [Console]::IsInputRedirected }
if ($fromFlag) {
    Write-Step "Agents: $chosen (from -Agents)"
} elseif ($haveTerminal) {
    # Ticked: the recorded set, else claude and the agents found on the host
    $ticked = $recorded
    if (-not $ticked) {
        $found = @('claude') + @($AgentTable.Keys | Where-Object { Test-HostAgent $AgentTable[$_] })
        $ticked = (ConvertTo-AgentSet ($found -join ',')).Set
    }
    Write-Question 'Which agents do you want? Each one gets a command that runs it in a sandbox.'
    $i = 0
    foreach ($id in $AgentTable.Keys) {
        $i++
        $mark = if ((",$ticked," -split ',') -ccontains $id) { 'x' } else { ' ' }
        $note = if (Test-HostAgent $AgentTable[$id]) { '  (installed here)' } else { '' }
        Write-Host "  [$mark] $i) $id$note"
    }
    while (-not $chosen) {
        Write-Host "    Numbers or ids, separated by commas (Enter keeps $ticked): " -NoNewline
        $answer = Read-Host
        if (-not "$answer".Trim()) { $chosen = $ticked; break }
        $r = ConvertTo-AgentSet $answer
        if ($r.Set) { $chosen = $r.Set }
        elseif ($r.Bad) { Write-InstallWarning "Unknown agent '$($r.Bad)'; the agents are: $agentList" }
        else { Write-InstallWarning 'Choose at least one agent' }
    }
    Write-Step "Agents: $chosen"
} else {
    $chosen = if ($recorded) { $recorded } else { 'claude' }
    Write-Step "Agents: keeping $chosen (no terminal to ask in; choose them with -Agents id,id...)"
}

function Write-NoPlainCommand {
    # Say which chosen agents get no plain <id> command, and how to run them instead.
    foreach ($id in $NoPlainCommand) {
        if ((",$chosen," -split ',') -ccontains $id) {
            Write-Step "$id has no plain '$id' command, which stays your IDE's; run it with: agent-sandbox --agent $id (or $id-local on this machine)"
        }
    }
}
Write-NoPlainCommand

# Claude subscription in OpenCode: asked once when both claude and opencode are chosen (the
# switches answer it instead); the current value is the default. Without a terminal or a switch,
# or with only one of them chosen, the current value is kept.
function Get-RecordedSubscription([string]$Path) {
    $inBlock = $false
    foreach ($l in (Read-TextFile $Path).Lines) {
        if ($l -eq $BeginMark) { $inBlock = $true; continue }
        if ($inBlock -and $l -eq $EndMark) { $inBlock = $false; continue }
        if ($inBlock -and $l -match '^\$env:AGENT_SANDBOX_OPENCODE_CLAUDE_SUBSCRIPTION\s*=\s*(.*)$') { return $Matches[1].Trim().Trim("'", '"') }
    }
}
if ($OpenCodeClaudeSubscription) { $subscription = $true }
elseif ($NoOpenCodeClaudeSubscription) { $subscription = $false }
else {
    $subscription = (Get-RecordedSubscription $target) -eq '1'
    $both = (($chosen -split ',') -ccontains 'claude') -and (($chosen -split ',') -ccontains 'opencode')
    if ($both -and $haveTerminal) {
        $hint = if ($subscription) { 'Y/n' } else { 'y/N' }
        while ($true) {
            Write-Question "Use your Claude subscription in OpenCode? [$hint] " -NoNewline
            $answer = "$(Read-Host)".Trim()
            if (-not $answer) { break }
            if ($answer -match '^(y|yes)$') { $subscription = $true; break }
            if ($answer -match '^(n|no)$') { $subscription = $false; break }
            Write-InstallWarning 'Answer y or n'
        }
    }
}

# --- 1. Windows Hypervisor Platform ---------------------------------------------------
$feature = Get-CimInstance -ClassName Win32_OptionalFeature -Filter "Name='HypervisorPlatform'"
if (-not $feature -or $feature.InstallState -ne 1) {
    Exit-Install "Windows Hypervisor Platform is off, and sbx needs it. From an elevated PowerShell run: Enable-WindowsOptionalFeature -Online -FeatureName HypervisorPlatform -All ; then reboot and re-run."
}

# --- 2. Tools -------------------------------------------------------------------------
if ($PSVersionTable.PSVersion.Major -lt 7) { Install-WingetTool pwsh Microsoft.PowerShell }
Install-WingetTool git Git.Git
Install-WingetTool gh GitHub.cli
Install-WingetTool sbx Docker.sbx
$sbxVersion = (Invoke-Quiet { sbx version }).Output
if ($sbxVersion -match '(\d+\.\d+\.\d+)' -and [version]$Matches[1] -lt $SbxMin) {
    Write-InstallWarning "sbx $($Matches[1]) is older than $SbxMin, which the wrappers need; update it (README: Updating)"
}

function Expand-HomePath([string]$Path) {
    # A path from a hand-written line, with a leading ~, $HOME, ${HOME}, $env:USERPROFILE or $env:HOME expanded
    foreach ($prefix in '~', '$HOME', '${HOME}', '$env:USERPROFILE', '$env:HOME') {
        if ($Path.StartsWith($prefix + '\') -or $Path.StartsWith($prefix + '/')) { return $InstallHome + $Path.Substring($prefix.Length) }
    }
    $Path
}
$handLoadPattern = '^\s*\.\s+(.*agent-sandbox\.ps1)\S*\s*(#.*)?$'

# --- 3. The clone ---------------------------------------------------------------------
function Get-LoadedClone {
    # The clone a loaded wrapper's line names, when that clone is still there: our block's line
    # in $target first, then a line of your own in any of $files. $null when there is none.
    $inBlock = $false
    foreach ($l in (Read-TextFile $target).Lines) {
        if ($l -eq $BeginMark) { $inBlock = $true; continue }
        if ($inBlock -and $l -eq $EndMark) { break }
        if ($inBlock -and $l -match '^\.\s+(.*)$') {
            $p = $Matches[1].Trim().Trim("'", '"').Replace("''", "'")
            if (Test-Path -LiteralPath $p -PathType Leaf) { return Split-Path -Parent $p }
            break
        }
    }
    foreach ($f in $files) {
        foreach ($line in (Get-OutsideBlock (Read-TextFile $f).Lines)) {
            if ($line.Block -or $line.Text -notmatch $handLoadPattern) { continue }
            $p = Expand-HomePath $Matches[1].Trim().Trim("'", '"')
            if (Test-Path -LiteralPath $p -PathType Leaf) { return Split-Path -Parent $p }
        }
    }
}
$full = { param($x) [IO.Path]::GetFullPath($x).TrimEnd('\', '/') }
$self = if ($PSCommandPath) { Split-Path -Parent $PSCommandPath } else { $null }
if ($env:AGENT_SANDBOX_DIR) {
    $Dir = $env:AGENT_SANDBOX_DIR
} else {
    $Dir = Get-LoadedClone
    if ($Dir) {
        Write-Step "Keeping the clone your shell loads, at $Dir (set AGENT_SANDBOX_DIR to move it)"
    } else {
        $Dir = Join-Path $InstallHome '.agent-sandbox'
    }
}
if ($self -and (Test-Path -LiteralPath $Dir -PathType Container) -and
    (& $full (Resolve-Path -LiteralPath $Dir).ProviderPath) -eq (& $full $self)) {
    Write-Step "Using the clone at $Dir, which this script runs from"   # yours to update, maybe on a branch
} elseif (Test-Path -LiteralPath (Join-Path $Dir '.git')) {
    if (-not (Invoke-Run "Updating $Dir" { git -C $Dir pull --ff-only })) { Exit-Install "Couldn't fast-forward $Dir; sort it out by hand, then re-run" }
} elseif (Test-Path -LiteralPath $Dir) {
    Exit-Install "$Dir exists and isn't a git clone; move it or set AGENT_SANDBOX_DIR, then re-run"
} else {
    if (-not (Invoke-Run "Downloading Agent-Sandbox to $Dir" { git clone $Repo $Dir })) { Exit-Install 'git clone failed; fix the error above and re-run' }
}
$Dir = (Resolve-Path -LiteralPath $Dir).ProviderPath
$Wrapper = Join-Path $Dir 'agent-sandbox.ps1'
if (-not (Test-Path -LiteralPath $Wrapper)) { Exit-Install "$Dir has no agent-sandbox.ps1; is it an Agent-Sandbox clone?" }

# --- 4. Sign-ins ----------------------------------------------------------------------
if ((Invoke-Quiet { gh auth status }).ExitCode -eq 0) {
    Write-Step 'GitHub: signed in'
} else {
    Write-Question 'GitHub needs you to sign in (gh auth login)'
    $global:LASTEXITCODE = 0
    gh auth login
    if ($LASTEXITCODE -ne 0) { Write-InstallWarning "gh auth login didn't finish" }
}
$ghOk = (Invoke-Quiet { gh auth status }).ExitCode -eq 0
if (-not $ghOk) { $Left.Add('gh auth login') }

# sbx has no status command; sbx diagnose reports both the sign-in and the global policy.
function Get-SbxDiagnosis { (Invoke-Quiet { sbx diagnose }).Output }
$authPattern = '(?m)Authentication\s+\S+\s+authenticated\s*$'
$policyPattern = '(?m)Global network policy\s+\S+\s+initialized\s*$'

$diagnosis = Get-SbxDiagnosis
if ($diagnosis -match $authPattern) {
    Write-Step 'Docker: signed in'
} else {
    Write-Question 'Docker needs you to sign in (sbx login)'
    $global:LASTEXITCODE = 0
    sbx login
    if ($LASTEXITCODE -eq 0) { $diagnosis = Get-SbxDiagnosis } else { Write-InstallWarning "sbx login didn't finish" }
}

# --- 5. Sandbox settings --------------------------------------------------------------
$secretCmd = "sbx secret set github --command 'gh auth token' -f"
if ($diagnosis -notmatch $authPattern) {
    $Left.Add('sbx login')
    $Left.Add('sbx policy init balanced   # skip it if sbx diagnose says the global network policy is initialized')
    $Left.Add($secretCmd)
} else {
    if ($diagnosis -match $policyPattern) {
        Write-Step 'Network policy: already set'
    } else {
        if (-not (Invoke-Run 'Setting the network policy' { sbx policy init balanced --no-input } -Optional)) { $Left.Add('sbx policy init balanced') }
    }
    if ($ghOk) {
        # Stored as a command, so sbx reads the current token itself and a new token needs nothing.
        if (-not (Invoke-Run 'Giving sandboxes GitHub access' { sbx secret set github --command 'gh auth token' -f --no-input } -Optional)) { $Left.Add($secretCmd) }
    } else {
        $Left.Add("$secretCmd   # after gh auth login")
    }
}

# sbx's own settings, for every sandbox on this machine; they don't need the sign-in.
if ($NoSbxSettings) {
    Write-Step 'sbx settings: left as they are (-NoSbxSettings)'
} else {
    foreach ($key in 'clipboard.textCopy', 'clipboard.imagePaste', 'claude.remoteControl') {
        if (-not (Invoke-Run "Turning on the sbx setting $key" { sbx settings set $key true --no-input } -Optional)) { $Left.Add("sbx settings set $key true") }
    }
}

# The skills, through the wrapper's own skill sync, so the list of repos and the record of what's
# installed stay in one place. It reports a failed install itself, and each run of an agent
# retries it. In a PowerShell 7 of its own: the wrapper needs 7, and this may be 5.1.
if ($diagnosis -match $authPattern) {
    Write-Step 'Installing the skills for sandboxes (mookeyj79/Skills, mattpocock/skills)'
    $pwsh = if ($PSVersionTable.PSVersion.Major -ge 7) { (Get-Process -Id $PID).Path } else { 'pwsh' }
    $sync = ". $(ConvertTo-Literal $Wrapper); Sync-AgentSandboxSkill"
    $env:_AGENT_SANDBOX_LOG = $Log
    $r = Invoke-Quiet { & $pwsh -NoProfile -NonInteractive -Command $sync }
    $env:_AGENT_SANDBOX_LOG = $null
    if ($r.Output.Trim()) { Write-Host $r.Output.TrimEnd() }
    if ($r.ExitCode -ne 0) { Write-InstallWarning "Couldn't install the skills; the first run of an agent tries again" }
}

# --- 6. The wrapper in new shells -----------------------------------------------------
function Test-SameClone([string]$Path) {
    $d = Split-Path -Parent (Expand-HomePath $Path)
    if (-not $d -or -not (Test-Path -LiteralPath $d)) { return $false }
    (& $full (Resolve-Path -LiteralPath $d).ProviderPath) -eq (& $full $Dir)
}

$loaded = $false
$loadedAt = 0
foreach ($f in $files) {
    foreach ($line in (Get-OutsideBlock (Read-TextFile $f).Lines)) {
        if ($line.Block -or $line.Text -notmatch $handLoadPattern) { continue }
        $path = $Matches[1].Trim().Trim("'", '"')
        if (-not (Test-SameClone $path)) {
            Exit-Install "$f already loads a wrapper from another clone ($path, line $($line.Number)). Remove that line, or re-run with AGENT_SANDBOX_DIR set to that clone."
        }
        if ($f -eq $target) {
            $loaded = $true
            if (-not $loadedAt) { $loadedAt = $line.Number }
        } else {
            Write-InstallWarning "$f also loads the wrapper (line $($line.Number)). Nowhere's bootstrap rewrites that file, so the line will be lost then; the local override loads it now, so remove that line."
        }
    }
}

$body = New-Object System.Collections.Generic.List[string]
$body.Add('$env:AGENT_SANDBOX_AGENTS = ' + (ConvertTo-Literal $chosen))   # read by the wrapper as it loads, so before it
if ($subscription) { $body.Add('$env:AGENT_SANDBOX_OPENCODE_CLAUDE_SUBSCRIPTION = ''1''') }
if ($loaded) {
    Write-Step "$target already loads the wrapper; leaving that line as it is"
} else {
    $body.Add('. ' + (ConvertTo-Literal $Wrapper))
}
if ($nowhere) {
    $body.Add('if ($NowhereGotoBookmarks -isnot [hashtable]) { $NowhereGotoBookmarks = @{} }')
    $body.Add('$NowhereGotoBookmarks[''as''] = ' + (ConvertTo-Literal $Dir))
}
$block = [string[]](@($BeginMark, "# Written by Agent-Sandbox's install.ps1; re-running it rewrites this block.") + $body + @($EndMark))

# Replace our block in the file with $block, where the first one was. When the wrapper is
# loaded by a line of your own, the block goes just above that line instead, so the agent set
# is read first; with neither, it goes at the end after a blank line.
$file = Read-TextFile $target
$kept = New-Object System.Collections.Generic.List[string]
$placed = $false
foreach ($line in (Get-OutsideBlock $file.Lines)) {
    if (-not $placed -and (($line.Block -and -not $loadedAt) -or $line.Number -eq $loadedAt)) { $kept.AddRange($block); $placed = $true }
    if (-not $line.Block) { $kept.Add($line.Text) }
}
if (-not $placed) {
    if ($kept.Count -and $kept[$kept.Count - 1] -ne '') { $kept.Add('') }
    $kept.AddRange($block)
}
$new = if ($kept.Count) { ($kept -join $file.Newline) + $file.Newline } else { '' }
if ($new -ceq $file.Text) {
    Write-Step "${target}: already up to date"
} else {
    $parent = Split-Path -Parent $target
    if (-not (Test-Path -LiteralPath $parent)) { New-Item -ItemType Directory -Force -Path $parent | Out-Null }
    [IO.File]::WriteAllText($target, $new, $file.Encoding)
    Write-Step "${target}: wrapper block written"
}

# Nowhere's Update-System runs each .ps1 in update.d and shows its file name. The work is the
# wrapper's; a file there that isn't ours stays as it is.
if ($nowhere) {
    $file = Join-Path $InstallHome '.config/nowhere/update.d/Agent-Sandbox.ps1'
    $module = @(
        "# Written by Agent-Sandbox's install.ps1; re-running it rewrites this file."
        "# Nowhere's Update-System runs it to update the clone: 0 updated, 100 already the latest,"
        '# 101 not installed.'
        "`$wrapper = $(ConvertTo-Literal $Wrapper)"
        'if (-not (Test-Path -LiteralPath $wrapper)) { exit 101 }'
        '. $wrapper'
        'exit (Invoke-AgentSandboxUpdateModule)'
    ) -join "`r`n"
    $module += "`r`n"
    $old = if (Test-Path -LiteralPath $file) { [IO.File]::ReadAllText($file) } else { $null }
    if ($null -ne $old -and $old -notmatch "(?m)^# Written by Agent-Sandbox's install") {
        Write-InstallWarning "$file isn't the install's, so it was left alone. To have Update-System update Agent-Sandbox, move it away and run the install again"
    } elseif ($old -ceq $module) {
        Write-Step "${file}: already up to date"
    } else {
        New-Item -ItemType Directory -Force -Path (Split-Path -Parent $file) | Out-Null
        [IO.File]::WriteAllText($file, $module, (New-Object Text.UTF8Encoding($true)))   # a BOM, for a path with accents
        Write-Step "Nowhere's Update-System now updates Agent-Sandbox too"
    }
}

# --- Done -----------------------------------------------------------------------------
Write-Step "Agent-Sandbox is installed in $Dir"
$login = if (($chosen -split ',') -ccontains 'claude') { ' Inside Claude, run /login once.' } else { '' }
# What to run first: the first chosen agent with a plain <id> command; for IDE launchers alone,
# the entry point, as their plain name opens the IDE.
$first = @($chosen -split ',' | Where-Object { $NoPlainCommand -notcontains $_ })[0]
if (-not $first) { $first = "agent-sandbox --agent $(($chosen -split ',')[0])" }
Write-Step 'Left to do:'
foreach ($c in $Left) { Write-Host "    Run: $c" }
Write-Host "    Open a new PowerShell 7 window (pwsh), cd into a project and run $first.$login"
if ($subscription) { Write-Host '    Log in to Claude for OpenCode: docs/opencode.md, "Claude subscription"' }
Show-Log
