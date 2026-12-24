# Self-update: Invoke-AgentSandboxSelfUpdate <clone>, and the commands that rerun on the new code.

BeforeAll {
    . (Join-Path $PSScriptRoot 'Helpers.ps1')

    function Invoke-Git { & git @args 2>&1 | Out-Null; if ($LASTEXITCODE -ne 0) { throw "git $args failed" } }
    function Get-Head { param([string]$Dir) & git -C $Dir rev-parse --short HEAD }
    # Push a commit to origin from the other clone.
    function Push-Commit {
        param([string]$Message)
        Add-Content (Join-Path $work 'file') $Message
        Invoke-Git -C $work commit --quiet -am $Message
        Invoke-Git -C $work push --quiet origin main
    }
}

Describe 'Invoke-AgentSandboxSelfUpdate' {
    BeforeEach {
        $root = Initialize-FakeSbx
        . (Join-Path $RepoRoot 'agent-sandbox.ps1')
        $script:AgentSandboxStateDir = Join-Path $root 'home'
        Remove-Item env:AGENT_SANDBOX_NO_UPDATE
        $saved = @{}
        foreach ($v in 'GIT_AUTHOR_NAME', 'GIT_AUTHOR_EMAIL', 'GIT_COMMITTER_NAME', 'GIT_COMMITTER_EMAIL', 'GIT_CONFIG_GLOBAL') {
            $saved[$v] = [Environment]::GetEnvironmentVariable($v)
        }
        $env:GIT_AUTHOR_NAME = 'test'; $env:GIT_AUTHOR_EMAIL = 'test@example.com'
        $env:GIT_COMMITTER_NAME = 'test'; $env:GIT_COMMITTER_EMAIL = 'test@example.com'
        $env:GIT_CONFIG_GLOBAL = Join-Path $root 'gitconfig'
        Set-Content $env:GIT_CONFIG_GLOBAL ''
        $origin = Join-Path $root 'origin.git'
        $work   = Join-Path $root 'work'    # someone else's clone, pushing to origin
        $clone  = Join-Path $root 'clone'   # the clone under test
        Invoke-Git init --quiet --bare --initial-branch=main $origin
        Invoke-Git clone --quiet $origin $work
        Invoke-Git -C $work switch --quiet -c main
        Set-Content (Join-Path $work 'file') 'one'
        Invoke-Git -C $work add file
        Invoke-Git -C $work commit --quiet -m one
        Invoke-Git -C $work push --quiet origin main
        Invoke-Git clone --quiet $origin $clone
        $stamp = Join-Path $script:AgentSandboxStateDir '.agent-sandbox-updated'
    }
    AfterEach {
        foreach ($v in $saved.Keys) { [Environment]::SetEnvironmentVariable($v, $saved[$v]) }
        $env:AGENT_SANDBOX_NO_UPDATE = '1'
        Remove-Item $root -Recurse -Force -ErrorAction SilentlyContinue
    }

    It 'fast-forwards a clean clone on the default branch and says so' {
        $old = Get-Head $clone
        Push-Commit 'two'
        Push-Commit 'three'
        $out = Invoke-AgentSandboxSelfUpdate $clone 6>&1
        $out[-1] | Should -BeTrue
        Get-Head $clone | Should -Be (Get-Head $work)
        "$($out[0])$($out[1])" | Should -Be "[*] Updated Agent-Sandbox $old -> $(Get-Head $work) (2 commits)"
        $stamp | Should -Exist
    }

    It 'says nothing when the clone is already current' {
        Invoke-AgentSandboxSelfUpdate $clone 6>&1 | Should -Be @($false)
        $stamp | Should -Exist
    }

    It 'leaves a clone with local changes alone, and says how to update' {
        $old = Get-Head $clone
        Push-Commit 'two'
        Add-Content (Join-Path $clone 'file') 'mine'
        $out = Invoke-AgentSandboxSelfUpdate $clone 6>&1
        $out[-1] | Should -BeFalse
        Get-Head $clone | Should -Be $old
        "$($out[0])$($out[1])" | Should -BeLike "*Updates available, but $clone has local changes or commits*"
        "$($out[1])" | Should -BeLike "*git -C '$clone' pull*"
    }

    It 'leaves a clone with local commits alone' {
        Push-Commit 'two'
        Set-Content (Join-Path $clone 'other') 'mine'
        Invoke-Git -C $clone add other
        Invoke-Git -C $clone commit --quiet -m mine
        $mine = Get-Head $clone
        $out = Invoke-AgentSandboxSelfUpdate $clone 6>&1
        $out[-1] | Should -BeFalse
        Get-Head $clone | Should -Be $mine
        "$($out[0])$($out[1])" | Should -BeLike "*Updates available, but $clone has local changes or commits*"
    }

    It "doesn't count untracked files as local changes" {
        Push-Commit 'two'
        Set-Content (Join-Path $clone 'notes.txt') 'scratch'
        (Invoke-AgentSandboxSelfUpdate $clone 6>$null) | Should -BeTrue
        Get-Head $clone | Should -Be (Get-Head $work)
    }

    It 'does nothing, quietly, on another branch' {
        Invoke-Git -C $clone switch --quiet -c feature
        $old = Get-Head $clone
        Push-Commit 'two'
        Invoke-AgentSandboxSelfUpdate $clone 6>&1 | Should -Be @($false)
        Get-Head $clone | Should -Be $old
    }

    It "does nothing, quietly, in a folder that isn't a git clone" {
        $plain = Join-Path $root 'plain'
        New-Item -ItemType Directory -Force $plain | Out-Null
        Invoke-AgentSandboxSelfUpdate $plain 6>&1 | Should -Be @($false)
    }

    It 'does nothing, quietly, in a folder inside some other repo' {
        $sub = Join-Path $work 'sub'
        New-Item -ItemType Directory -Force $sub | Out-Null
        Invoke-AgentSandboxSelfUpdate $sub 6>&1 | Should -Be @($false)
    }

    It 'checks at most once a day' {
        Set-Content $stamp (Get-Date -Format o)
        $old = Get-Head $clone
        Push-Commit 'two'
        (Invoke-AgentSandboxSelfUpdate $clone 6>$null) | Should -BeFalse
        Get-Head $clone | Should -Be $old

        (Get-Item -Force $stamp).LastWriteTime = (Get-Date).AddDays(-2)
        (Invoke-AgentSandboxSelfUpdate $clone 6>$null) | Should -BeTrue
    }

    It 'AGENT_SANDBOX_NO_UPDATE=1 turns it off' {
        $old = Get-Head $clone
        Push-Commit 'two'
        $env:AGENT_SANDBOX_NO_UPDATE = '1'
        Invoke-AgentSandboxSelfUpdate $clone 6>&1 | Should -Be @($false)
        Get-Head $clone | Should -Be $old
        $stamp | Should -Not -Exist
    }

    It 'warns once on a failed fetch, keeps this version, and waits a day to retry' {
        Invoke-Git -C $clone remote set-url origin (Join-Path $root 'gone.git')
        $out = @(Invoke-AgentSandboxSelfUpdate $clone 6>&1)
        $out.Count | Should -Be 3   # marker, text, result
        $out[-1] | Should -BeFalse
        "$($out[0])$($out[1])" | Should -BeLike "``[!``] Couldn't check for updates to $clone*"
        "$($out[1])" | Should -BeLike "*git -C '$clone' pull --ff-only*"
        $stamp | Should -Exist
        Invoke-AgentSandboxSelfUpdate $clone 6>&1 | Should -Be @($false)
    }

    Context 'rerunning on the new wrapper' {
        BeforeEach {
            # A clone holding this wrapper, whose next commit on origin replaces the launch and the
            # host run, so a test can see which version ran. The new version points its state back
            # at this test's folder, as loading it resets that to $HOME.
            Copy-Item (Join-Path $RepoRoot 'agent-sandbox.ps1') (Join-Path $work 'agent-sandbox.ps1')
            Invoke-Git -C $work add agent-sandbox.ps1
            Invoke-Git -C $work commit --quiet -m wrapper
            Invoke-Git -C $work push --quiet origin main
            Invoke-Git -C $clone pull --quiet --ff-only
            . (Join-Path $clone 'agent-sandbox.ps1')
            $script:AgentSandboxStateDir = Join-Path $root 'home'
            $home2 = $script:AgentSandboxStateDir -replace "'", "''"
            Add-Content (Join-Path $work 'agent-sandbox.ps1') @(
                "`$script:AgentSandboxStateDir = '$home2'",
                'function Invoke-AgentSandbox { param([string]$Agent, [object[]]$AgentArgs) "new main: $Agent $AgentArgs" }',
                'function Invoke-AgentSandboxHost { param([string]$Agent, [object[]]$AgentArgs) "new host: $Agent $AgentArgs" }')
            Invoke-Git -C $work commit --quiet -am 'new wrapper'
            Invoke-Git -C $work push --quiet origin main
        }

        It 'agent-sandbox reruns on the new wrapper after an update' {
            $out = agent-sandbox --agent claude -p hi 6>&1
            ($out | ForEach-Object { "$_" }) -join "`n" | Should -BeLike '*`[`*`]*Updated Agent-Sandbox * (1 commit)*'
            $out[-1] | Should -Be 'new main: claude -p hi'
            Get-SbxCall | Should -BeNullOrEmpty
        }

        It 'claude reruns on the new wrapper after an update' {
            (claude -p hi 6>$null) | Should -Be 'new main: claude -p hi'
        }

        It 'claude-local reruns on the new wrapper after an update' {
            Mock Get-AgentSandboxHostCommand { , @('claude') }
            . (Join-Path $clone 'agent-sandbox.ps1')
            $script:AgentSandboxStateDir = Join-Path $root 'home'
            (claude-local -p hi 6>$null) | Should -Be 'new host: claude -p hi'
        }

        It 'keeps a shell that loaded the wrapper globally on the new version for its next command' {
            # As a profile does: a fresh pwsh, with the wrapper loaded at global scope.
            $wrapper = (Join-Path $clone 'agent-sandbox.ps1') -replace "'", "''"
            $cmd = ". '$wrapper'; `$script:AgentSandboxStateDir = '$home2'; claude -p one 6>`$null; claude -p two 6>`$null"
            $out = & (Get-Process -Id $PID).Path -NoProfile -NonInteractive -Command $cmd
            $out | Should -Be @('new main: claude -p one', 'new main: claude -p two')
        }

        It 'loads a wrapper changed on disk by anything else before the command runs' {
            Invoke-Git -C $clone pull --quiet --ff-only   # as by hand, or from another window
            $env:AGENT_SANDBOX_NO_UPDATE = '1'
            claude -p hi 6>&1 | Should -Be 'new main: claude -p hi'
            Get-SbxCall | Should -BeNullOrEmpty
        }

        It 'agent-sandbox loads a wrapper changed on disk too' {
            Invoke-Git -C $clone pull --quiet --ff-only
            $env:AGENT_SANDBOX_NO_UPDATE = '1'
            agent-sandbox --agent claude -p hi 6>&1 | Should -Be 'new main: claude -p hi'
        }

        It "tries a changed wrapper that can't be loaded once, not forever" {
            $env:AGENT_SANDBOX_NO_UPDATE = '1'
            function Invoke-AgentSandbox { param([string]$Agent, [object[]]$AgentArgs) "loaded main: $Agent $AgentArgs" }
            Set-Content (Join-Path $clone 'agent-sandbox.ps1') 'if ('
            $ErrorActionPreference = 'Continue'
            $out = try { claude -p hi 2>$null 6>$null } catch { claude -p hi 6>$null }
            $out | Should -Be 'loaded main: claude -p hi'
        }

        It "doesn't self-update for the agent list (no --agent)" {
            $old = Get-Head $clone
            try { agent-sandbox 6>$null 2>$null } catch { $null = $_ }
            Get-Head $clone | Should -Be $old
        }
    }
}
