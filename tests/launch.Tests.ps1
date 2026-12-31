# The whole launch, end to end against the fake sbx: `agent-sandbox --agent <id>` and `claude`.
# Agent-neutral cases run once per row of tests/agents.tsv.

BeforeDiscovery {
    $rows = @(Get-Content (Join-Path $PSScriptRoot 'agents.tsv') | Where-Object { $_ -and -not $_.StartsWith('#') } |
        ForEach-Object { $f = $_ -split "`t"; @{ Id = $f[0]; Skills = $f[3]; Settings = @($f[4] -split ' ' | Where-Object { $_ }) } })
}

BeforeAll {
    . (Join-Path $PSScriptRoot 'Helpers.ps1')
}

Describe 'launch' {
    BeforeEach {
        $savedPath = $env:PATH
        $root = Initialize-FakeSbx
        . (Join-Path $RepoRoot 'agent-sandbox.ps1')
        $script:AgentSandboxStateDir = Join-Path $root 'home'
        # Skill sync has its own tests; keep it quiet here.
        @($script:AgentSandboxOwnSkills) + $script:AgentSandboxSkillRepos |
            Set-Content (Join-Path $script:AgentSandboxStateDir '.agent-sandbox-skills-added')
        Set-Content (Join-Path $script:AgentSandboxStateDir '.agent-sandbox-skills-updated') (Get-Date -Format o)
        $project = Join-Path $root 'My Project'
        New-Item -ItemType Directory -Force $project | Out-Null
        Push-Location $project
        $key = Get-AgentSandboxProjectKey $project
        $store = Join-Path $env:LOCALAPPDATA 'agent-sandbox' | Join-Path -ChildPath 'history' | Join-Path -ChildPath 'claude' |
            Join-Path -ChildPath $key
        $boxes = Join-Path $env:FAKE_SBX_DIR 'sandboxes'
        foreach ($v in 'AGENT_SANDBOX_CLAUDE_MODEL', 'AGENT_SANDBOX_CLAUDE_EFFORT', 'AGENT_SANDBOX_CLAUDE_PERMISSION_MODE', 'AGENT_SANDBOX_SHARE_HISTORY',
                       'AGENT_SANDBOX_OPENCODE_CLAUDE_SUBSCRIPTION') {
            Remove-Item "env:$v" -ErrorAction SilentlyContinue
        }
    }
    AfterEach {
        $env:PATH = $savedPath
        Pop-Location
        Remove-Item $root -Recurse -Force -ErrorAction SilentlyContinue
    }

    It 'runs <Id> in a new sandbox, then saves its history and deletes it' -ForEach $rows {
        $s = Join-Path $env:LOCALAPPDATA 'agent-sandbox' | Join-Path -ChildPath 'history' | Join-Path -ChildPath $Id |
            Join-Path -ChildPath $key
        Set-FakeFile (Join-Path $s 'old') 'kept'
        # What the agent's save step writes to out/.
        Set-FakeFile (Join-Path $env:FAKE_SBX_DIR 'save/sub/new') 'new'
        agent-sandbox --agent $Id --resume 'two words' 6>$null
        $calls = Get-SbxCall
        $create = ($calls -like 'create --no-input --name *')[0]
        $create | Should -BeLike "create --no-input --name $Id-$key-???? $Id $project *"
        $box = ($create -split ' ')[3]
        $calls -like "cp *sandbox ${box}:/tmp/agent-sandbox" | Should -Not -BeNullOrEmpty
        $calls -like "cp *$Id?$key ${box}:/tmp/agent-sandbox/history" | Should -Not -BeNullOrEmpty
        $calls -like "exec $box bash /tmp/agent-sandbox/setup.sh --agent $Id *" | Should -Not -BeNullOrEmpty
        $calls -like "exec -i* $box bash /tmp/agent-sandbox/launch.sh --agent $Id --resume two words" | Should -Not -BeNullOrEmpty
        $calls -ceq "exec $box bash /tmp/agent-sandbox/setup.sh --agent $Id --save" | Should -Not -BeNullOrEmpty
        $calls -like "cp ${box}:/tmp/agent-sandbox/out *" | Should -Not -BeNullOrEmpty
        $calls -ceq "rm --force $box" | Should -Not -BeNullOrEmpty
        Get-Content -Raw (Join-Path $s 'old') | Should -Be 'kept'
        Get-Content -Raw (Join-Path $s 'sub/new') | Should -Be 'new'
        @(Get-ChildItem $boxes) | Should -HaveCount 0
    }

    It 'runs Claude Code from claude as before: agent-sandbox --agent claude' {
        claude --resume 6>$null
        $calls = Get-SbxCall
        ($calls -like 'create --no-input --name *')[0] | Should -BeLike "create --no-input --name claude-$key-???? claude $project *"
        $calls -like 'exec * bash /tmp/agent-sandbox/launch.sh --agent claude --resume' | Should -Not -BeNullOrEmpty
    }

    It "passes <Id>'s settings on by name, as set, set-but-empty, or not set" -ForEach $rows {
        # The first setting set, the second set to '' (deleted before PowerShell 7.5, so not set;
        # kept empty from 7.5 on), the rest not set.
        $want = for ($i = 0; $i -lt $Settings.Count; $i++) {
            $v = $Settings[$i]
            switch ($i) {
                0 { Set-Item "env:$v" 'x1'; "$v=x1" }
                1 { Set-Item "env:$v" ''; "$v(-|=)" }
                default { Remove-Item "env:$v" -ErrorAction SilentlyContinue; "$v-" }
            }
        }
        agent-sandbox --agent $Id 6>$null
        foreach ($v in $Settings) { Remove-Item "env:$v" -ErrorAction SilentlyContinue }
        # The wrapper's own SBX_SECRETS (opencode only) and HOST_DIR come after the user's settings.
        Get-SbxCall | Where-Object { $_ -like 'exec *setup.sh --agent *' -and $_ -notlike '* --save' } |
            ForEach-Object { $_ -replace ' HOST_DIR=.*$', '' -replace ' SBX_SECRETS=\S*$', '' } |
            Should -Match ("setup\.sh --agent $Id" + (($want | ForEach-Object { " $_" }) -join '') + '$')
    }

    It "doesn't start <Id> in a sandbox whose setup failed" -ForEach $rows {
        New-Item -ItemType File (Join-Path $env:FAKE_SBX_DIR 'setup-fails') | Out-Null
        $out = (agent-sandbox --agent $Id 6>&1) -join "`n"
        $out | Should -Match "\[X\]\s+Setting up $Id-$key-.*failed, so $Id wasn't started"
        Get-SbxCall | Where-Object { $_ -like '*launch.sh*' } | Should -BeNullOrEmpty
    }

    It "keeps <Id>'s sandbox, stopped, when its history can't be saved" -ForEach $rows {
        New-Item -ItemType File (Join-Path $env:FAKE_SBX_DIR 'save-fails') | Out-Null
        $out = (agent-sandbox --agent $Id 6>&1) -join "`n"
        $out | Should -Match "\[!\]\s+Couldn't save history from $Id-$key-.*, so the sandbox was kept"
        $name = @(Get-ChildItem $boxes -Name)[0]
        Get-Content -Raw (Join-Path $boxes "$name/status") | Should -Be 'stopped'
        Get-SbxCall | Where-Object { $_ -ceq "rm --force $name" } | Should -BeNullOrEmpty
    }

    It "copies the host skills store into <Id>'s sandbox before setup only if its row says copy" -ForEach $rows {
        $skillsStore = Join-Path $env:FAKE_SBX_DIR 'skills-store'
        Set-FakeFile (Join-Path $skillsStore 'land/SKILL.md') 'hi'
        New-Item -ItemType Directory -Force (Join-Path $skillsStore 'tdd') | Out-Null
        agent-sandbox --agent $Id 6>$null
        $calls = Get-SbxCall
        $box = (($calls -like 'create --no-input --name *')[0] -split ' ')[3]
        $copy = [array]::IndexOf($calls, "cp $skillsStore ${box}:/tmp/agent-sandbox/skills")
        if ($Skills -eq 'copy') {
            $copy | Should -BeGreaterOrEqual 0
            # The prepare call, whatever settings the row passes after the agent.
            $prepare = [array]::FindIndex([string[]]$calls, [Predicate[string]] { param($c) $c -like "exec $box bash /tmp/agent-sandbox/setup.sh --agent $Id*" })
            $prepare | Should -BeGreaterOrEqual 0
            $copy | Should -BeLessThan $prepare
        } else {
            $calls -like 'cp *skills*' | Should -BeNullOrEmpty
        }
    }

    It 'starts <Id> without a copy when no skills are installed' -ForEach @($rows | Where-Object { $_.Skills -eq 'copy' }) {
        agent-sandbox --agent $Id 6>$null
        $calls = Get-SbxCall
        $calls -like 'skills ls*' | Should -Not -BeNullOrEmpty
        $calls -like 'cp *:/tmp/agent-sandbox/skills' | Should -BeNullOrEmpty
        $calls -like '*launch.sh*' | Should -Not -BeNullOrEmpty
    }

    It "doesn't start <Id> when the skills can't be copied in" -ForEach @($rows | Where-Object { $_.Skills -eq 'copy' }) {
        Set-FakeFile (Join-Path $env:FAKE_SBX_DIR 'skills-store/land/SKILL.md') 'hi'
        foreach ($fail in 'skills-cp-fails', 'skills-ls-fails') {
            Set-Content (Join-Path $env:FAKE_SBX_DIR 'calls') ''
            Set-FakeFile (Join-Path $env:FAKE_SBX_DIR $fail) ''
            $out = (agent-sandbox --agent $Id 6>&1) -join "`n"
            Remove-Item (Join-Path $env:FAKE_SBX_DIR $fail)
            $out | Should -Match "\[X\]\s+Couldn't copy the host's skills into $Id-$key-.*so $Id wasn't started"
            Get-SbxCall | Where-Object { $_ -like "*setup.sh --agent $Id" } | Should -BeNullOrEmpty
            Get-SbxCall | Where-Object { $_ -like '*launch.sh*' } | Should -BeNullOrEmpty
        }
    }

    It 'mounts earlier sessions read-only unless turned off' {
        claude 6>$null
        Get-SbxCall | Where-Object { $_ -like 'create *' } | Should -BeLike '*:/agent-sandbox-history:ro*'
        Set-Content (Join-Path $env:FAKE_SBX_DIR 'calls') ''
        $env:AGENT_SANDBOX_SHARE_HISTORY = '0'
        claude 6>$null
        Get-SbxCall | Where-Object { $_ -like 'create *' } | Should -Not -BeLike '*history:ro*'
    }

    It 'sizes each sandbox at 4 CPUs and 4g unless told otherwise' {
        Remove-Item env:AGENT_SANDBOX_CPUS, env:AGENT_SANDBOX_MEMORY
        $n = [Math]::Min(4, [Environment]::ProcessorCount)
        claude 6>$null
        Get-SbxCall | Where-Object { $_ -like 'create *' } | Should -BeLike "create --no-input --cpus $n --memory 4g --name claude-$key-*"
        Set-Content (Join-Path $env:FAKE_SBX_DIR 'calls') ''
        $env:AGENT_SANDBOX_CPUS = '1'
        $env:AGENT_SANDBOX_MEMORY = '6144m'
        claude 6>$null
        Get-SbxCall | Where-Object { $_ -like 'create *' } | Should -BeLike 'create --no-input --cpus 1 --memory 6144m --name *'
    }

    It 'never asks for more CPUs than the host has' {
        $env:AGENT_SANDBOX_CPUS = '100000'
        claude 6>$null
        Get-SbxCall | Where-Object { $_ -like 'create *' } | Should -BeLike "create --no-input --cpus $([Environment]::ProcessorCount) --name *"
    }

    It 'a bad or unset size leaves it to sbx; a bad one says so' {
        $env:AGENT_SANDBOX_CPUS = 'lots'
        $env:AGENT_SANDBOX_MEMORY = '4GB'
        $out = (claude 6>&1) -join "`n"
        $out | Should -Match "\[!\]\s+AGENT_SANDBOX_CPUS=lots isn't a whole number"
        $out | Should -Match "\[!\]\s+AGENT_SANDBOX_MEMORY=4GB isn't a size"
        Get-SbxCall | Where-Object { $_ -like 'create *' } | Should -BeLike 'create --no-input --name *'
    }

    It 'creates the history folder before mounting it, so sbx has nothing to ask' {
        Remove-Item (Join-Path $env:LOCALAPPDATA 'agent-sandbox') -Recurse -Force -ErrorAction SilentlyContinue
        $out = (claude 6>&1) -join "`n"
        Test-Path (Join-Path $env:LOCALAPPDATA 'agent-sandbox' | Join-Path -ChildPath 'history') | Should -BeTrue
        @(Get-SbxCall | Where-Object { $_ -like 'create *' }) | Should -HaveCount 1
        $out | Should -Not -Match "couldn't mount earlier sessions"
    }

    It 'starts without the mounts if sbx rejects them' {
        New-Item -ItemType File (Join-Path $env:FAKE_SBX_DIR 'create-fails-with-mounts') | Out-Null
        $out = (claude 6>&1) -join "`n"
        $out | Should -Match "couldn't mount earlier sessions, starting without them"
        # Both lines carry the tag with the wrapper's commit.
        $out | Should -Match '\[!\]\s+These mounts need sbx 0\.51\.0 or newer'
        @(Get-SbxCall | Where-Object { $_ -like 'create *' }) | Should -HaveCount 2
        Get-SbxCall | Where-Object { $_ -like 'exec *launch.sh --agent claude' } | Should -Not -BeNullOrEmpty
    }

    It "stops at once with a plain message when the folder can't be a workspace" {
        New-Item -ItemType File (Join-Path $env:FAKE_SBX_DIR 'workspace-sensitive') | Out-Null
        $out = (claude 6>&1) -join "`n"
        $out | Should -Match "\[X\]\s+.*can't be a sandbox workspace"
        $out | Should -Not -Match "couldn't mount earlier sessions"
        $out | Should -Not -Match 'sbx version'
        @(Get-SbxCall | Where-Object { $_ -like 'create *' }) | Should -HaveCount 1
        Get-SbxCall | Where-Object { $_ -like 'exec *' } | Should -BeNullOrEmpty
    }

    It 'stops at once and says how to sign in when the Docker sign-in has expired' {
        New-Item -ItemType File (Join-Path $env:FAKE_SBX_DIR 'signed-out') | Out-Null
        $out = (claude 6>&1) -join "`n"
        $out | Should -Match '\[X\]\s+.*sbx logout.*sbx login'
        $out | Should -Not -Match "couldn't mount earlier sessions"
        $out | Should -Not -Match 'sbx version'
        @(Get-SbxCall | Where-Object { $_ -like 'create *' }) | Should -HaveCount 1
        Get-SbxCall | Where-Object { $_ -match '^log(in|out)' } | Should -BeNullOrEmpty
        Get-SbxCall | Where-Object { $_ -like 'exec *' } | Should -BeNullOrEmpty
    }

    It 'sends a leftover sandbox to the longest id its name starts with' {
        # A test-only row, docker, ahead of docker-agent: no real id starts another one yet.
        $script:AgentSandboxAgents.Insert(1, 'docker', @{ Host = 'docker'; Defines = $true; Skills = 'kit'; Settings = @() })
        New-FakeSandbox "docker-agent-$key-old1" stopped
        Set-FakeFile (Join-Path $env:FAKE_SBX_DIR 'save/from-old1') 'saved'
        claude 6>$null
        Get-SbxCall | Where-Object { $_ -ceq "exec docker-agent-$key-old1 bash /tmp/agent-sandbox/setup.sh --agent docker-agent --save" } |
            Should -Not -BeNullOrEmpty
        $history = Join-Path $env:LOCALAPPDATA 'agent-sandbox' | Join-Path -ChildPath 'history'
        Get-Content -Raw (Join-Path $history 'docker-agent' | Join-Path -ChildPath $key | Join-Path -ChildPath 'from-old1') | Should -Be 'saved'
        Join-Path $history 'docker' | Should -Not -Exist
    }

    It "cleans up <Id>'s leftover sandbox from an earlier window before starting" -ForEach $rows {
        New-FakeSandbox "$Id-$key-old1" stopped
        Set-FakeFile (Join-Path $env:FAKE_SBX_DIR 'save/from-old1') $Id
        $out = (claude 6>&1) -join "`n"
        $out | Should -Match "cleaning up leftover sandbox $Id-$key-old1"
        Get-SbxCall | Where-Object { $_ -ceq "exec $Id-$key-old1 bash /tmp/agent-sandbox/setup.sh --agent $Id --save" } |
            Should -Not -BeNullOrEmpty
        $s = Join-Path $env:LOCALAPPDATA 'agent-sandbox' | Join-Path -ChildPath 'history' | Join-Path -ChildPath $Id |
            Join-Path -ChildPath $key
        Get-Content -Raw (Join-Path $s 'from-old1') | Should -Be $Id
        Join-Path $boxes "$Id-$key-old1" | Should -Not -Exist
    }

    It "removes a template build's prep sandbox left by a build that died, and not one a build is using" {
        $tdir = Join-Path $env:LOCALAPPDATA 'agent-sandbox' | Join-Path -ChildPath 'templates'
        New-Item -ItemType Directory -Force $tdir | Out-Null
        New-FakeSandbox agent-sandbox-template-opencode stopped
        New-FakeSandbox agent-sandbox-template-codex running
        Set-Content (Join-Path $tdir 'codex.lock') $null
        (Get-Item (Join-Path $tdir 'codex.lock')).LastWriteTime = (Get-Date).AddHours(-2)
        New-FakeSandbox agent-sandbox-template-claude running
        Set-Content (Join-Path $tdir 'claude.lock') $null
        $out = (claude 6>&1) -join "`n"
        Get-Content -Raw (Join-Path $env:LOCALAPPDATA 'agent-sandbox/launch.log') | Should -Match 'removing leftover template build sandbox agent-sandbox-template-opencode'
        Join-Path $boxes 'agent-sandbox-template-opencode' | Should -Not -Exist
        Join-Path $boxes 'agent-sandbox-template-codex' | Should -Not -Exist
        Join-Path $boxes 'agent-sandbox-template-claude' | Should -Exist
    }

    It "records <Id>'s start, for the image prune" -ForEach $rows {
        agent-sandbox --agent $Id 6>$null | Out-Null
        Join-Path $env:LOCALAPPDATA 'agent-sandbox' | Join-Path -ChildPath 'started' | Join-Path -ChildPath $Id |
            Should -Exist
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

    It 'AGENT_SANDBOX_NO_SANDBOX runs the host claude' {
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
        $env:AGENT_SANDBOX_NO_SANDBOX = '1'
        try { claude -p hi 6>&1 | Should -Be 'host claude -p hi' } finally { Remove-Item env:AGENT_SANDBOX_NO_SANDBOX }
        Get-SbxCall | Should -BeNullOrEmpty
    }

    It "claude-local fails when there's no host claude" {
        # A fresh shell, with every folder holding a claude taken off PATH.
        $sep = [IO.Path]::PathSeparator
        $env:PATH = ($env:PATH -split $sep | Where-Object {
            $_ -and -not (Get-ChildItem -Path $_ -Filter 'claude*' -File -ErrorAction SilentlyContinue)
        }) -join $sep
        $shell = (Get-Process -Id $PID).Path
        $code = & $shell -NoProfile -Command {
            param($Wrapper)
            . $Wrapper
            $ErrorActionPreference = 'Continue'
            claude-local -p hi 2>$null
            $global:LASTEXITCODE
        } -args (Join-Path $RepoRoot 'agent-sandbox.ps1')
        $code | Should -Be 127
    }

    It 'says which commit of the wrapper is running' {
        $rev = & git -C $RepoRoot rev-parse --short HEAD
        $out = (claude 6>&1) -join "`n"
        $log = Get-Content -Raw (Join-Path $env:LOCALAPPDATA 'agent-sandbox/launch.log')
        $log | Should -Match ([regex]::Escape("agent-sandbox ($rev): --agent claude"))
        $log | Should -Match ([regex]::Escape("[*] Starting claude-$key-"))
    }

    It 'removes unused images only after its own sandbox exists, so its image is kept' {
        claude 6>&1 | Out-Null
        @(Get-SbxCall | Where-Object { $_ -match '^(create|df) ' } | ForEach-Object { ($_ -split ' ')[0] }) |
            Should -Be @('create', 'df')
    }

    Context "The host's sbx secrets, for OpenCode's providers" {
        It "passes OpenCode's setup the global secrets and this sandbox's, OAuth ones marked" {
            Set-FakeFile (Join-Path $env:FAKE_SBX_DIR 'secrets') (@(
                '(global)                                service   github      (stored)'
                'claude-other-c0a307ea-fry4              service   groq        (stored)'
                '(global)                                service   anthropic   (oauth configured)'
                '{sandbox}                               service   mistral     (stored)'
                '(global)                                service   openai      (oauth configured)') -join "`n")
            agent-sandbox --agent opencode 6>$null
            Get-SbxCall | Where-Object { $_ -like 'exec *setup.sh --agent opencode AGENT*' } |
                Should -BeLike '* SBX_SECRETS=github,anthropic:oauth,mistral,openai:oauth HOST_DIR=*'
            # Only OpenCode uses them.
            Remove-Item (Join-Path $env:FAKE_SBX_DIR 'calls')
            agent-sandbox --agent claude 6>$null
            Get-SbxCall | Where-Object { $_ -like '*SBX_SECRETS*' } | Should -BeNullOrEmpty
        }

        It 'passes an empty SBX_SECRETS with no secrets, and none when sbx cannot list them' {
            agent-sandbox --agent opencode 6>$null
            Get-SbxCall | Where-Object { $_ -like 'exec *setup.sh --agent opencode AGENT*' } | Should -BeLike '* SBX_SECRETS= HOST_DIR=*'
            Remove-Item (Join-Path $env:FAKE_SBX_DIR 'calls')
            Set-FakeFile (Join-Path $env:FAKE_SBX_DIR 'secret-ls-fails') ''
            agent-sandbox --agent opencode 6>$null
            Get-SbxCall | Where-Object { $_ -like '*SBX_SECRETS*' } | Should -BeNullOrEmpty
        }
    }

    Context 'Claude subscription in OpenCode' {
        BeforeEach {
            $sub = Join-Path $env:LOCALAPPDATA 'agent-sandbox' | Join-Path -ChildPath 'claude-subscription'
            function Get-LoginFile([string]$Token, [long]$ExpiresAt, [long]$RefreshExpiresAt = 0) {
                $refresh = if ($RefreshExpiresAt) { ',"refreshTokenExpiresAt":' + $RefreshExpiresAt } else { '' }
                '{"claudeAiOauth":{"accessToken":"' + $Token + '","refreshToken":"r","expiresAt":' + $ExpiresAt + $refresh + '}}'
            }
            function Get-Token([string]$Path) { ((Get-Content -Raw $Path) | ConvertFrom-Json).claudeAiOauth.accessToken }
        }
        AfterEach { Remove-Item env:AGENT_SANDBOX_OPENCODE_CLAUDE_SUBSCRIPTION -ErrorAction SilentlyContinue }

        It 'copies the saved login and claude in, and close keeps them outside the history store' {
            $env:AGENT_SANDBOX_OPENCODE_CLAUDE_SUBSCRIPTION = '1'
            Set-FakeFile (Join-Path $sub 'claude') 'old-claude'
            Set-FakeFile (Join-Path $sub '.credentials.json') (Get-LoginFile 'saved' 100)
            Set-FakeFile (Join-Path $env:FAKE_SBX_DIR 'save-subscription/.credentials.json') (Get-LoginFile 'refreshed' 200)
            Set-FakeFile (Join-Path $env:FAKE_SBX_DIR 'save-subscription/claude') 'new-claude'
            agent-sandbox --agent opencode 6>$null
            $calls = Get-SbxCall
            $box = (($calls -like 'create --no-input --name *')[0] -split ' ')[3]
            $calls -ceq "cp $sub ${box}:/tmp/agent-sandbox/claude-subscription" | Should -Not -BeNullOrEmpty
            # The host's own login never goes in.
            $calls -like '*.credentials.json*' | Should -BeNullOrEmpty
            $calls -like "cp ${box}:/tmp/agent-sandbox/claude-subscription-out *" | Should -Not -BeNullOrEmpty
            Get-Token (Join-Path $sub '.credentials.json') | Should -Be 'refreshed'
            Get-Content -Raw (Join-Path $sub 'claude') | Should -Be 'new-claude'
            $ostore = Join-Path $env:LOCALAPPDATA 'agent-sandbox' | Join-Path -ChildPath 'history' | Join-Path -ChildPath 'opencode'
            @(Get-ChildItem -Recurse -Force $ostore -Include '.credentials.json', 'claude') | Should -BeNullOrEmpty
        }

        It 'keeps the newest saved login' {
            $env:AGENT_SANDBOX_OPENCODE_CLAUDE_SUBSCRIPTION = '1'
            # Another window saved a newer login meanwhile.
            Set-FakeFile (Join-Path $sub '.credentials.json') (Get-LoginFile 'newer' 300)
            Set-FakeFile (Join-Path $env:FAKE_SBX_DIR 'save-subscription/.credentials.json') (Get-LoginFile 'older' 200)
            agent-sandbox --agent opencode 6>$null
            Get-Token (Join-Path $sub '.credentials.json') | Should -Be 'newer'
            # With nothing saved yet, the sandbox's login is kept.
            Remove-Item -Force (Join-Path $sub '.credentials.json')
            agent-sandbox --agent opencode 6>$null
            Get-Token (Join-Path $sub '.credentials.json') | Should -Be 'older'
        }

        It "judges newest by the access token's expiry, which a refresh moves forward" {
            $env:AGENT_SANDBOX_OPENCODE_CLAUDE_SUBSCRIPTION = '1'
            # As a real refresh left it (docs/sbx-cli.md): expiresAt later, refreshTokenExpiresAt a
            # second earlier. The kept file's refresh token was rotated away, so the sandbox's wins.
            Set-FakeFile (Join-Path $sub '.credentials.json') (Get-LoginFile 'kept' 500 900)
            Set-FakeFile (Join-Path $env:FAKE_SBX_DIR 'save-subscription/.credentials.json') (Get-LoginFile 'sandbox' 600 899)
            agent-sandbox --agent opencode 6>$null
            Get-Token (Join-Path $sub '.credentials.json') | Should -Be 'sandbox'
            # A kept login whose access token expires later stays.
            Set-FakeFile (Join-Path $sub '.credentials.json') (Get-LoginFile 'kept' 700 100)
            agent-sandbox --agent opencode 6>$null
            Get-Token (Join-Path $sub '.credentials.json') | Should -Be 'kept'
        }

        It 'warns once, with the login command for the real sandbox, when it is not logged in, and starts OpenCode' {
            $env:AGENT_SANDBOX_OPENCODE_CLAUDE_SUBSCRIPTION = '1'
            Set-FakeFile (Join-Path $env:FAKE_SBX_DIR 'prepare-says') 'claude-login-needed'
            $out = (agent-sandbox --agent opencode 6>&1) -join "`n"
            $box = (((Get-SbxCall) -like 'create --no-input --name *')[0] -split ' ')[3]
            ([regex]::Matches($out, 'claude auth login')).Count | Should -Be 1
            $out | Should -BeLike "*``[!``]**opencode-claude-login*sbx exec -it $box claude auth login*"
            $out | Should -Not -BeLike '*claude-login-needed*'
            (Get-SbxCall) -like '*launch.sh --agent opencode*' | Should -Not -BeNullOrEmpty
        }

        It 'has opencode-claude-login only when on' {
            Test-Path function:opencode-claude-login | Should -BeFalse
            $env:AGENT_SANDBOX_OPENCODE_CLAUDE_SUBSCRIPTION = '1'
            . (Join-Path $RepoRoot 'agent-sandbox.ps1')
            Test-Path function:opencode-claude-login | Should -BeTrue
            $env:AGENT_SANDBOX_OPENCODE_CLAUDE_SUBSCRIPTION = '0'
            . (Join-Path $RepoRoot 'agent-sandbox.ps1')
            Test-Path function:opencode-claude-login | Should -BeFalse
        }

        It 'opencode-claude-login logs in to the running OpenCode sandbox' {
            $env:AGENT_SANDBOX_OPENCODE_CLAUDE_SUBSCRIPTION = '1'
            . (Join-Path $RepoRoot 'agent-sandbox.ps1')
            # None running: a stopped one, and other agents' sandboxes, don't count.
            New-FakeSandbox 'opencode-old-00000000-aaaa' 'stopped'
            New-FakeSandbox "claude-$key-bbbb" 'running'
            (opencode-claude-login 6>&1) -join "`n" | Should -Match '^\[X\]\s+No OpenCode session is running\. Start opencode .*new terminal'
            $LASTEXITCODE | Should -Be 1
            @(@(Get-SbxCall) -like 'exec *') | Should -BeNullOrEmpty
            # The only one, whatever its folder.
            New-FakeSandbox 'opencode-other-11111111-cccc' 'running'
            opencode-claude-login 6>$null
            $LASTEXITCODE | Should -Be 0
            @(@(Get-SbxCall) -like 'exec *') | Should -Be @('exec -it opencode-other-11111111-cccc claude auth login')
            # Of several, this folder's.
            Clear-Content (Join-Path $env:FAKE_SBX_DIR 'calls')
            New-FakeSandbox "opencode-$key-dddd" 'running'
            opencode-claude-login 6>$null
            @(@(Get-SbxCall) -like 'exec *') | Should -Be @("exec -it opencode-$key-dddd claude auth login")
        }

        It "opencode-claude-login lists the sandboxes when it can't pick one, and takes a name" {
            $env:AGENT_SANDBOX_OPENCODE_CLAUDE_SUBSCRIPTION = '1'
            . (Join-Path $RepoRoot 'agent-sandbox.ps1')
            New-FakeSandbox "opencode-$key-aaaa" 'running'
            New-FakeSandbox "opencode-$key-bbbb" 'running'
            (opencode-claude-login 6>&1) -join "`n" | Should -Match "(?s)\[X\]\s+Several OpenCode sessions.*opencode-$key-aaaa.*opencode-$key-bbbb"
            $LASTEXITCODE | Should -Be 1
            (opencode-claude-login nope 6>&1) -join "`n" | Should -Match "(?s)\[X\]\s+nope isn't a running OpenCode sandbox.*opencode-$key-aaaa"
            $LASTEXITCODE | Should -Be 1
            & { $ErrorActionPreference = 'Continue'; opencode-claude-login --help 2>$null 6>$null }
            $LASTEXITCODE | Should -Be 2
            @(@(Get-SbxCall) -like 'exec *') | Should -BeNullOrEmpty
            opencode-claude-login "opencode-$key-bbbb" 6>$null
            $LASTEXITCODE | Should -Be 0
            @(@(Get-SbxCall) -like 'exec *') | Should -Be @("exec -it opencode-$key-bbbb claude auth login")
        }

        It 'opencode-claude-login fails when the login or sbx ls does' {
            $env:AGENT_SANDBOX_OPENCODE_CLAUDE_SUBSCRIPTION = '1'
            . (Join-Path $RepoRoot 'agent-sandbox.ps1')
            New-FakeSandbox "opencode-$key-aaaa" 'running'
            New-Item -ItemType File (Join-Path $env:FAKE_SBX_DIR 'claude-login-fails') | Out-Null
            (opencode-claude-login 6>&1) -join "`n" | Should -Match "\[X\]\s+The Claude login in opencode-$key-aaaa didn't finish.*again"
            $LASTEXITCODE | Should -Be 1
            New-Item -ItemType File (Join-Path $env:FAKE_SBX_DIR 'ls-fails') | Out-Null
            (opencode-claude-login 6>&1) -join "`n" | Should -Match "\[X\]\s+Couldn't list the sandboxes"
            $LASTEXITCODE | Should -Be 1
        }

        It 'copies nothing of it in or out when off' {
            Set-FakeFile (Join-Path $sub 'claude') 'c'
            agent-sandbox --agent opencode 6>$null
            (Get-SbxCall) -like '*claude-subscription*' | Should -BeNullOrEmpty
        }
    }
}
