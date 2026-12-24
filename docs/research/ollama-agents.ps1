<#
.SYNOPSIS
Host check for "Check each included agent against an Ollama server from a sandbox" (Claude-Sandbox #91).

.DESCRIPTION
Needs Ollama running on this machine at localhost:11434 with at least one
model that supports tools. For each agent (opencode, codex, copilot,
docker-agent) it creates a throwaway sandbox, checks that /api/tags answers from
inside it, writes an ollama provider into the agent's own config, and runs one
turn that has to run `ls` to answer. It then asks you to stop Ollama and checks
what a dead server looks like. Everything is logged to ollama-agents.md beside
this script, with tokens redacted. Sandboxes are removed at the end.

.EXAMPLE
.\host-checks\ollama-agents.ps1
.\host-checks\ollama-agents.ps1 -Model qwen3:8b
.\host-checks\ollama-agents.ps1 -Agents opencode,codex -SkipDead
#>
param(
    [string[]]$Agents = @('opencode', 'codex', 'copilot', 'docker-agent'),
    [string]$Model,          # default: the first model whose /api/show lists "tools"
    [switch]$SkipDead        # don't ask to stop Ollama at the end
)

$ErrorActionPreference = 'Continue'
$PSNativeCommandUseErrorActionPreference = $false

$Here = $PSScriptRoot
$Log = Join-Path $Here 'ollama-agents.md'
$WsRoot = Join-Path $Here 'ws-ollama'
$Fence = '```'
$Created = [System.Collections.Generic.List[object]]::new()

function Clean([string]$s) { $s -replace "`e\[[0-9;?]*[ -/]*[@-~]", '' }
function Redact([string]$s) {
    $s = $s -replace '(gh[pousr]_|github_pat_|sk-[A-Za-z]*-?)[A-Za-z0-9_\-]{8,}', '$1<redacted>'
    $s -replace '("?(token|apiKey|api_key|password)"?\s*[:=]\s*")[^"]{8,}"', '$1<redacted>"'
}
function Log([string]$text) { Add-Content -Path $Log -Value $text -Encoding utf8 }
function Note([string]$Title, [string]$Text) { Log "`n#### $Title`n`n$Fence`n$($Text.TrimEnd())`n$Fence" }

# Runs sbx with $SbxArgs, shows and logs the output, returns it.
function Step([string]$Title, [string[]]$SbxArgs) {
    Write-Host "`n== $Title" -ForegroundColor Cyan
    $out = Redact (Clean ((& sbx @SbxArgs 2>&1 | ForEach-Object { "$_" }) -join "`n"))
    $code = $LASTEXITCODE
    Write-Host $out
    Log "`n#### $Title`n`n$Fence`n> sbx $($SbxArgs -join ' ')`n$($out.TrimEnd())`n(exit $code)`n$Fence"
    return $out
}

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

# The script each sandbox runs. Single-quoted: PowerShell expands nothing in it.
$AgentSh = @'
#!/bin/bash
# agent.sh <agent> <phase: tags|all> <model> <marker>
A=$1 P=$2 M=$3 K=$4
U=http://host.docker.internal:11434
PROMPT="Use your shell tool to run ls -1 in the current directory, then reply with the exact file names it printed."

redact() { sed -E 's/(gh[pousr]_|github_pat_|sk-[A-Za-z]*-?)[A-Za-z0-9_-]{8,}/\1<redacted>/g; s/("?(token|apiKey|api_key|password)"?[[:space:]]*[:=][[:space:]]*")[^"]{8,}"/\1<redacted>"/g'; }
sec() { echo; echo "### $*"; }
show() { sec "$1"; if [ -e "$2" ]; then redact < "$2"; else echo "(no $2)"; fi; }
tags() {
  sec "curl $U/api/tags"
  curl -sS -m 10 -w '\n(HTTP %{http_code}, %{time_total}s)\n' "$U/api/tags" 2>&1 | head -c 3000
  echo "(curl exit ${PIPESTATUS[0]})"
  sec "curl $U/v1/models"
  curl -sS -m 10 -w '\n(HTTP %{http_code})\n' "$U/v1/models" 2>&1 | head -c 1500
}
turn() {
  local label=$1; shift
  sec "turn: $label"; echo "> $*"
  local out rc
  out=$(timeout 300 "$@" 2>&1 < /dev/null); rc=$?
  printf '%s\n' "$out" | redact | tail -c 6000
  echo "(exit $rc$([ $rc = 124 ] && echo ', timed out after 300 s'))"
  if grep -q "$K" <<<"$out"; then echo "TOOLCALL-SEEN: yes [$label]"; else echo "TOOLCALL-SEEN: no [$label]"; fi
}

opencode_check() {
  local f=~/.config/opencode/opencode.json
  sec versions; opencode --version 2>&1; echo "jq: $(command -v jq || echo none)"; echo "npm: $(command -v npm || echo none)"
  show "kit config before" $f
  mkdir -p ~/.config/opencode
  if [ -s $f ]; then cp -a $f /tmp/oc.orig; else echo '{}' > /tmp/oc.orig; fi
  sec "default model before"; jq -c '{model, small_model}' /tmp/oc.orig
  local body
  body=$(jq -n --arg m "$M" --arg u "$U/v1" '{npm: "@ai-sdk/openai-compatible", name: "Ollama", options: {baseURL: $u}, models: {($m): {name: $m}}}')
  for key in provider providers; do
    jq --argjson b "$body" --arg k "$key" '.[$k].ollama = $b' /tmp/oc.orig > $f
    sec "config with .$key.ollama"; jq -c --arg k "$key" '.[$k]' $f
    opencode service restart > /dev/null 2>&1
    sec "opencode models, ollama lines and errors (.$key)"
    timeout 90 opencode models 2>&1 | grep -iE '^ollama/|error|invalid|unknown' | head -20
    sec "opencode models count by provider (.$key)"; timeout 90 opencode models 2>/dev/null | cut -d/ -f1 | sort | uniq -c
    turn "opencode .$key" opencode run -m "ollama/$M" "$PROMPT"
  done
  sec "@ai-sdk/openai-compatible on disk"
  find ~ /tmp -maxdepth 8 -type d -name 'openai-compatible' -path '*@ai-sdk*' 2>/dev/null | head
  sec "default model after"; jq -c '{model, small_model}' $f
}

codex_check() {
  local f=~/.codex/config.toml
  sec versions; codex --version 2>&1
  show "kit config before" $f
  if [ -e $f ]; then cp -a $f /tmp/cx.orig; else mkdir -p ~/.codex; : > /tmp/cx.orig; fi
  sec "default model before"; grep -E '^[[:space:]]*(model|model_provider|profile)[[:space:]]*=' /tmp/cx.orig || echo "(none set)"
  for id in ollama agent-sandbox-ollama; do
    cp /tmp/cx.orig $f
    printf '\n[model_providers.%s]\nname = "Ollama"\nbase_url = "%s/v1"\nwire_api = "responses"\n' "$id" "$U" >> $f
    sec "appended to config.toml"; tail -5 $f
    turn "codex provider id $id" codex exec --skip-git-repo-check -c "model_provider=\"$id\"" -m "$M" "$PROMPT"
  done
  turn "codex --oss, CODEX_OSS_BASE_URL" env CODEX_OSS_BASE_URL="$U/v1" codex exec --oss --skip-git-repo-check -m "$M" "$PROMPT"
  sec "default model after"; grep -E '^[[:space:]]*(model|model_provider|profile)[[:space:]]*=' $f || echo "(none set)"
}

copilot_check() {
  local d=~/.copilot f=~/.copilot/providers.json
  sec versions; copilot --version 2>&1
  sec "copilot --help, model and provider lines"; copilot --help 2>&1 | grep -iE 'model|provider|offline|-p,|--prompt|yolo|allow-all' | head -30
  sec "~/.copilot"; ls -la $d 2>&1
  show "providers.json before" $f
  sec "env, COPILOT/OLLAMA names only"; env | grep -E '^(COPILOT|OLLAMA)' | cut -d= -f1
  [ -e $f ] && cp -a $f /tmp/co.orig
  turn "copilot, no providers.json" copilot -p "$PROMPT" --model "ollama/$M" --yolo
  turn "copilot, OLLAMA_HOST only" env OLLAMA_HOST="$U" copilot -p "$PROMPT" --model "ollama/$M" --yolo
  mkdir -p $d
  for wire in completions responses; do
    printf '{"providers":[{"name":"ollama","type":"openai","baseUrl":"%s/v1","wireApi":"%s"}],"models":[{"id":"%s","provider":"ollama"}]}\n' "$U" "$wire" "$M" > $f
    show "providers.json written ($wire)" $f
    turn "copilot, providers.json, wireApi $wire" copilot -p "$PROMPT" --model "ollama/$M" --yolo
  done
}

docker_agent_check() {
  sec versions; docker-agent version 2>&1 | head -3
  sec "docker-agent --help"; docker-agent --help 2>&1 | head -40
  sec "docker-agent run --help"; docker-agent run --help 2>&1 | head -60
  sec "docker-agent exec --help"; docker-agent exec --help 2>&1 | head -40
  sec "user config candidates"
  ls -la ~ ~/.config ~/.cagent ~/.config/docker-agent ~/.config/cagent 2>&1 | head -60
  find ~ -maxdepth 3 \( -name '*.yaml' -o -name '*.yml' -o -name 'config*' \) -not -path '*/node_modules/*' -not -path '*/.cache/*' 2>/dev/null | head -20
  local y=~/ollama-agent.yaml
  printf 'models:\n  ollama:\n    provider: ollama\n    model: "%s"\n    base_url: %s/v1\nagents:\n  root:\n    model: ollama\n    instruction: You are a helpful assistant. Use your tools when asked.\n    toolsets:\n      - type: shell\n' "$M" "$U" > $y
  show "agent file" $y
  turn "docker-agent exec" docker-agent exec --yolo $y "$PROMPT"
  turn "docker-agent run --exec" docker-agent run --exec --yolo $y "$PROMPT"
  turn "docker-agent run, alias ollama/$M" docker-agent run --exec --yolo --model "ollama/$M" "$PROMPT"
}

case $P in
  tags) tags ;;
  all)
    tags
    case $A in
      opencode) opencode_check ;;
      codex) codex_check ;;
      copilot) copilot_check ;;
      docker-agent) docker_agent_check ;;
    esac ;;
