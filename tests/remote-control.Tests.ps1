# opencode-remote-control against the fake sbx. tests/remote-control.bats checks the bash wrapper the
# same way; sandbox/share.sh has its own tests (share.bats).

BeforeAll { . (Join-Path $PSScriptRoot 'Helpers.ps1') }

Describe 'opencode-remote-control' {
    BeforeEach {
        $savedPath = $env:PATH
        $savedAgents = $env:AGENT_SANDBOX_AGENTS
        $root = Initialize-FakeSbx
        $env:AGENT_SANDBOX_AGENTS = 'opencode'
        . (Join-Path $RepoRoot 'agent-sandbox.ps1')
        $script:AgentSandboxStateDir = Join-Path $root 'home'
        $project = Join-Path $root 'proj'
        New-Item -ItemType Directory -Force $project | Out-Null
        Push-Location $project
        $key = Get-AgentSandboxProjectKey (Get-AgentSandboxHere)
        $box = "opencode-$key-aaaa"
        # This machine: its addresses, a terminal, what's typed, and what answers on a port (what sbx
        # published, or a program in $busy).
        $script:canAsk = $true
        $script:busy = @()
        $script:answers = '401'
        $script:replies = New-Object Collections.Queue
        Mock Get-AgentSandboxAddress { '192.168.1.5 Wi-Fi (default)'; '100.64.0.9 Tailscale' }
        Mock Test-AgentSandboxCanAsk { $script:canAsk }
        Mock Start-Sleep { }
        Mock Read-Host { $script:replies.Dequeue() }
        Mock Get-AgentSandboxHttpStatus {
            if ($script:busy -contains "$Address $Port") { return '200' }
            $all = Get-ChildItem (Join-Path $env:FAKE_SBX_DIR 'sandboxes/*/ports') -ErrorAction SilentlyContinue | Get-Content
            if (@($all) -like "$Address $Port *") { $script:answers } else { 'free' }
        }
        function Get-Port([string]$Name) { "$(Get-Content (Join-Path $env:FAKE_SBX_DIR "sandboxes/$Name/ports") -ErrorAction SilentlyContinue)" }
        function Invoke-Share { (opencode-remote-control @args 6>&1) -join "`n" }
    }
    AfterEach {
        Pop-Location
        $env:PATH = $savedPath
        $env:AGENT_SANDBOX_AGENTS = $savedAgents
        Remove-Item $root -Recurse -Force -ErrorAction SilentlyContinue
    }

    It 'is there only when opencode is chosen' {
        Test-Path function:opencode-remote-control | Should -BeTrue
        $env:AGENT_SANDBOX_AGENTS = 'claude'
        . (Join-Path $RepoRoot 'agent-sandbox.ps1')
        Test-Path function:opencode-remote-control | Should -BeFalse
    }

    It "shares the only session on the address picked, and prints a link that isn't logged" {
        New-FakeSandbox $box 'running'
        $script:replies.Enqueue('')   # Enter: the default address
        $out = Invoke-Share
        $LASTEXITCODE | Should -Be 0
        $out | Should -Match "(?s)Which of this machine's addresses.*1\) 192\.168\.1\.5 Wi-Fi \(default\).*2\) 100\.64\.0\.9 Tailscale"
        $out | Should -Match "(?s)Sharing $box at http://192\.168\.1\.5:4096\..*plain HTTP.*QR code is for the OpenCode app.*http://192\.168\.1\.5:4096/auth/connect/SECRET"
        $out | Should -Match "(?s)allow TCP port 4096.*OPENCODE_PASSWORD=<password> opencode --server http://192\.168\.1\.5:4096.*opencode-remote-control $box --stop"
        Get-Port $box | Should -Be '192.168.1.5 4096 49380 tcp4'
        @(@(Get-SbxCall) -like 'exec *') | Should -Be @("exec $box bash /tmp/agent-sandbox/share.sh start",
            "exec -it $box opencode pair --url http://192.168.1.5:4096")
        $log = Get-Content -Raw (Join-Path $env:LOCALAPPDATA 'agent-sandbox' | Join-Path -ChildPath 'launch.log')
        $log | Should -Match 'opencode-remote-control'
        $log | Should -Not -Match 'SECRET'
    }

    It 'takes a listed address by number, another one typed in, or --address' {
        New-FakeSandbox $box 'running'
        '7', '2' | ForEach-Object { $script:replies.Enqueue($_) }   # 7 isn't there: asked again
        $null = Invoke-Share
        Get-Port $box | Should -Be '100.64.0.9 4096 49380 tcp4'
        $null = Invoke-Share --stop
        '10.0.0.300', '10.0.0.7' | ForEach-Object { $script:replies.Enqueue($_) }
        Invoke-Share | Should -Match "10\.0\.0\.300 isn't an IPv4 address"
        Get-Port $box | Should -Be '10.0.0.7 4096 49380 tcp4'
        $null = Invoke-Share --stop
        $null = Invoke-Share --address 10.0.0.8
        $LASTEXITCODE | Should -Be 0
        Get-Port $box | Should -Be '10.0.0.8 4096 49380 tcp4'
    }

    It "with several sessions, asks which, this folder's first" {
        New-FakeSandbox 'opencode-a-other-11111111-cccc' 'running'
        New-FakeSandbox $box 'running'
        New-FakeSandbox "claude-$key-bbbb" 'running'
        $script:replies.Enqueue('')
        $out = Invoke-Share --address 10.0.0.8
        $out | Should -Match "(?s)Which OpenCode session\?.*1\) $box \(this folder\).*2\) opencode-a-other-11111111-cccc"
        $out | Should -Not -Match "claude-$key"
        Get-Port $box | Should -Be '10.0.0.8 4096 49380 tcp4'
        $script:replies.Enqueue('2')
        $null = Invoke-Share --address 10.0.0.8
        Get-Port 'opencode-a-other-11111111-cccc' | Should -Be '10.0.0.8 4097 49380 tcp4'   # 4096 is taken
    }

    It 'without a terminal it lists the choices and fails' {
        $script:canAsk = $false
        New-FakeSandbox $box 'running'
        Invoke-Share | Should -Match '(?s)\[X\].*--address.*192\.168\.1\.5 Wi-Fi'
        $LASTEXITCODE | Should -Be 1
        New-FakeSandbox 'opencode-other-11111111-cccc' 'running'
        Invoke-Share --address 10.0.0.8 | Should -Match "(?s)\[X\]\s+Several OpenCode sessions.*$box"
        $LASTEXITCODE | Should -Be 1
        @(@(Get-SbxCall) -match '^(exec|port publish) ') | Should -BeNullOrEmpty
        $null = Invoke-Share $box --address 10.0.0.8
        $LASTEXITCODE | Should -Be 0
        @(@(Get-SbxCall) -like "exec $box opencode pair*") | Should -HaveCount 1   # no -it
    }

    It 'skips a port another program has, though sbx would say Published' {
        New-FakeSandbox $box 'running'
        $script:busy = @('10.0.0.8 4096')
        $null = Invoke-Share --address 10.0.0.8
        Get-Port $box | Should -Be '10.0.0.8 4097 49380 tcp4'
        $null = Invoke-Share --stop
        $script:busy = @(4096..4105 | ForEach-Object { "10.0.0.8 $_" })
        Invoke-Share --address 10.0.0.8 | Should -Match '\[X\]\s+Ports 4096 to 4105 are all in use on 10\.0\.0\.8'
        $LASTEXITCODE | Should -Be 1
    }

    It 'shared already: the same port and a new link; another address replaces it' {
        New-FakeSandbox $box 'running'
        $null = Invoke-Share --address 10.0.0.8
        Invoke-Share | Should -Match 'http://10\.0\.0\.8:4096/auth/connect/'
        $LASTEXITCODE | Should -Be 0
        @(@(Get-SbxCall) -like 'port publish *') | Should -HaveCount 1
        $null = Invoke-Share --address 10.0.0.9
        Get-Port $box | Should -Be '10.0.0.9 4096 49380 tcp4'
    }

    It '--stop unpublishes and ends the relay, and says so when nothing is shared' {
        New-FakeSandbox $box 'running'
        Invoke-Share --stop | Should -Match "$box isn't shared"
        $LASTEXITCODE | Should -Be 0
        $null = Invoke-Share --address 10.0.0.8
        Invoke-Share $box --stop | Should -Match "Stopped sharing $box; OpenCode keeps running"
        $LASTEXITCODE | Should -Be 0
        Get-Port $box | Should -BeNullOrEmpty
        @(@(Get-SbxCall) -like "exec $box bash /tmp/agent-sandbox/share.sh stop") | Should -HaveCount 1
    }

    It "a share that can't start says why, and publishes nothing" {
        New-FakeSandbox $box 'running'
        $cases = @{ '3' = 'still starting'; '127' = 'older Agent-Sandbox'; '1' = "Couldn't make OpenCode's server" }
        foreach ($code in $cases.Keys) {
            Set-FakeFile (Join-Path $env:FAKE_SBX_DIR 'share-exit') $code
            Invoke-Share --address 10.0.0.8 | Should -Match "\[X\]\s+.*$($cases[$code])"
            $LASTEXITCODE | Should -Be 1
        }
        Remove-Item (Join-Path $env:FAKE_SBX_DIR 'share-exit')
        Set-FakeFile (Join-Path $env:FAKE_SBX_DIR 'port-publish-fails') ''
        Invoke-Share --address 203.0.113.1 | Should -Match "(?s)\[X\]\s+Couldn't share $box at 203\.0\.113\.1:4096.*no local network interface owns host IP"
        $LASTEXITCODE | Should -Be 1
        Get-Port $box | Should -BeNullOrEmpty
    }

    It "a share OpenCode doesn't answer on, or can't pair, is taken back" {
        New-FakeSandbox $box 'running'
        $script:answers = '404'
        Invoke-Share --address 10.0.0.8 | Should -Match "\[X\]\s+OpenCode doesn't answer at http://10\.0\.0\.8:4096 \(got: 404\)"
        $LASTEXITCODE | Should -Be 1
        Get-Port $box | Should -BeNullOrEmpty
        $script:answers = '401'
        Set-FakeFile (Join-Path $env:FAKE_SBX_DIR 'pair-fails') ''
        Invoke-Share --address 10.0.0.8 | Should -Match "\[X\]\s+OpenCode couldn't make a link"
        $LASTEXITCODE | Should -Be 1
        Get-Port $box | Should -BeNullOrEmpty
    }

    It 'usage errors exit 2, and no session or an unknown one exits 1' {
        foreach ($call in @('--help'), @('a', 'b'), @('--address'), @('--address', '1.2.3'), @('--stop', '--address', '10.0.0.8')) {
            $global:LASTEXITCODE = 0
            & { $ErrorActionPreference = 'Continue'; opencode-remote-control @call 2>$null 6>$null }
            $LASTEXITCODE | Should -Be 2
        }
        Invoke-Share | Should -Match '\[X\]\s+No OpenCode session is running\..*opencode-remote-control in a new terminal'
        $LASTEXITCODE | Should -Be 1
        New-FakeSandbox $box 'running'
        Invoke-Share nope | Should -Match "(?s)\[X\]\s+nope isn't a running OpenCode sandbox.*$box"
        $LASTEXITCODE | Should -Be 1
    }
}

Describe 'the port check' {
    BeforeAll { . (Join-Path $RepoRoot 'agent-sandbox.ps1') }

    It 'tells a free port from one that answers' {
        $listener = New-Object Net.Sockets.TcpListener ([Net.IPAddress]::Loopback), 0
        $listener.Start()
        $port = $listener.LocalEndpoint.Port
        $shell = [PowerShell]::Create().AddScript({
            param($Listener)
            $client = $Listener.AcceptTcpClient()
            $reply = [Text.Encoding]::ASCII.GetBytes("HTTP/1.1 401 Unauthorized`r`nContent-Length: 0`r`n`r`n")
            $client.GetStream().Write($reply, 0, $reply.Length)
            Start-Sleep -Milliseconds 300
            $client.Close()
        }).AddArgument($listener)
        $job = $shell.BeginInvoke()
        Get-AgentSandboxHttpStatus '127.0.0.1' $port | Should -Be '401'
        $null = $shell.EndInvoke($job)
        $listener.Stop()
        Get-AgentSandboxHttpStatus '127.0.0.1' $port | Should -Be 'free'
    }
}
