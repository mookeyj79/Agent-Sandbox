# The whole `claude` function, end to end against the fake sbx.

BeforeAll {
    . (Join-Path $PSScriptRoot 'Helpers.ps1')
}

Describe 'claude' {
    BeforeEach {
        $savedPath = $env:PATH
        $root = Initialize-FakeSbx
        . (Join-Path $RepoRoot 'agent-sandbox.ps1')
        $script:AgentSandboxStateDir = Join-Path $root 'home'
        # Skill sync has its own tests; keep it quiet here.
        @(Get-ChildItem -Directory (Join-Path $RepoRoot 'skills') | ForEach-Object Name) + $script:AgentSandboxSkillRepos |
            Set-Content (Join-Path $script:AgentSandboxStateDir '.agent-sandbox-skills-added')
        Set-Content (Join-Path $script:AgentSandboxStateDir '.agent-sandbox-skills-updated') (Get-Date -Format o)
        $project = Join-Path $root 'My Project'
        New-Item -ItemType Directory -Force $project | Out-Null
        Push-Location $project
        $key = Get-AgentSandboxProjectKey $project
        $store = Join-Path $env:LOCALAPPDATA "claude-sandbox\history\$key"
        $boxes = Join-Path $env:FAKE_SBX_DIR 'sandboxes'
        foreach ($v in 'AGENT_SANDBOX_CLAUDE_MODEL', 'AGENT_SANDBOX_CLAUDE_EFFORT', 'AGENT_SANDBOX_CLAUDE_PERMISSION_MODE', 'AGENT_SANDBOX_SHARE_HISTORY',
                       'CLAUDE_SANDBOX_MODEL', 'CLAUDE_SANDBOX_EFFORT', 'CLAUDE_SANDBOX_PERMISSION_MODE', 'CLAUDE_SANDBOX_SHARE_HISTORY') {
            Remove-Item "env:$v" -ErrorAction SilentlyContinue
        }
        # A fresh shell: nothing warned about yet.
        $script:AgentSandboxWarned = @{}
        $script:AgentSandboxShimNotice = $null
    }
    AfterEach {
        $env:PATH = $savedPath
        Pop-Location
        Remove-Item $root -Recurse -Force -ErrorAction SilentlyContinue
    }

    It 'runs claude in a new sandbox, then saves history and deletes it' {
        New-Item -ItemType Directory -Force (Join-Path $store 'projects/p') | Out-Null
        claude --resume 6>$null
        $calls = Get-SbxCall
        ($calls -like 'create --no-input --name *')[0] | Should -BeLike "create --no-input --name $key-???? claude $project *"
        $calls -like 'exec * bash /tmp/agent-sandbox/setup.sh - - -' | Should -Not -BeNullOrEmpty
        $calls -like 'exec * claude --resume' | Should -Not -BeNullOrEmpty
        $calls -like "cp *sandbox $key-????:/tmp/agent-sandbox" | Should -Not -BeNullOrEmpty
        $calls -like "cp *$key $key-????:/tmp/agent-sandbox/history" | Should -Not -BeNullOrEmpty
        $calls -like "rm --force $key-*" | Should -Not -BeNullOrEmpty
        @(Get-ChildItem $boxes) | Should -HaveCount 0
    }

    It 'passes model, effort and permission mode on as set, set-but-empty, or not set' {
        $env:AGENT_SANDBOX_CLAUDE_MODEL = 'sonnet'
        $env:AGENT_SANDBOX_CLAUDE_EFFORT = ''
        claude 6>$null
        # Setting '' deletes the variable before PowerShell 7.5 (effort: not set, '-') and keeps
        # it empty from 7.5 on ('='). Either way three arguments arrive, in order.
        Get-SbxCall | Where-Object { $_ -like 'exec *setup.sh*' } |
            Should -Match 'setup\.sh =sonnet (-|=) -$'
    }

    It "doesn't start Claude in a sandbox whose setup failed" {
        New-Item -ItemType File (Join-Path $env:FAKE_SBX_DIR 'setup-fails') | Out-Null
        $out = (claude 6>&1) -join "`n"
        $out | Should -Match "ERROR: setting up $key-.*failed \(see above\), so Claude wasn't started"
        Get-SbxCall | Where-Object { $_ -like 'exec * claude' } | Should -BeNullOrEmpty
    }

    It 'mounts earlier sessions read-only unless turned off' {
        claude 6>$null
        Get-SbxCall | Where-Object { $_ -like 'create *' } | Should -BeLike '*:/claude-history-sandbox:ro*'
        Set-Content (Join-Path $env:FAKE_SBX_DIR 'calls') ''
        $env:AGENT_SANDBOX_SHARE_HISTORY = '0'
        claude 6>$null
        Get-SbxCall | Where-Object { $_ -like 'create *' } | Should -Not -BeLike '*claude-history*'
    }

    It 'creates the history folder before mounting it, so sbx has nothing to ask' {
        Remove-Item (Join-Path $env:LOCALAPPDATA 'claude-sandbox') -Recurse -Force -ErrorAction SilentlyContinue
        $out = (claude 6>&1) -join "`n"
        Test-Path (Join-Path $env:LOCALAPPDATA 'claude-sandbox\history') | Should -BeTrue
        @(Get-SbxCall | Where-Object { $_ -like 'create *' }) | Should -HaveCount 1
        $out | Should -Not -Match "couldn't mount earlier sessions"
    }

    It 'starts without the mounts if sbx rejects them' {
        New-Item -ItemType File (Join-Path $env:FAKE_SBX_DIR 'create-fails-with-mounts') | Out-Null
        $out = (claude 6>&1) -join "`n"
        $out | Should -Match "couldn't mount earlier sessions, starting without them"
        @(Get-SbxCall | Where-Object { $_ -like 'create *' }) | Should -HaveCount 2
        Get-SbxCall | Where-Object { $_ -like 'exec * claude' } | Should -Not -BeNullOrEmpty
    }

    It "stops at once with a plain message when the folder can't be a workspace" {
        New-Item -ItemType File (Join-Path $env:FAKE_SBX_DIR 'workspace-sensitive') | Out-Null
        $out = (claude 6>&1) -join "`n"
        $out | Should -Match "ERROR: .*can't be a sandbox workspace"
        $out | Should -Not -Match "couldn't mount earlier sessions"
        $out | Should -Not -Match 'sbx version'
        @(Get-SbxCall | Where-Object { $_ -like 'create *' }) | Should -HaveCount 1
        Get-SbxCall | Where-Object { $_ -like 'exec *' } | Should -BeNullOrEmpty
    }

    It 'cleans up a leftover sandbox from an earlier window before starting' {
        New-FakeSandbox "$key-old1" stopped
        Set-FakeSandboxFile "$key-old1" /home/agent/.claude/projects/p/s1.jsonl 's'
        $out = (claude 6>&1) -join "`n"
        $out | Should -Match "cleaning up leftover sandbox $key-old1"
        Join-Path $store 'projects/p/s1.jsonl' | Should -Exist
    }

    It 'defines claude-local to run the host claude, if there is one' {
        $bin = Join-Path $root 'hostbin'
        New-Item -ItemType Directory -Force $bin | Out-Null
        if ([IO.Path]::DirectorySeparatorChar -eq '\') {
            Set-Content (Join-Path $bin 'claude.cmd') '@echo host claude %*'
        } else {
            Set-Content (Join-Path $bin 'claude') "#!/bin/sh`necho host claude `"`$*`""
            chmod +x (Join-Path $bin 'claude')
        }
        $env:PATH = $bin + [IO.Path]::PathSeparator + $env:PATH
        . (Join-Path $RepoRoot 'agent-sandbox.ps1')
        claude-local -p hi | Should -Be 'host claude -p hi'
        Get-SbxCall | Should -BeNullOrEmpty
    }

    It "doesn't define claude-local when there's no host claude" {
        # A fresh shell, with every folder holding a claude taken off PATH.
        $sep = [IO.Path]::PathSeparator
        $env:PATH = ($env:PATH -split $sep | Where-Object {
            $_ -and -not (Get-ChildItem -Path $_ -Filter 'claude*' -File -ErrorAction SilentlyContinue)
        }) -join $sep
        $shell = (Get-Process -Id $PID).Path
        $defined = & $shell -NoProfile -Command {
            param($Wrapper)
            . $Wrapper
            [bool](Get-Command claude-local -ErrorAction SilentlyContinue)
        } -args (Join-Path $RepoRoot 'agent-sandbox.ps1')
        $defined | Should -BeFalse
    }

    It 'says which commit of the wrapper is running' {
        $rev = & git -C $RepoRoot rev-parse --short HEAD
        $out = (claude 6>&1) -join "`n"
        $out | Should -Match ([regex]::Escape("agent-sandbox ($rev): starting $key-"))
    }

    It 'removes unused images only after its own sandbox exists, so its image is kept' {
        claude 6>&1 | Out-Null
        @(Get-SbxCall | Where-Object { $_ -match '^(create|df) ' } | ForEach-Object { ($_ -split ' ')[0] }) |
            Should -Be @('create', 'df')
    }

    # ---- The rename from Claude-Sandbox (removed with the shims, after stage 3) ----------------

    It 'loads the wrapper from the old claude-sandbox.ps1 and says it was renamed, once per shell' {
        Remove-Item function:Initialize-AgentSandbox
        $out = @(& {
            . (Join-Path $RepoRoot 'claude-sandbox.ps1')
            . (Join-Path $RepoRoot 'claude-sandbox.ps1')
            [bool](Get-Command Initialize-AgentSandbox -ErrorAction SilentlyContinue)
        } 6>&1)
        $out[-1] | Should -BeTrue
        @($out | Where-Object { "$_" -match 'claude-sandbox\.ps1 is now agent-sandbox\.ps1' }) | Should -HaveCount 1
        $out | Should -HaveCount 2
    }

    It 'reads an old CLAUDE_SANDBOX_ setting, with one warning per shell naming the new one' {
        $env:CLAUDE_SANDBOX_MODEL = 'opus'
        $env:CLAUDE_SANDBOX_PERMISSION_MODE = 'auto'
        $out = ((claude 6>&1) + (claude 6>&1)) -join "`n"
        ([regex]::Matches($out, 'CLAUDE_SANDBOX_MODEL is now AGENT_SANDBOX_CLAUDE_MODEL')).Count | Should -Be 1
        ([regex]::Matches($out, 'CLAUDE_SANDBOX_PERMISSION_MODE is now AGENT_SANDBOX_CLAUDE_PERMISSION_MODE')).Count | Should -Be 1
        @(Get-SbxCall | Where-Object { $_ -like 'exec *setup.sh =opus - =auto' }) | Should -HaveCount 2
    }

    It 'reads an old CLAUDE_SANDBOX_SHARE_HISTORY=0 to keep earlier sessions out' {
        $env:CLAUDE_SANDBOX_SHARE_HISTORY = '0'
        $out = (claude 6>&1) -join "`n"
        Get-SbxCall | Where-Object { $_ -like 'create *' } | Should -Not -BeLike '*claude-history*'
        $out | Should -Match 'AGENT_SANDBOX_SHARE_HISTORY'
    }

    It 'lets a new setting win over its old name, silently' {
        $env:CLAUDE_SANDBOX_MODEL = 'opus'
        $env:AGENT_SANDBOX_CLAUDE_MODEL = 'sonnet'
        $out = (claude 6>&1) -join "`n"
        Get-SbxCall | Where-Object { $_ -like 'exec *setup.sh*' } | Should -Match 'setup\.sh =sonnet - -$'
        $out | Should -Not -Match 'CLAUDE_SANDBOX_MODEL'
    }
}
