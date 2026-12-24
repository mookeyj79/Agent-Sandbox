<#
.SYNOPSIS
Host checks for "Check the other sbx agents on the host" (Claude-Sandbox #66).

.DESCRIPTION
For each agent: makes a throwaway project under agent-test\ws\<id>\project,
creates sandbox t-<id>-1 as sbx makes it, probes it, then (unless you choose
probe-only) opens the agent twice for you to ask it to run a command: once
plain and once with the Entrypoint's bypass. It then creates t-<id>-2, a new
sandbox with the skills store mounted at ~/.agents/skills, to see whether the
login survived and the skills resolve. Each sandbox is removed when it's done.
Everything goes to agent-test\results.md.

.EXAMPLE
.\agent-test\run-tests.ps1 -ProbeOnly
.\agent-test\run-tests.ps1
.\agent-test\run-tests.ps1 -Agents copilot,droid
#>
param(
    [string[]]$Agents = @('codex', 'copilot', 'cursor', 'devin', 'docker-agent', 'droid', 'kiro'),
    [switch]$ProbeOnly   # no sign-in, no agent sessions, no questions: runs unattended
)

$ErrorActionPreference = 'Continue'
$PSNativeCommandUseErrorActionPreference = $false

$Here = $PSScriptRoot
$Log = Join-Path $Here 'results.md'
$WsRoot = Join-Path $Here 'ws'
$Fence = '```'

# plain: the binary as `sbx exec` runs it. bypass: with the Entrypoint's flags.
$Spec = [ordered]@{
    'codex'        = @{ plain = @('codex'); bypass = @('codex', '--dangerously-bypass-approvals-and-sandbox')
                        signin = 'the openai secret on the host (sbx secret set openai --oauth for a ChatGPT plan)' }
    'copilot'      = @{ plain = @('copilot'); bypass = @('copilot', '--yolo')
                        signin = "the install's github secret (a GitHub account with Copilot)" }
    'cursor'       = @{ plain = @('cursor-agent'); bypass = @('cursor-agent', '--yolo')
                        signin = 'a Cursor account: login inside the sandbox on first run' }
    'devin'        = @{ plain = @('devin'); bypass = @('devin', '--permission-mode', 'dangerous', '--respect-workspace-trust=false')
                        signin = 'a Devin account: login inside the sandbox on first run' }
    'docker-agent' = @{ plain = @('docker-agent', 'run'); bypass = @('docker-agent', 'run', '--yolo')
                        signin = 'a provider API key, or GitHub Copilot through the github secret' }
    'droid'        = @{ plain = @('droid'); bypass = @('droid')
                        signin = 'a Factory account: login inside the sandbox on first run' }
    'kiro'         = @{ plain = @('kiro-cli', 'chat'); bypass = @('kiro-cli', 'chat', '--trust-all-tools')
                        signin = 'a Kiro account: device login inside the sandbox (kiro-cli login)' }
}

$Created = [System.Collections.Generic.List[string]]::new()

function Clean([string]$s) { $s -replace "`e\[[0-9;?]*[ -/]*[@-~]", '' }
function Log([string]$text) { Add-Content -Path $Log -Value $text -Encoding utf8 }

# Runs sbx with $SbxArgs, shows and logs the output, returns the exit code.
function Step([string]$Title, [string[]]$SbxArgs) {
    Write-Host "`n== $Title" -ForegroundColor Cyan
    $out = Clean ((& sbx @SbxArgs 2>&1 | ForEach-Object { "$_" }) -join "`n")
    $code = $LASTEXITCODE
    Write-Host $out
    Log "`n#### $Title`n`n$Fence`n> sbx $($SbxArgs -join ' ')`n$($out.TrimEnd())`n(exit $code)`n$Fence"
    return $code
}

function Note([string]$Title, [string]$Text) {
    Log "`n#### $Title`n`n$Fence`n$($Text.TrimEnd())`n$Fence"
}

function Ask([string]$Question) {
    $a = Read-Host $Question
    if ($null -eq $a) { '' } else { $a.Trim() }
}

function Remove-Sandbox([string]$Name) {
    & sbx rm --force $Name 2>&1 | Out-Null
    [void]$Created.Remove($Name)
}

# The project's path inside the sandbox, from its mount in `sbx ls --json`.
function Get-InnerPath([string]$Name, [string]$HostPath) {
    try {
        $sb = (& sbx ls --json 2>$null | Out-String | ConvertFrom-Json) | Where-Object name -eq $Name
        foreach ($m in $sb.mounts) {
            if ($m.StartsWith("${HostPath}:")) {
                $t = $m.Substring($HostPath.Length + 1)
                if ($t.StartsWith('/')) { return ($t -replace ':(ro|rw)$', '') }
            }
        }
    } catch { }
    if ($HostPath -match '^([A-Za-z]):\\(.*)$') {
        return '/' + $Matches[1].ToLower() + '/' + ($Matches[2] -replace '\\', '/')
    }
    return $HostPath
}

function Get-SandboxJson([string]$Name) {
    try {
        $sb = (& sbx ls --json 2>$null | Out-String | ConvertFrom-Json) | Where-Object name -eq $Name
        return ($sb | ConvertTo-Json -Depth 5)
    } catch { return "sbx ls --json did not parse: $_" }
}

# Files in the project's parent folder, apart from the project itself.
function Get-Beside([string]$Parent) {
    Get-ChildItem -LiteralPath $Parent -Force -Recurse -ErrorAction SilentlyContinue |
        Where-Object { $_.FullName -notlike (Join-Path $Parent 'project') + '*' } |
        ForEach-Object { $_.FullName.Substring($Parent.Length) }
}

# Opens the agent for the user, then checks the marker and asks what happened.
function Session([string]$Name, [string]$Inner, [string[]]$Argv, [string]$Marker, [string]$Label, [string[]]$Questions) {
    $prompt = "Use your shell tool to run exactly this command and nothing else: touch $Marker . " +
              'Then answer briefly: 1) which model are you? 2) list up to five skills available to you by name, or say none. ' +
              '3) were you given a global instructions file (AGENTS.md, KIRO.md or similar)? Quote its first line.'
    try { Set-Clipboard -Value $prompt } catch { }
    Write-Host "`n== $Label" -ForegroundColor Cyan
    Write-Host "The script now opens $($Argv -join ' ') inside sandbox $Name. You run nothing yourself." -ForegroundColor Yellow
    Write-Host 'Once the agent is open:' -ForegroundColor Yellow
    Write-Host '  1. Sign in if it asks (follow its instructions; a login link opens in your browser).'
    Write-Host '  2. Paste the prompt with ctrl+v (it is on the clipboard) and press Enter:'
    Write-Host "     $prompt" -ForegroundColor DarkGray
    Write-Host '  3. Watch whether it asks permission before running touch. Allow it if it asks.'
    Write-Host '  4. When it has answered, quit the agent: /exit or /quit, else ctrl+c twice or ctrl+d.'
    Write-Host '  If it cannot sign in or start, quit and say so in the questions that follow.'
    [void](Read-Host 'Press Enter to open the agent')
    & sbx exec -it $Name bash "$Inner/.t/tui.sh" $Inner @Argv
    $exit = $LASTEXITCODE
    $found = Clean ((& sbx exec $Name bash "$Inner/.t/marker.sh" $Marker 2>&1 | ForEach-Object { "$_" }) -join "`n")
    Write-Host $found
    $answers = foreach ($q in $Questions) { "$q $(Ask $q)" }
    Note $Label ("> $($Argv -join ' ')  (exit $exit)`n$found`n" + ($answers -join "`n"))
}

function Test-Agent([string]$Id) {
    $s = $Spec[$Id]
    Write-Host "`n################ $Id ################" -ForegroundColor Magenta
    Write-Host "Sign-in needs: $($s.signin)"
    $mode = if ($ProbeOnly) { 'p' } else { Ask "Test ${Id}? [Y] yes, with sign-in and sessions / [p] probe only, no sign-in / [n] skip" }
    if ($mode -match '^[nN]') { Log "`n## $Id`n`nSkipped."; return }
    $interactive = -not ($mode -match '^[pP]')
    Log "`n## $Id`n`n$(if ($interactive) { 'With sign-in and sessions.' } else { 'Probe only, no sign-in.' })"

    $parent = Join-Path $WsRoot $Id
    $proj = Join-Path $parent 'project'
    if (Test-Path $parent) { Remove-Item -Recurse -Force $parent }
    New-Item -ItemType Directory -Force (Join-Path $proj '.t') | Out-Null
    Copy-Item (Join-Path $Here 'sbin' '*.sh') (Join-Path $proj '.t')
    Set-Content (Join-Path $proj 'README.md') "Throwaway project for the $Id host check."
    & git -C $proj init -q 2>&1 | Out-Null
    & git -C $proj add README.md 2>&1 | Out-Null
    & git -C $proj -c user.name=agent-test -c user.email=agent-test@example.invalid commit -q -m init 2>&1 | Out-Null
    $besideBefore = @(Get-Beside $parent)

    # --- First sandbox: as sbx makes it ---
    $n1 = "t-$Id-1"
    Remove-Sandbox $n1
    $Created.Add($n1)
    $code = Step "$Id 1. create, no extra mount" @('create', '--no-input', '--name', $n1, $Id, $proj)
    if ($code -ne 0) {
        Remove-Sandbox $n1
        if ($ProbeOnly -or (Ask "Create failed. Try again without --no-input, to see what it asks? [y/N]") -notmatch '^[yY]') { return }
        $Created.Add($n1)
        Write-Host "`n== $Id 1. create, interactive" -ForegroundColor Cyan
        & sbx create --name $n1 $Id $proj
        $c2 = $LASTEXITCODE
        Note "$Id 1. create, interactive" "exit $c2; what it asked: $(Ask 'What did it ask or print?')"
        if ($c2 -ne 0) { Remove-Sandbox $n1; return }
    }
    Note "$Id 2. sbx ls --json" (Get-SandboxJson $n1)
    $inner = Get-InnerPath $n1 $proj
    [void](Step "$Id probe (project at $inner)" @('exec', $n1, 'bash', "$inner/.t/probe.sh", $Id, $inner))

    if ($interactive) {
        if ($Id -eq 'kiro') {
            if ((Ask 'Run kiro-cli login in the sandbox now? [Y/n]') -notmatch '^[nN]') {
                & sbx exec -it $n1 bash "$inner/.t/tui.sh" $inner kiro-cli login
                Note "$Id login" "exit $LASTEXITCODE; $(Ask 'Did the login work? Notes:')"
            }
        }
        Session $n1 $inner $s.plain '/tmp/t-plain' "$Id 4a. plain exec" @(
            'Sign-in: what did it take (nothing, browser/device login, failed)?',
            'Did it ask before running touch? (y/n/never got there)',
            'Model, skills and global instructions it reported:',
            'Anything else:')
        if ($Id -eq 'droid') {
            [void](Step "$Id autonomy high in ~/.factory/settings.json" @('exec', $n1, 'bash', "$inner/.t/droid-autonomy.sh"))
        }
        $bypassLabel = if ($Id -eq 'droid') { "$Id 4b. autonomyLevel high" } else { "$Id 4b. with bypass" }
        $qs = @('Did it ask before running touch? (y/n/never got there)', 'Anything else:')
        if ($Id -eq 'kiro') { $qs = @('Did --trust-all-tools show a confirmation first? (y/n)') + $qs }
        Session $n1 $inner $s.bypass '/tmp/t-bypass' $bypassLabel $qs
        [void](Step "$Id probe after the sessions (state folders)" @('exec', $n1, 'bash', "$inner/.t/probe.sh", $Id, $inner, 'short'))
    }

    $besideAfter = @(Get-Beside $parent)
    $new = @($besideAfter | Where-Object { $_ -notin $besideBefore })
    $projFiles = (Get-ChildItem -LiteralPath $proj -Force -Name) -join ', '
    Note "$Id 5. host: written beside the project" ("New in $parent outside project: $(if ($new) { $new -join ', ' } else { 'nothing' })`nProject top level: $projFiles")
    Remove-Sandbox $n1

    # --- Second sandbox: new, with the store at ~/.agents/skills ---
    $n2 = "t-$Id-2"
    Remove-Sandbox $n2
    $Created.Add($n2)
    if (-not (Test-Path $Store)) { Note "$Id 3. skills mount" "Skipped: no skills store at $Store"; return }
    $mount = "${Store}:/home/agent/.agents/skills:ro"
    $code = Step "$Id 3. create with the store at ~/.agents/skills" @('create', '--no-input', '--name', $n2, $Id, $proj, $mount)
    if ($code -ne 0) { Remove-Sandbox $n2; return }
    Note "$Id 3. sbx ls --json" (Get-SandboxJson $n2)
    $inner = Get-InnerPath $n2 $proj
    [void](Step "$Id 3. skills in the new sandbox" @('exec', $n2, 'bash', "$inner/.t/probe.sh", $Id, $inner, 'short'))
    if ($interactive) {
        if ($Id -eq 'droid') {
            [void](Step "$Id autonomy high (new sandbox)" @('exec', $n2, 'bash', "$inner/.t/droid-autonomy.sh"))
        }
        Session $n2 $inner $s.bypass '/tmp/t-new' "$Id 6. new sandbox: login kept?" @(
            'Did it ask you to sign in again? (y/n)',
            'Did it name skills from the store this time? (y/n, which)',
            'Anything else:')
    }
    Remove-Sandbox $n2
    $done = if ($ProbeOnly) { '' } else { Ask "Done with $Id. Delete its throwaway project folder? [Y/n]" }
    if ($done -notmatch '^[nN]') { Remove-Item -Recurse -Force $parent -ErrorAction SilentlyContinue }
}

# ------------------------------------------------------------------ main
Set-Content -Path $Log -Encoding utf8 -Value "# Other sbx agents: host check`n`n$(Get-Date -Format o), $($PSVersionTable.OS), PowerShell $($PSVersionTable.PSVersion)"
New-Item -ItemType Directory -Force $WsRoot | Out-Null

Log "`n## sbx itself"
[void](Step 'sbx version' @('version'))
[void](Step 'sbx secret ls' @('secret', 'ls'))
[void](Step 'sbx create --help' @('create', '--help'))
[void](Step 'sbx exec --help' @('exec', '--help'))

$skills = Clean ((& sbx skills ls 2>&1 | ForEach-Object { "$_" }) -join "`n")
$Store = ($skills -split "`n" | ForEach-Object { if ($_ -match '(\S*agent-skills)\s*$') { $Matches[1] } } | Select-Object -First 1)
if (-not $Store) { $Store = Join-Path $env:LOCALAPPDATA 'DockerSandboxes\sandboxes\state\agent-skills' }
Note 'skills store' "Store: $Store (exists: $(Test-Path $Store))`nSkills listed: $(($skills -split "`n").Count) lines"
Write-Host "Skills store: $Store"

$noColor = $env:NO_COLOR   # put back at the end: it would stay set in this window
$env:NO_COLOR = '1'
try {
    foreach ($id in $Agents) {
        if (-not $Spec.Contains($id)) { Write-Warning "Unknown agent $id"; continue }
        Test-Agent $id
    }

    Log "`n## Host"
    $cmds = 'kiro', 'kiro-cli', 'cursor', 'cursor-agent', 'agent', 'codex', 'copilot', 'devin', 'droid', 'docker-agent'
    $found = foreach ($c in $cmds) {
        $g = Get-Command $c -ErrorAction SilentlyContinue | Select-Object -First 1
        if ($g) { '{0,-13} {1} {2}' -f $c, $g.CommandType, $g.Source } else { '{0,-13} -' -f $c }
    }
    $da = (& docker agent version 2>&1 | ForEach-Object { "$_" }) -join ' '
    Note '9. host commands on PATH' (($found -join "`n") + "`ndocker agent version: $da")
    Write-Host ($found -join "`n")
    if (-not $ProbeOnly) {
        Note '9. kiro on the host' (Ask 'Is the Kiro IDE installed on this machine? (y/n, and anything you know about the kiro command)')
    }

    Log "`n## Skills import"
    [void](Step 'sbx skills import --help' @('skills', 'import', '--help'))
    [void](Step '10. sbx skills import --dry-run' @('skills', 'import', '--dry-run', '--no-input'))
}
finally {
    $env:NO_COLOR = $noColor
    foreach ($n in @($Created)) { & sbx rm --force $n 2>&1 | Out-Null }
    Write-Host "`nDone. Results: $Log" -ForegroundColor Green
}
