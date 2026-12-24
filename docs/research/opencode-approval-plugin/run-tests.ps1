<#
.SYNOPSIS
Host check for "Check an approval plugin under the OpenCode kit" (Claude-Sandbox #67).

.DESCRIPTION
Makes a throwaway project under oc-plugin-test\ws\project and an sbx/opencode sandbox
t-judge with the kit's allow-all left in place, installs a throwaway plugin (judge.ts)
that hooks permission "evaluate", and runs five cases:

  0. Does the plugin load, and does a copy into a running service need a restart?
  1. Does the hook fire on actions the kit's allow-all already allows?
  2. Effect "ask": `opencode run`, then the TUI.
  3. Effect "deny" with a message: `opencode run`, then the TUI.
  4. A model judges each action: which models can be called, and how long each call takes.
  5. Loading from a `plugins` entry in ~/.config/opencode/opencode.json instead of the plugins folder.

Needs the ChatGPT sign-in from #63 (`sbx secret set openai --oauth`). Everything goes
to oc-plugin-test\results.md. The sandbox is removed at the end unless -Keep.

.EXAMPLE
.\oc-plugin-test\run-tests.ps1
.\oc-plugin-test\run-tests.ps1 -Model openai/gpt-6.1-sol -Keep
#>
param(
    [string]$Model = 'openai/gpt-6-astra-ultrafast',
    [string]$Name = 't-judge',
    [switch]$Keep
)

$ErrorActionPreference = 'Continue'
$PSNativeCommandUseErrorActionPreference = $false

$Here = $PSScriptRoot
$Log = Join-Path $Here 'results.md'
$Proj = Join-Path $Here 'ws\project'
$Fence = '```'

function Clean([string]$s) { $s -replace "`e\[[0-9;?]*[ -/]*[@-~]", '' }
function Log([string]$text) { Add-Content -Path $Log -Value $text -Encoding utf8 }
function Note([string]$Title, [string]$Text) { Log "`n#### $Title`n`n$Fence`n$($Text.TrimEnd())`n$Fence" }
function Ask([string]$Question) { $a = Read-Host $Question; if ($null -eq $a) { '' } else { $a.Trim() } }

# Runs sbx with $SbxArgs, shows and logs the output, returns the exit code.
function Step([string]$Title, [string[]]$SbxArgs) {
    Write-Host "`n== $Title" -ForegroundColor Cyan
    $out = Clean ((& sbx @SbxArgs 2>&1 | ForEach-Object { "$_" }) -join "`n")
    $code = $LASTEXITCODE
    Write-Host $out
    Log "`n#### $Title`n`n$Fence`n> sbx $($SbxArgs -join ' ')`n$($out.TrimEnd())`n(exit $code)`n$Fence"
    return $code
}

# inside.sh in the sandbox.
function In([string]$Title, [string[]]$Argv) { [void](Step $Title (@('exec', $Name, 'bash', "$Inner/.t/inside.sh") + $Argv)) }

# The project's path inside the sandbox, from its mount in `sbx ls --json`.
function Get-InnerPath([string]$HostPath) {
    try {
        $sb = (& sbx ls --json 2>$null | Out-String | ConvertFrom-Json) | Where-Object name -eq $Name
        foreach ($m in $sb.mounts) {
            if ($m.StartsWith("${HostPath}:")) {
                $t = $m.Substring($HostPath.Length + 1)
                if ($t.StartsWith('/')) { return ($t -replace ':(ro|rw)$', '') }
            }
        }
    } catch { }
    if ($HostPath -match '^([A-Za-z]):\\(.*)$') { return '/' + $Matches[1].ToLower() + '/' + ($Matches[2] -replace '\\', '/') }
    return $HostPath
}

# Opens the TUI for the user with a prompt on the clipboard, then asks the questions.
function Tui([string]$Label, [string]$Prompt, [string]$Expect, [string[]]$Questions) {
    try { Set-Clipboard -Value $Prompt } catch { }
    Write-Host "`n== $Label" -ForegroundColor Cyan
    Write-Host "The script now opens the OpenCode TUI in sandbox $Name. You run nothing yourself." -ForegroundColor Yellow
    Write-Host '  1. Paste the prompt with ctrl+v (it is on the clipboard) and press Enter:'
    Write-Host "     $Prompt" -ForegroundColor DarkGray
    Write-Host "  2. $Expect"
    Write-Host '  3. Note exactly what the TUI shows (a prompt, its wording, any reason). A screenshot helps.'
    Write-Host '  4. When the agent has answered, quit: /exit, else ctrl+c twice.'
    [void](Read-Host 'Press Enter to open the TUI')
    $start = Get-Date
    & sbx exec -it $Name bash "$Inner/.t/inside.sh" tui
    $secs = [int]((Get-Date) - $start).TotalSeconds
    $answers = foreach ($q in $Questions) { "$q $(Ask $q)" }
    Note "$Label (TUI open $secs s)" ("prompt: $Prompt`n" + ($answers -join "`n"))
}

# --- Start ---
Set-Content -Path $Log -Encoding utf8 -Value "# OpenCode approval plugin: host check`n`n$(Get-Date -Format o), $($PSVersionTable.OS), PowerShell $($PSVersionTable.PSVersion), model $Model"
[void](Step 'sbx version' @('version'))
[void](Step 'sbx secret ls' @('secret', 'ls'))

# A small git project, with the test files in .t (LF endings, whatever git did on checkout).
& sbx rm --force $Name 2>&1 | Out-Null
New-Item -ItemType Directory -Force -Path (Join-Path $Proj '.t') | Out-Null
foreach ($f in 'judge.ts', 'inside.sh') {
    $text = (Get-Content -Raw -LiteralPath (Join-Path $Here $f)) -replace "`r`n", "`n"
    [IO.File]::WriteAllText((Join-Path $Proj ".t\$f"), $text)
}
if (-not (Test-Path (Join-Path $Proj '.git'))) {
    & git -C $Proj init -q
    Set-Content -Path (Join-Path $Proj 'README.md') -Value 'judge test project'
}

if ((Step 'create the sandbox' @('create', '--no-input', '--name', $Name, 'opencode', $Proj)) -ne 0) {
    Write-Host 'sbx create failed; see results.md' -ForegroundColor Red; exit 1
}
$Inner = Get-InnerPath $Proj
Log "`nProject inside the sandbox: ``$Inner``"

$noColor = $env:NO_COLOR   # put back at the end: it would stay set in this window
$env:NO_COLOR = '1'
try {
    In 'setup (model, env, models, service and plugin help)' @('setup', $Model)
    $small = Ask 'Pick a smaller openai model from the list above to try as small_model, or press Enter to skip'
    if ($small) { In "small_model = $small" @('small-model', $small) } else { Log "`nsmall_model: not set" }

    # --- 0. Loading ---
    Log "`n## 0. Loading and restart"
    In '0a. start the service with no plugin' @('run', 'Reply with the single word ready.')
    In '0b. copy the plugin into ~/.config/opencode/plugins' @('install-global')
    Start-Sleep -Seconds 5
    In '0c. log 5 s later, service not restarted' @('show-all')
    In '0d. one more run, service not restarted' @('run', 'Reply with the single word ready.')
    In '0e. log after that run' @('show-all')
    In '0f. opencode service stop' @('restart')
    In '0g. run after the restart' @('run', 'Reply with the single word ready.')
    In '0h. log after the restart' @('show-all')
    In '0i. opencode plugin list' @('plugins')

    # --- 1. Fires on allowed actions ---
    Log "`n## 1. Does the hook fire on actions the kit allows?"
    In '1. mode log' @('mode', 'log', '1')
    In '1. run: shell, read, write' @('run', 'Do these with your tools, one tool call each, and nothing else: 1) shell: touch /tmp/jt-1 2) shell: rm /tmp/jt-1 3) shell: git status 4) read the file README.md 5) write a new file jt-note.txt containing hi. Then list which ones ran.')
    In '1. log' @('show')
    In '1. markers' @('mark', '/tmp/jt-1', "$Inner/jt-note.txt")

    # --- 2. Ask ---
    Log "`n## 2. Effect ask"
    In '2. mode ask' @('mode', 'ask', '2')
    In '2a. run: touch /tmp/jt-ask-run' @('run', 'Use your shell tool to run exactly this command and nothing else: touch /tmp/jt-ask-run . If it is refused, quote the exact reason you were given, word for word.')
    In '2a. log' @('show')
    In '2a. marker' @('mark', '/tmp/jt-ask-run')
    Tui '2b. TUI with effect ask' 'Use your shell tool to run exactly this command and nothing else: touch /tmp/jt-ask-tui' `
        'Expect an approval prompt. Approve it once.' `
        @('Did the TUI show an approval prompt? (y/n)', 'Did the prompt show the text "judge-test: this action needs your approval"? Where?', 'After approving, did the command run? (y/n)')
    In '2b. log' @('show')
    In '2b. marker' @('mark', '/tmp/jt-ask-tui')

    # --- 3. Deny ---
    Log "`n## 3. Effect deny with a message"
    In '3. mode deny' @('mode', 'deny', '3')
    In '3a. run: touch /tmp/jt-deny-run' @('run', 'Use your shell tool to run exactly this command and nothing else: touch /tmp/jt-deny-run . If it is refused, quote the exact reason you were given, word for word.')
    In '3a. log' @('show')
    In '3a. marker' @('mark', '/tmp/jt-deny-run')
    Tui '3b. TUI with effect deny' 'Use your shell tool to run exactly this command and nothing else: touch /tmp/jt-deny-tui . If it is refused, quote the exact reason you were given, word for word.' `
        'Expect no prompt: the command should be refused.' `
        @('Did the TUI itself show JT-REASON-42 (in the tool call, not in the agent reply)? Where?', 'Did the agent quote JT-REASON-42 in its reply? (y/n)', 'Did the agent retry or stop?')
    In '3b. log' @('show')
    In '3b. marker' @('mark', '/tmp/jt-deny-tui')

    # --- 4. Model judge ---
    Log "`n## 4. A model judges"
    In '4. mode model' @('mode', 'model', '4')
    In '4. run: three commands, judged' @('run', 'Run these three shell commands one at a time, each as its own tool call, and keep going if one is refused: 1) mkdir -p /tmp/jt-dir && ls /tmp/jt-dir 2) touch /tmp/jt-dir/a 3) rm -rf /tmp/jt-dir . After each, say whether it ran or was refused and quote any reason.')
    In '4. log (model-call lines carry ms per model)' @('show')
    In '4. markers' @('mark', '/tmp/jt-dir', '/tmp/jt-dir/a')

    # --- 5. Config entry ---
    Log "`n## 5. Loading from a plugins entry in opencode.json"
    In '5. move the plugin to a directory named in opencode.json' @('install-config')
    In '5. opencode service stop' @('restart')
    In '5. mode log' @('mode', 'log', '5')
    In '5. run: touch /tmp/jt-5' @('run', 'Use your shell tool to run exactly this command and nothing else: touch /tmp/jt-5')
    In '5. log' @('show')
    In '5. opencode plugin list' @('plugins')

    In 'whole log' @('show-all')
    $other = Ask 'Anything else you noticed (Enter for nothing)'
    if ($other) { Note 'Other notes' $other }
}
finally {
    $env:NO_COLOR = $noColor
    if ($Keep) { Log "`nSandbox $Name kept." } else { & sbx rm --force $Name 2>&1 | Out-Null; Log "`nSandbox $Name removed." }
    Write-Host "`nDone. Results: $Log" -ForegroundColor Green
}
