# What the wrapper prints and logs (docs/adr/0006), against tests/fake-sbx. The bash side is
# tests/messages.bats.

Describe 'messages and launch.log' {
    BeforeAll {
        . (Join-Path $PSScriptRoot 'Helpers.ps1')
        $savedPath = $env:PATH
        $savedLocal = $env:LOCALAPPDATA
        $savedPlace = Get-Location
    }
    BeforeEach {
        $root = Initialize-FakeSbx
        . (Join-Path $RepoRoot 'agent-sandbox.ps1')
        $script:AgentSandboxStateDir = Join-Path $root 'home'
        # Skill sync has its own tests: everything is installed, and refreshed just now
        @($script:AgentSandboxOwnSkills) + $script:AgentSandboxSkillRepos |
            Set-Content (Join-Path $script:AgentSandboxStateDir '.agent-sandbox-skills-added')
        Set-Content (Join-Path $script:AgentSandboxStateDir '.agent-sandbox-skills-updated') (Get-Date -Format o)
        New-Item -ItemType Directory -Force (Join-Path $env:FAKE_SBX_DIR 'skills-store/land') | Out-Null
        $project = Join-Path $root 'proj'
        New-Item -ItemType Directory $project | Out-Null
        Set-Location $project
        $logFile = Join-Path $env:LOCALAPPDATA 'agent-sandbox/launch.log'
    }
    AfterEach {
        Set-Location $savedPlace
        $env:PATH = $savedPath
        $env:LOCALAPPDATA = $savedLocal
        $env:AGENT_SANDBOX_DEBUG = $null
        Remove-Item $root -Recurse -Force -ErrorAction SilentlyContinue
    }

    It "shows setup's marked lines, and logs the rest" {
        Set-Content (Join-Path $env:FAKE_SBX_DIR 'prepare-errs') '[*] Installing tooling...', '[D] quiet detail', 'raw apt line', '[!] Careful'
        $out = (agent-sandbox --agent claude 6>&1) -join ''
        $out | Should -Match '\[\*\] Starting claude-.*\[\*\] Installing tooling\.\.\..*\[!\] Careful.*Saving history\.\.\.'
        $out | Should -Not -Match 'quiet detail|raw apt line'
        Get-Content -Raw $logFile | Should -Match '(?s)\[D\] quiet detail.*    raw apt line'
        $env:AGENT_SANDBOX_DEBUG = '1'
        (agent-sandbox --agent claude 6>&1) -join '' | Should -Match '\[D\] quiet detail.*    raw apt line'
    }

    It 'a failed setup shows the end of its own output, and where the log is' {
        Set-Content (Join-Path $env:FAKE_SBX_DIR 'prepare-errs') (1..15)
        New-Item -ItemType File (Join-Path $env:FAKE_SBX_DIR 'setup-fails') | Out-Null
        $out = @(agent-sandbox --agent claude 6>&1 | ForEach-Object { "$_" })
        $out | Should -Contain '    15'
        $out | Should -Not -Contain '    5'
        $out | Should -Contain "    Log: $script:AgentSandboxLog"
    }

    It 'the plain command logs its launch as agent-sandbox does' {
        $null = claude 6>&1
        Get-Content -Raw $logFile | Should -Match '--agent claude ==='
    }

    It 'colors only the marker' {
        $all = @(Write-AgentSandboxMessage '!' 'hello' 6>&1)
        "$($all[0])" | Should -Be '[!]'
        "$($all[0].MessageData.ForegroundColor)" | Should -Be 'Yellow'
        "$($all[1].MessageData.ForegroundColor)" | Should -Not -Be 'Yellow'
        $env:NO_COLOR = '1'
        "$(@(Write-AgentSandboxMessage '!' 'hello' 6>&1)[0].MessageData.ForegroundColor)" | Should -Not -Be 'Yellow'
        $env:NO_COLOR = $null
    }

    It 'the log becomes .1 when full, and five old ones are kept' {
        $script:AgentSandboxLogMax = 1
        foreach ($i in 1..8) { Open-AgentSandboxLog "run$i" }
        (Get-ChildItem (Split-Path $logFile) -File).Name | Sort-Object |
            Should -Be @('launch.log', 'launch.log.1', 'launch.log.2', 'launch.log.3', 'launch.log.4', 'launch.log.5')
        Get-Content -Raw $logFile | Should -Match 'run8'
        Get-Content -Raw "$logFile.5" | Should -Match 'run3'
    }
}