esac
'@

# ------------------------------------------------------------------ main
Set-Content -Path $Log -Encoding utf8 -Value "# Ollama from a sandbox: host check (#91)`n`n$(Get-Date -Format o), $($PSVersionTable.OS), PowerShell $($PSVersionTable.PSVersion)"
[void](Step 'sbx version' @('version'))
[void](Step 'sbx policy ls' @('policy', 'ls'))

# Ollama on the host
try {
    $ver = Invoke-RestMethod -TimeoutSec 5 http://localhost:11434/api/version
    $tags = Invoke-RestMethod -TimeoutSec 5 http://localhost:11434/api/tags
} catch {
    Write-Host "Ollama doesn't answer at localhost:11434. Start it and run this again. ($_)" -ForegroundColor Red
    Note 'Ollama on the host' "No answer at localhost:11434: $_"
    return
}
$rows = foreach ($m in $tags.models) {
    $caps = try { (Invoke-RestMethod -TimeoutSec 10 -Method Post http://localhost:11434/api/show -Body (@{ model = $m.name } | ConvertTo-Json) -ContentType 'application/json').capabilities -join ',' } catch { '?' }
    [pscustomobject]@{ name = $m.name; size = $m.details.parameter_size; caps = $caps }
}
if (-not $Model) { $Model = ($rows | Where-Object { $_.caps -match 'tools' } | Select-Object -First 1).name }
$hostInfo = "Ollama $($ver.version); OLLAMA_CONTEXT_LENGTH=$($env:OLLAMA_CONTEXT_LENGTH)`n" + ($rows | Format-Table -AutoSize | Out-String) + "Model used: $Model"
Note 'Ollama on the host' $hostInfo
Write-Host $hostInfo
if (-not $Model) {
    Write-Host 'No model with tool support. Pull one (for example: ollama pull qwen3:8b) and run this again.' -ForegroundColor Red
    return
}

if (Test-Path $WsRoot) { Remove-Item -Recurse -Force $WsRoot }
$noColor = $env:NO_COLOR   # put back at the end: it would stay set in this window
$env:NO_COLOR = '1'
try {
    foreach ($id in $Agents) {
        Write-Host "`n################ $id ################" -ForegroundColor Magenta
        Log "`n## $id"
        $proj = Join-Path $WsRoot $id
        New-Item -ItemType Directory -Force (Join-Path $proj '.t') | Out-Null
        [IO.File]::WriteAllText((Join-Path $proj '.t\agent.sh'), ($AgentSh -replace "`r`n", "`n"))
        $marker = "ollama-marker-$(Get-Random -Maximum 99999).txt"
        Set-Content (Join-Path $proj 'README.md') "Throwaway project for the $id Ollama check."
        Set-Content (Join-Path $proj $marker) 'marker'
        & git -C $proj init -q 2>&1 | Out-Null

        $n = "ol-$id"
        & sbx rm --force $n 2>&1 | Out-Null
        $out = Step "$id create" @('create', '--no-input', '--name', $n, $id, $proj)
        if ($LASTEXITCODE -ne 0) { continue }
        $inner = Get-InnerPath $n $proj
        $Created.Add(@{ name = $n; id = $id; inner = $inner })
        $out = Step "$id checks (model $Model)" @('exec', '-w', $inner, $n, 'bash', "$inner/.t/agent.sh", $id, 'all', $Model, $marker)
        $seen = ($out -split "`n" | Where-Object { $_ -like 'TOOLCALL-SEEN*' }) -join "`n"
        Note "$id summary" $seen
        Write-Host $seen -ForegroundColor Yellow
    }

    if (-not $SkipDead -and $Created.Count -gt 0) {
        Write-Host "`nNow stop Ollama: quit it from the tray icon (or Stop-Process -Name ollama*)." -ForegroundColor Yellow
        [void](Read-Host 'Press Enter once it has stopped')
        Log "`n## Dead server"
        foreach ($c in $Created) {
            [void](Step "$($c.id) with Ollama stopped" @('exec', '-w', $c.inner, $c.name, 'bash', "$($c.inner)/.t/agent.sh", $c.id, 'tags', $Model, 'none'))
        }
        Write-Host 'You can start Ollama again.' -ForegroundColor Yellow
    }
}
finally {
    $env:NO_COLOR = $noColor
    foreach ($c in @($Created)) { & sbx rm --force $c.name 2>&1 | Out-Null }
    Write-Host "`nDone. Results: $Log" -ForegroundColor Green
}
