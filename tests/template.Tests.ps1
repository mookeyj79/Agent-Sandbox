# Templates: each agent's sandboxes start from a saved template with the tooling installed.

BeforeDiscovery {
    $rows = @(Get-Content (Join-Path $PSScriptRoot 'agents.tsv') | Where-Object { $_ -and -not $_.StartsWith('#') } |
        ForEach-Object { @{ Id = ($_ -split "`t")[0] } })
}

BeforeAll {
    . (Join-Path $PSScriptRoot 'Helpers.ps1')
}

Describe 'templates' {
    BeforeEach {
        $savedPath = $env:PATH
        $root = Initialize-FakeSbx
        . (Join-Path $RepoRoot 'agent-sandbox.ps1')
        $env:_AGENT_SANDBOX_TEMPLATE_MODE = 'sync'
        $script:AgentSandboxStateDir = Join-Path $root 'home'
        # Skill sync and the image prune have their own tests; keep them quiet here.
        @($script:AgentSandboxOwnSkills) + $script:AgentSandboxSkillRepos |
            Set-Content (Join-Path $script:AgentSandboxStateDir '.agent-sandbox-skills-added')
        Set-Content (Join-Path $script:AgentSandboxStateDir '.agent-sandbox-skills-updated') (Get-Date -Format o)
        New-Item -ItemType Directory -Force (Join-Path $env:FAKE_SBX_DIR 'skills-store/land') | Out-Null
        # A cleanup already running elsewhere: the image prune skips.
        New-Item -ItemType Directory -Force (Join-Path $env:LOCALAPPDATA 'agent-sandbox') | Out-Null
        Set-Content (Join-Path $env:LOCALAPPDATA 'agent-sandbox' | Join-Path -ChildPath 'images.lock') $null
        $project = Join-Path $root 'My Project'
        New-Item -ItemType Directory -Force $project | Out-Null
        Push-Location $project
        $tdir = Join-Path $env:LOCALAPPDATA 'agent-sandbox' | Join-Path -ChildPath 'templates'
        $tools = "$(& git -C $RepoRoot hash-object sandbox/tools.sh)".Substring(0, 8)
        $base = "7e9ba32e28eb-$tools"
        $kit = "$base-$(Get-Date -Format yyyyMMdd)"   # the fake's default kit digest, cut to 12, the tooling's hash and today
        $new = "0123456789ab-$tools-$(Get-Date -Format yyyyMMdd)"   # the same for the changed kit
        $boxes = Join-Path $env:FAKE_SBX_DIR 'sandboxes'
        Remove-Item env:AGENT_SANDBOX_SHARE_HISTORY -ErrorAction SilentlyContinue
        function Get-SessionCreate { @(Get-SbxCall | Where-Object { $_ -like 'create *' -and $_ -notlike '*agent-sandbox-template-*' }) }
        function Get-Template { @(Get-Content (Join-Path $env:FAKE_SBX_DIR 'templates') -ErrorAction SilentlyContinue | ForEach-Object { ($_ -split ' ')[0] }) }
        function Set-BuiltOn($Day) {
            # Make claude's template one built on $Day.
            $f = Join-Path $env:FAKE_SBX_DIR 'templates'
            Set-FakeFile $f ((Get-Content -Raw $f) -replace "agent-sandbox-claude:$kit", "agent-sandbox-claude:$base-$Day")
            Set-Content (Join-Path $tdir 'claude') "agent-sandbox-claude:$base-$Day"
            Clear-SbxCall
        }
        function Clear-SbxCall { Set-Content (Join-Path $env:FAKE_SBX_DIR 'calls') -Value $null }
    }
    AfterEach {
        $env:PATH = $savedPath
        $env:_AGENT_SANDBOX_TEMPLATE_MODE = 'off'
        Pop-Location
        Remove-Item $root -Recurse -Force -ErrorAction SilentlyContinue
    }

    It 'the first <Id> start goes the normal way, then builds the template from a prep sandbox it removes' -ForEach $rows {
        $prep = "agent-sandbox-template-$Id"
        agent-sandbox --agent $Id 6>$null
        $calls = Get-SbxCall
        @(Get-SessionCreate)[0] | Should -BeLike "create --no-input --name $Id-* $Id $project *"
        $calls -ceq "create --no-input --name $prep $Id" | Should -Not -BeNullOrEmpty
        $calls -like "cp *sandbox ${prep}:/tmp/agent-sandbox" | Should -Not -BeNullOrEmpty
        $calls -ceq "exec $prep bash /tmp/agent-sandbox/setup.sh --template $Id" | Should -Not -BeNullOrEmpty
        @($calls | Where-Object { $_ -like "*$prep*" -and $_ -match '^(stop|template save|rm --force)' } | ForEach-Object { ($_ -split ' ')[0..1] -join ' ' }) |
            Should -Be @('rm --force', "stop $prep", 'template save', 'rm --force')
        $calls -ceq "template save --no-input $prep agent-sandbox-${Id}:$kit" | Should -Not -BeNullOrEmpty
        $calls -like "exec $prep bash /tmp/agent-sandbox/launch.sh*" | Should -BeNullOrEmpty
        Join-Path $boxes $prep | Should -Not -Exist
        (Get-Content -Raw (Join-Path $tdir $Id)).Trim() | Should -Be "agent-sandbox-${Id}:$kit"
    }

    It 'the second start creates from the template, with the same workspace and mounts, and builds nothing' {
        agent-sandbox --agent claude 6>$null
        Clear-SbxCall
        agent-sandbox --agent claude 6>$null
        $creates = @(Get-SessionCreate)
        $creates.Count | Should -Be 1
        $creates[0] | Should -BeLike "create --no-input --name claude-* -t agent-sandbox-claude:$kit claude $project *:/agent-sandbox-history:ro*"
        Get-SbxCall | Where-Object { $_ -like '*agent-sandbox-template-*' -or $_ -like 'template save*' } | Should -BeNullOrEmpty
        Get-SbxCall | Where-Object { $_ -like 'exec -i* claude-* bash /tmp/agent-sandbox/launch.sh --agent claude' } | Should -Not -BeNullOrEmpty
    }

    It "a changed kit: one normal start, then a rebuild that removes the old template's image" {
        agent-sandbox --agent claude 6>$null
        $oldImage = (@(Get-Content (Join-Path $env:FAKE_SBX_DIR 'templates'))[0] -split ' ')[1]
        Set-Content (Join-Path $env:FAKE_SBX_DIR 'kit-claude') '0123456789abcdef0123'
        Clear-SbxCall
        agent-sandbox --agent claude 6>$null
        $creates = @(Get-SessionCreate)
        @($creates | Where-Object { $_ -like '* -t *' }).Count | Should -Be 1
        @($creates | Where-Object { $_ -notlike '* -t *' }).Count | Should -Be 1
        Get-SbxCall | Where-Object { $_ -ceq "template save --no-input agent-sandbox-template-claude agent-sandbox-claude:$new" } | Should -Not -BeNullOrEmpty
        Get-SbxCall | Where-Object { $_ -ceq "template rm --force --no-input $oldImage" } | Should -Not -BeNullOrEmpty
        Get-Template | Should -Be @("agent-sandbox-claude:$new")
        Clear-SbxCall
        agent-sandbox --agent claude 6>$null
        @(Get-SessionCreate)[0] | Should -BeLike "* -t agent-sandbox-claude:$new claude *"
    }

    It 'changed tooling: one normal start, without trying the old template, then a rebuild' {
        agent-sandbox --agent claude 6>$null
        # As a template from before the tooling changed, or from before its hash or the day was in the tag.
        foreach ($old in '7e9ba32e28eb-00000000-20260101', $base, '7e9ba32e28eb') {
            Set-Content (Join-Path $tdir 'claude') "agent-sandbox-claude:$old"
            Clear-SbxCall
            $said = agent-sandbox --agent claude 6>&1 | Out-String
            $said | Should -Not -Match '\[!\]'
            $creates = @(Get-SessionCreate)
            $creates.Count | Should -Be 1
            $creates[0] | Should -Not -BeLike '* -t *'
            (Get-Content -Raw (Join-Path $tdir 'claude')).Trim() | Should -Be "agent-sandbox-claude:$kit"
        }
    }

    It 'an updated agent: the start uses the old template, then rebuilds it' {
        agent-sandbox --agent claude 6>$null
        Set-BuiltOn '20260101'
        Set-FakeFile (Join-Path $env:FAKE_SBX_DIR 'prepare-says') 'agent-updated'
        $out = agent-sandbox --agent claude 6>&1 | Out-String
        $out | Should -Not -BeLike '*agent-updated*'
        $creates = @(Get-SessionCreate)
        $creates.Count | Should -Be 1
        $creates[0] | Should -BeLike "* -t agent-sandbox-claude:$base-20260101 claude *"
        (Get-Content -Raw (Join-Path $tdir 'claude')).Trim() | Should -Be "agent-sandbox-claude:$kit"
        # This session runs on the old image, so the rebuild leaves it for the daily image prune.
        Get-SbxCall | Where-Object { $_ -like 'template rm*' } | Should -BeNullOrEmpty
    }

    It "an updated agent rebuilds the template once a day, and an old template alone doesn't" {
        agent-sandbox --agent claude 6>$null
        Clear-SbxCall
        $says = Join-Path $env:FAKE_SBX_DIR 'prepare-says'
        Set-FakeFile $says 'agent-updated'
        agent-sandbox --agent claude 6>$null
        Get-SbxCall | Where-Object { $_ -like 'template save*' } | Should -BeNullOrEmpty
        Remove-Item $says
        Set-BuiltOn '20260101'
        agent-sandbox --agent claude 6>$null
        Get-SbxCall | Where-Object { $_ -like 'template save*' } | Should -BeNullOrEmpty
        @(Get-SessionCreate)[0] | Should -BeLike "* -t agent-sandbox-claude:$base-20260101 claude *"
    }

    It 'a failed create from the template falls back to the kit with a warning, then rebuilds' {
        agent-sandbox --agent claude 6>$null
        New-Item -ItemType File (Join-Path $env:FAKE_SBX_DIR 'template-create-fails') | Out-Null
        Clear-SbxCall
        $said = agent-sandbox --agent claude 6>&1 | Out-String
        $said | Should -BeLike "*``[!``]*Couldn't create claude-* from template agent-sandbox-claude:$kit, so it starts from claude's kit*sbx said: error: request failed: 403 Forbidden: pull failed for image `"agent-sandbox-claude:$kit`"*"
        @(Get-SessionCreate | Where-Object { $_ -notlike '* -t *' }).Count | Should -Be 1
        Get-SbxCall | Where-Object { $_ -like 'exec -i* claude-* bash /tmp/agent-sandbox/launch.sh*' } | Should -Not -BeNullOrEmpty
        Get-SbxCall | Where-Object { $_ -like 'template save *' } | Should -Not -BeNullOrEmpty
    }

    It 'a failed save falls back to the normal start, removes the prep sandbox, and warns at the next start' {
        $fail = Join-Path $env:FAKE_SBX_DIR 'template-save-fails'
        New-Item -ItemType File $fail | Out-Null
        $said = agent-sandbox --agent claude 6>&1 | Out-String
        $said | Should -Not -Match '\[!\]'
        Join-Path $boxes 'agent-sandbox-template-claude' | Should -Not -Exist
        Join-Path $tdir 'claude' | Should -Not -Exist
        Remove-Item $fail
        Clear-SbxCall
        $said = agent-sandbox --agent claude 6>&1 | Out-String
        $said | Should -BeLike "*``[!``]*Couldn't build claude's template (sbx template save --no-input agent-sandbox-template-claude agent-sandbox-claude:$kit failed)*The next claude start tries again.*"
        @(Get-SessionCreate | Where-Object { $_ -like '* -t *' }).Count | Should -Be 0
        (Get-Content -Raw (Join-Path $tdir 'claude')).Trim() | Should -Be "agent-sandbox-claude:$kit"
        Join-Path $tdir 'claude.warning' | Should -Not -Exist
    }

    It 'a failed tooling install keeps no template and names the log' {
        New-Item -ItemType File (Join-Path $env:FAKE_SBX_DIR 'template-setup-fails') | Out-Null
        agent-sandbox --agent claude 6>$null
        Get-SbxCall | Where-Object { $_ -like 'template save*' } | Should -BeNullOrEmpty
        Join-Path $boxes 'agent-sandbox-template-claude' | Should -Not -Exist
        Get-Content -Raw (Join-Path $tdir 'claude.warning') | Should -BeLike "Couldn't build claude's template (installing prek failed; log: $(Join-Path $tdir 'claude.failed.log'))*"
        # A build that works keeps the failed one's log.
        Remove-Item (Join-Path $env:FAKE_SBX_DIR 'template-setup-fails')
        agent-sandbox --agent claude 6>$null
        Join-Path $tdir 'claude' | Should -Exist
        Get-Content -Raw (Join-Path $tdir 'claude.failed.log') | Should -BeLike '*failed to install: prek*'
    }

    It "a start that began without a template doesn't build one another window has saved since" {
        agent-sandbox --agent claude 6>$null
        Clear-SbxCall
        Invoke-AgentSandboxTemplateBuild claude 7e9ba32e28eb ''
        Get-SbxCall | Should -BeNullOrEmpty
        Join-Path $tdir 'claude.lock' | Should -Not -Exist
        # One that was there at the start is rebuilt.
        Invoke-AgentSandboxTemplateBuild claude 7e9ba32e28eb "agent-sandbox-claude:$kit"
        Get-SbxCall | Where-Object { $_ -like 'template save *' } | Should -Not -BeNullOrEmpty
    }

    It 'a failed rebuild says the earlier template is still used' {
        agent-sandbox --agent claude 6>$null
        New-Item -ItemType File (Join-Path $env:FAKE_SBX_DIR 'template-setup-fails') | Out-Null
        Invoke-AgentSandboxTemplateBuild claude 7e9ba32e28eb "agent-sandbox-claude:$kit"
        (Get-Content -Raw (Join-Path $tdir 'claude.warning')).Trim() |
            Should -Be "Couldn't rebuild claude's template (installing prek failed; log: $(Join-Path $tdir 'claude.failed.log')), so claude sandboxes still start from the earlier one."
        (Get-Content -Raw (Join-Path $tdir 'claude')).Trim() | Should -Be "agent-sandbox-claude:$kit"
    }

    It "a build already running for the agent isn't started twice; a lock over an hour old is taken over" {
        New-Item -ItemType Directory -Force $tdir | Out-Null
        $lock = New-Item -ItemType File (Join-Path $tdir 'claude.lock')
        agent-sandbox --agent claude 6>$null
        Get-SbxCall | Where-Object { $_ -like '*agent-sandbox-template-*' } | Should -BeNullOrEmpty
        $lock.LastWriteTime = (Get-Date).AddHours(-2)
        agent-sandbox --agent claude 6>$null
        Get-SbxCall | Where-Object { $_ -like 'template save *' } | Should -Not -BeNullOrEmpty
        Join-Path $tdir 'claude.lock' | Should -Not -Exist
    }

    It "an old template a running sandbox still uses isn't removed" {
        agent-sandbox --agent claude 6>$null
        New-FakeSandbox 'other-window' 'running'
        Set-FakeFile (Join-Path $boxes 'other-window/template') "agent-sandbox-claude:$kit"
        Set-Content (Join-Path $env:FAKE_SBX_DIR 'kit-claude') '0123456789abcdef0123'
        Clear-SbxCall
        agent-sandbox --agent claude 6>$null
        Get-SbxCall | Where-Object { $_ -like 'template save *' } | Should -Not -BeNullOrEmpty
        Get-SbxCall | Where-Object { $_ -like 'template rm*' } | Should -BeNullOrEmpty
        Get-Template | Sort-Object | Should -Be @("agent-sandbox-claude:$new", "agent-sandbox-claude:$kit")
    }

    It "a workspace sbx refuses gives sbx's reason, without a template warning" {
        agent-sandbox --agent claude 6>$null
        New-Item -ItemType File (Join-Path $env:FAKE_SBX_DIR 'workspace-sensitive') | Out-Null
        $said = agent-sandbox --agent claude 6>&1 | Out-String
        $said | Should -BeLike "*can't be a sandbox workspace*"
        $said | Should -Not -BeLike '*from template*'
    }

    It 'the sweep leaves a stopped prep sandbox alone while its build holds the lock (it is stopped to be saved)' {
        New-Item -ItemType Directory -Force $tdir | Out-Null
        Set-Content (Join-Path $tdir 'claude.lock') $null
        $env:_AGENT_SANDBOX_TEMPLATE_MODE = 'off'
        New-FakeSandbox 'agent-sandbox-template-claude' 'stopped'
        agent-sandbox --agent claude 6>$null
        Get-SbxCall | Where-Object { $_ -like 'exec agent-sandbox-template-claude *' } | Should -BeNullOrEmpty
        Join-Path $boxes 'agent-sandbox-template-claude' | Should -Exist
    }

    It 'outside the tests the build is handed to a hidden PowerShell, so the session starts at once' {
        Remove-Item env:_AGENT_SANDBOX_TEMPLATE_MODE
        Mock Start-Process {}
        agent-sandbox --agent claude 6>$null
        Get-SbxCall | Where-Object { $_ -like '*agent-sandbox-template-*' } | Should -BeNullOrEmpty
        Should -Invoke Start-Process -Times 1 -Exactly -ParameterFilter {
            $WindowStyle -eq 'Hidden' -and $ArgumentList[-2] -eq '-EncodedCommand' -and
            [Text.Encoding]::Unicode.GetString([Convert]::FromBase64String($ArgumentList[-1])) -like "*agent-sandbox.ps1'; *Invoke-AgentSandboxTemplateBuild 'claude' '7e9ba32e28eb' ''"
        }
    }

    It 'the image prune keeps the current template and removes a stale one' {
        Set-Content (Join-Path $env:FAKE_SBX_DIR 'images') @(
            'docker.io/library/agent-sandbox-claude 0123456789ab aaaa00000001 0 1d',
            'docker.io/library/agent-sandbox-claude 7e9ba32e28eb bbbb00000002 0 1w',
            'docker.io/library/sandbox-kit-assembled 5aafdd24bb2a65a8 bbbb00000002 0 1w',
            'docker.io/library/sandbox-kit-assembled 1111222233334444 cccc00000003 0 3d',
            'docker.io/sbx/claude <none> cccc00000003 0 3d')
        Remove-Item -Force (Join-Path $env:LOCALAPPDATA 'agent-sandbox' | Join-Path -ChildPath 'images.lock')
        Write-AgentSandboxStarted claude
        Invoke-AgentSandboxImagePrune 6>$null
        @(Get-SbxCall | Where-Object { $_ -like 'template rm*' }) | Should -Be @('template rm --force --no-input bbbb00000002')
    }
}
