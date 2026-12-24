# Image cleanup: Invoke-AgentSandboxImagePrune

BeforeAll {
    . (Join-Path $PSScriptRoot 'Helpers.ps1')
}

Describe 'Invoke-AgentSandboxImagePrune' {
    BeforeEach {
        $root = Initialize-FakeSbx
        . (Join-Path $RepoRoot 'agent-sandbox.ps1')
        $script:AgentSandboxStateDir = Join-Path $root 'home'
        $data = Join-Path $env:LOCALAPPDATA 'agent-sandbox'
        $started = Join-Path $data 'started'
        $tdir = Join-Path $data 'templates'
        $lock = Join-Path $data 'images.lock'
        New-Item -ItemType Directory -Force $started, $tdir | Out-Null
        # claude and opencode were started recently; codex last ran long ago.
        Write-AgentSandboxStarted claude
        Write-AgentSandboxStarted opencode
        Write-AgentSandboxStarted codex
        (Get-Item (Join-Path $started 'codex')).LastWriteTime = (Get-Date).AddDays(-30)
        # Rows as `sbx df --verbose` shows them: one image can be listed tagged and untagged. Each
        # recent agent's newest image (claude 3h, opencode 5d) stays even when unused.
        Set-Content (Join-Path $env:FAKE_SBX_DIR 'images') @(
            'docker.io/library/sandbox-kit-assembled 3344a263200166f7 55dabccee96c 0 2w',
            'docker.io/sbx/claude <none> 55dabccee96c 0 2w',
            'docker.io/library/sandbox-kit-assembled 8c076eb8c89a6a0d 6925fc818508 1 3h',
            'docker.io/sbx/claude <none> 6925fc818508 1 3h',
            'docker.io/sbx/claude <none> 01b847e74f7a 0 1w',
            'docker.io/sbx/claude <none> fa91ca160b08 2 2d',
            'docker.io/library/sandbox-kit-assembled 1d2e3f4a5b6c7d8e aaaa11112222 0 5d',
            'docker.io/sbx/opencode <none> aaaa11112222 0 5d',
            'docker.io/sbx/opencode <none> bbbb33334444 0 3w',
            'docker.io/sbx/codex <none> cccc55556666 0 6w')
        function Get-Removal { @(Get-SbxCall | Where-Object { $_ -like 'template rm*' }) }
    }
    AfterEach { Remove-Item $root -Recurse -Force -ErrorAction SilentlyContinue }

    It "removes each unused image that isn't the newest of a recently started agent, and keeps the ones in use" {
        Open-AgentSandboxLog test
        $null = Invoke-AgentSandboxImagePrune 6>&1
        Get-Content -Raw (Join-Path $env:LOCALAPPDATA 'agent-sandbox/launch.log') | Should -Match 'removing 4 unused sandbox images'
        Get-Removal | Should -Be @(
            'template rm --force --no-input 55dabccee96c',
            'template rm --force --no-input 01b847e74f7a',
            'template rm --force --no-input bbbb33334444',
            'template rm --force --no-input cccc55556666')
    }

    It 'keeps the newest kit and template of an agent started in the last 7 days, and nothing of one never started' {
        Set-Content (Join-Path $env:FAKE_SBX_DIR 'images') @(
            'docker.io/sbx/opencode <none> aaaa11112222 0 3h',
            'docker.io/sbx/opencode <none> bbbb33334444 0 2mo',
            'docker.io/library/agent-sandbox-opencode 0123456789ab dddd77778888 0 1d',
            'docker.io/library/sandbox-kit-assembled 0123456789abcdef dddd77778888 0 1d',
            'docker.io/library/agent-sandbox-hc117b kit-0123456789ab ffff11112222 0 1d',
            'docker.io/sbx/kiro <none> 999988887777 0 1d',
            'docker.io/library/sandbox-kit-assembled fedcba9876543210 eeee99990000 0 9d')
        Invoke-AgentSandboxImagePrune 6>&1 | Out-Null
        Get-Removal | Should -Be @(
            'template rm --force --no-input bbbb33334444',
            'template rm --force --no-input ffff11112222',
            'template rm --force --no-input 999988887777',
            'template rm --force --no-input eeee99990000')
    }

    It 'runs at every start' {
        Invoke-AgentSandboxImagePrune 6>&1 | Out-Null
        Set-Content (Join-Path $env:FAKE_SBX_DIR 'calls') -Value $null
        Set-Content (Join-Path $env:FAKE_SBX_DIR 'images') @('docker.io/sbx/claude <none> 6925fc818508 1 3h', 'docker.io/sbx/claude <none> 01b847e74f7a 0 1w')
        Invoke-AgentSandboxImagePrune 6>&1 | Out-Null
        Get-Removal | Should -Be @('template rm --force --no-input 01b847e74f7a')
        $lock | Should -Not -Exist
    }

    It "skips while another start's cleanup holds the lock, and takes over a lock over 10 minutes old" {
        Set-Content $lock $null
        Invoke-AgentSandboxImagePrune 6>&1 | Should -BeNullOrEmpty
        Get-SbxCall | Should -BeNullOrEmpty
        $lock | Should -Exist

        (Get-Item $lock).LastWriteTime = (Get-Date).AddMinutes(-11)
        Invoke-AgentSandboxImagePrune 6>&1 | Out-Null
        Get-Removal | Should -Not -BeNullOrEmpty
        $lock | Should -Not -Exist
    }

    It 'forgets the template of an agent not started recently, so its next start builds a new one' {
        Set-Content (Join-Path $tdir 'claude') 'agent-sandbox-claude:7e9ba32e28eb'
        Set-Content (Join-Path $tdir 'codex') 'agent-sandbox-codex:7e9ba32e28eb'
        Set-Content (Join-Path $tdir 'kiro') 'agent-sandbox-kiro:7e9ba32e28eb'
        Set-Content (Join-Path $tdir 'claude.log') $null
        Invoke-AgentSandboxImagePrune 6>&1 | Out-Null
        Join-Path $tdir 'claude' | Should -Exist
        Join-Path $tdir 'claude.log' | Should -Exist
        Join-Path $tdir 'codex' | Should -Not -Exist
        Join-Path $tdir 'kiro' | Should -Not -Exist
    }

    It 'leaves images and templates alone when sbx df gives no table' {
        Set-Content (Join-Path $env:FAKE_SBX_DIR 'df-fails') 'fail'
        Set-Content (Join-Path $tdir 'codex') 'agent-sandbox-codex:7e9ba32e28eb'
        Invoke-AgentSandboxImagePrune 6>&1 | Out-Null
        Get-Removal | Should -BeNullOrEmpty
        Join-Path $tdir 'codex' | Should -Exist
        $lock | Should -Not -Exist
    }

    It 'says nothing when every image is in use' {
        Set-Content (Join-Path $env:FAKE_SBX_DIR 'images') 'docker.io/sbx/claude <none> 6925fc818508 1'
        Invoke-AgentSandboxImagePrune 6>&1 | Should -BeNullOrEmpty
        Get-Removal | Should -BeNullOrEmpty
    }

    It 'reports a failed removal with the command, and the rest still go' {
        Set-Content (Join-Path $env:FAKE_SBX_DIR 'image-55dabccee96c') 'fail'
        $out = (Invoke-AgentSandboxImagePrune 6>&1) -join "`n"
        $out | Should -Match "couldn't remove image 55dabccee96c. To try now: sbx template rm 55dabccee96c"
        Get-Removal | Should -Contain 'template rm --force --no-input 01b847e74f7a'
    }
}
