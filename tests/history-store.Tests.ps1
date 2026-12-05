# History store, close and sweep.

BeforeAll {
    . (Join-Path $PSScriptRoot 'Helpers.ps1')
}

Describe 'History store' {
    BeforeEach {
        $root = Initialize-FakeSbx
        . (Join-Path $RepoRoot 'agent-sandbox.ps1')
        $script:AgentSandboxStateDir = Join-Path $root 'home'
        $key = 'proj-0123abcd'
        $agentStore = Join-Path $env:LOCALAPPDATA 'agent-sandbox' | Join-Path -ChildPath 'history' | Join-Path -ChildPath 'claude'
        $store = Join-Path $agentStore $key
        $box = "claude-$key-x1y2"
        $boxes = Join-Path $env:FAKE_SBX_DIR 'sandboxes'
    }
    AfterEach { Remove-Item $root -Recurse -Force -ErrorAction SilentlyContinue }

    It 'moves history saved under the old (full Unicode lowercase) key to the new one' {
        $path = "C:\Users\$([char]0xD6)laf\Projekt"   # O-umlaut; non-ASCII kept out of this file for PowerShell 5.1
        $old = Join-Path $agentStore (Get-AgentSandboxProjectKey $path -Legacy)
        $new = Join-Path $agentStore (Get-AgentSandboxProjectKey $path)
        $old | Should -Not -Be $new
        New-Item -ItemType Directory -Force (Join-Path $old 'projects') | Out-Null
        Move-AgentSandboxLegacyHistory $path
        Join-Path $new 'projects' | Should -Exist
        $old | Should -Not -Exist
    }

    It 'leaves both folders alone when the new key already has history' {
        $path = "C:\Users\$([char]0xD6)laf\Projekt"   # O-umlaut; non-ASCII kept out of this file for PowerShell 5.1
        $old = Join-Path $agentStore (Get-AgentSandboxProjectKey $path -Legacy)
        $new = Join-Path $agentStore (Get-AgentSandboxProjectKey $path)
        New-Item -ItemType Directory -Force $old, $new | Out-Null
        Move-AgentSandboxLegacyHistory $path
        $old | Should -Exist
        $new | Should -Exist
    }

    It 'gives new names that carry the agent and are unique per window, but trace back to the store' {
        $a = Get-AgentSandboxNewName claude $key
        $b = Get-AgentSandboxNewName claude $key
        $a | Should -Not -Be $b
        $a | Should -Match "^claude-$key-[a-z0-9]{4}$"
        Get-AgentSandboxStore $a | Should -Be $store
    }

    It 'accepts names from older wrappers and rejects others' {
        # Before the project key lost its agent prefix, a sandbox was claude-<leaf>-<hash>[-<rand>]:
        # the same shape, so a leftover one still saves to history/claude/<key>.
        Get-AgentSandboxStore "claude-$key" | Should -Be $store
        Get-AgentSandboxStore 'my-own-sandbox' | Should -BeNullOrEmpty
    }

    It "copies sandbox/ and the project's store into the sandbox on prepare" {
        New-Item -ItemType Directory -Force (Join-Path $store "projects/p") | Out-Null
        Set-Content -NoNewline -Path (Join-Path $store "projects/p/s1.jsonl") -Value 's1'
        New-FakeSandbox $box running
        Initialize-AgentSandbox $box 6>$null | Should -BeTrue
        Get-Content -Raw (Join-Path $boxes "$box/fs/tmp/agent-sandbox/history/projects/p/s1.jsonl") | Should -Be 's1'
        Join-Path $boxes "$box/fs/tmp/agent-sandbox/setup.sh" | Should -Exist
    }

    It 'merges sessions and copies prompt history on save' {
        New-Item -ItemType Directory -Force (Join-Path $store "projects/p") | Out-Null
        Set-Content -NoNewline -Path (Join-Path $store "projects/p/s0.jsonl") -Value 'old'
        New-FakeSandbox $box stopped
        Set-FakeSandboxFile $box /home/agent/.claude/projects/p/s1.jsonl 'new'
        Set-FakeSandboxFile $box /home/agent/.claude/projects/lost+found/junk 'x'
        Set-FakeSandboxFile $box /home/agent/.claude/history.jsonl 'prompts'
        Save-AgentSandboxHistory $box | Should -BeTrue
        Get-Content -Raw (Join-Path $store "projects/p/s0.jsonl") | Should -Be 'old'
        Get-Content -Raw (Join-Path $store "projects/p/s1.jsonl") | Should -Be 'new'
        Join-Path $store "projects/lost+found" | Should -Not -Exist
        Get-Content -Raw (Join-Path $store "history.jsonl") | Should -Be 'prompts'
    }

    It 'fails the save when the sandbox has no projects folder' {
        New-FakeSandbox $box stopped
        Save-AgentSandboxHistory $box | Should -BeFalse
    }

    It 'deletes the sandbox on close once history is saved' {
        New-FakeSandbox $box running
        Set-FakeSandboxFile $box /home/agent/.claude/projects/p/s1.jsonl 's'
        Close-AgentSandbox $box | Should -BeTrue
        Join-Path $boxes $box | Should -Not -Exist
        Join-Path $store "projects/p/s1.jsonl" | Should -Exist
    }

    It 'keeps the sandbox, stopped, when the save fails' {
        New-FakeSandbox $box running
        Set-FakeSandboxFile $box /home/agent/.claude/projects/p/s1.jsonl 's'
        New-Item -ItemType File (Join-Path $boxes "$box/fail-cp") | Out-Null
        $out = Close-AgentSandbox $box 6>&1
        $out | Where-Object { $_ -is [bool] } | Should -BeFalse
        ($out -join "`n") | Should -Match "couldn't save history from $box, so the sandbox was kept"
        Get-Content -Raw (Join-Path $boxes "$box/status") | Should -Be 'stopped'
    }

    It 'sweeps our stopped sandboxes and leaves everything else' {
        New-FakeSandbox $box stopped
        Set-FakeSandboxFile $box /home/agent/.claude/projects/p/s1.jsonl 's'
        New-FakeSandbox "claude-$key-busy" running
        New-FakeSandbox 'someone-elses' stopped
        $out = (Invoke-AgentSandboxSweep 6>&1) -join "`n"
        $out | Should -Match "cleaning up leftover sandbox $box"
        Join-Path $boxes $box | Should -Not -Exist
        Join-Path $boxes "claude-$key-busy" | Should -Exist
        Join-Path $boxes 'someone-elses' | Should -Exist
        Join-Path $store "projects/p/s1.jsonl" | Should -Exist
    }

    It 'retries a sandbox whose save failed last time' {
        New-FakeSandbox $box stopped
        New-Item -ItemType File (Join-Path $boxes "$box/fail-cp") | Out-Null
        Invoke-AgentSandboxSweep 6>$null
        Join-Path $boxes $box | Should -Exist
        Remove-Item (Join-Path $boxes "$box/fail-cp")
        Set-FakeSandboxFile $box /home/agent/.claude/projects/p/s1.jsonl 's'
        Invoke-AgentSandboxSweep 6>$null
        Join-Path $boxes $box | Should -Not -Exist
    }
}
