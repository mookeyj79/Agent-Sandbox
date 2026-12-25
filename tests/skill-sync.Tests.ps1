# Skill sync: Sync-AgentSandboxSkill

BeforeAll {
    . (Join-Path $PSScriptRoot 'Helpers.ps1')
}

Describe 'Sync-AgentSandboxSkill' {
    BeforeEach {
        $root  = Initialize-FakeSbx
        . (Join-Path $RepoRoot 'agent-sandbox.ps1')
        $script:AgentSandboxStateDir = Join-Path $root 'home'
        $added = Join-Path $script:AgentSandboxStateDir '.agent-sandbox-skills-added'
        $stamp = Join-Path $script:AgentSandboxStateDir '.agent-sandbox-skills-updated'
        # Most tests aren't about the daily refresh: make it look recent.
        Set-Content $stamp (Get-Date -Format o)
        # And sbx has skills, so what's recorded as installed is believed.
        $store = Join-Path $env:FAKE_SBX_DIR 'skills-store'
        New-Item -ItemType Directory -Force (Join-Path $store 'land') | Out-Null
    }
    AfterEach { Remove-Item $root -Recurse -Force -ErrorAction SilentlyContinue }

    It 'installs our skills and the skill repos, whole, and records them' {
        Sync-AgentSandboxSkill 6>&1 | Should -BeNullOrEmpty
        Get-Content $added | Should -Be @('mookeyj79/Skills', 'mattpocock/skills')
        Get-SbxCall | Should -Be @(
            'skills add mookeyj79/Skills --force --no-input',
            'skills add mattpocock/skills --no-input')
    }

    It "installs nothing that is already recorded" {
        Set-Content $added 'mookeyj79/Skills', 'mattpocock/skills'
        Sync-AgentSandboxSkill
        Get-SbxCall | Should -Be @('skills ls')
    }

    It 'installs recorded skills again when sbx has lost them' {
        Set-Content $added 'mookeyj79/Skills', 'mattpocock/skills'
        Remove-Item $store -Recurse
        Sync-AgentSandboxSkill 6>&1 | Should -BeNullOrEmpty
        Get-SbxCall | Should -Be @(
            'skills ls',
            'skills add mookeyj79/Skills --force --no-input',
            'skills add mattpocock/skills --no-input')
        Get-Content $added | Should -Be @('mookeyj79/Skills', 'mattpocock/skills')
    }

    It "believes the record when sbx can't list its skills" {
        Set-Content $added 'mookeyj79/Skills', 'mattpocock/skills'
        Remove-Item $store -Recurse
        Set-Content (Join-Path $env:FAKE_SBX_DIR 'skills-ls-fails') ''
        Sync-AgentSandboxSkill 6>&1 | Should -BeNullOrEmpty
        Get-SbxCall | Should -Be @('skills ls')
        Get-Content $added | Should -Be @('mookeyj79/Skills', 'mattpocock/skills')
    }

    It 'replaces skills recorded from this repo from the skills repo, and forgets them' {
        Set-Content $added 'clean-git', 'land', 'mattpocock/skills', 'other/repo'
        Set-Content (Join-Path $env:FAKE_SBX_DIR 'skill-mookeyj79__Skills') 'exists'
        Sync-AgentSandboxSkill 6>&1 | Should -BeNullOrEmpty
        Get-SbxCall | Should -Be @('skills ls', 'skills add mookeyj79/Skills --force --no-input')
        Get-Content $added | Should -Be @('mattpocock/skills', 'other/repo', 'mookeyj79/Skills')
    }

    It 'reports a failed install, does not record it, and retries next run' {
        Set-Content $added 'clean-git', 'mattpocock/skills'
        Set-Content (Join-Path $env:FAKE_SBX_DIR 'skill-mookeyj79__Skills') 'fail'
        $out = (Sync-AgentSandboxSkill 6>&1) -join "`n"
        $out | Should -Match 'network error'
        $out | Should -Match "couldn't install skill mookeyj79/Skills, will retry next run\. To try now: sbx skills add mookeyj79/Skills --force"
        Get-Content $added | Should -Be @('clean-git', 'mattpocock/skills')

        Remove-Item (Join-Path $env:FAKE_SBX_DIR 'skill-mookeyj79__Skills')
        Sync-AgentSandboxSkill
        Get-Content $added | Should -Be @('mattpocock/skills', 'mookeyj79/Skills')
    }

    It 'cuts off a stuck install at the time limit' {
        Set-Content (Join-Path $env:FAKE_SBX_DIR 'skill-mookeyj79__Skills') 'hang'
        $script:AgentSandboxSkillTimeoutSec = 2
        $t = [Diagnostics.Stopwatch]::StartNew()
        $out = (Sync-AgentSandboxSkill 6>&1) -join "`n"
        $t.Elapsed.TotalSeconds | Should -BeLessThan 15
        $out | Should -Match 'installing skill mookeyj79/Skills took over 2s, skipped\.'
        $out | Should -Match "couldn't install skill mookeyj79/Skills"
        Get-Content $added | Should -Be @('mattpocock/skills')
    }

    It 'counts mattpocock/skills added by hand as installed' {
        Set-Content $added 'mookeyj79/Skills'
        Set-Content (Join-Path $env:FAKE_SBX_DIR 'skill-mattpocock__skills') 'exists'
        Sync-AgentSandboxSkill 6>&1 | Should -BeNullOrEmpty
        Get-Content $added | Should -Be @('mookeyj79/Skills', 'mattpocock/skills')
    }

    It 'reports a failed mattpocock/skills install with the retry command' {
        Set-Content $added 'mookeyj79/Skills'
        Set-Content (Join-Path $env:FAKE_SBX_DIR 'skill-mattpocock__skills') 'fail'
        $out = (Sync-AgentSandboxSkill 6>&1) -join "`n"
        $out | Should -Match "couldn't install skill mattpocock/skills, will retry next run\. To try now: sbx skills add mattpocock/skills"
        Get-Content $added | Should -Be @('mookeyj79/Skills')
    }

    It 'reinstalls our skills, then refreshes the rest, when the last refresh is over a day old' {
        Set-Content $added 'mookeyj79/Skills', 'mattpocock/skills'
        (Get-Item $stamp -Force).LastWriteTime = (Get-Date).AddDays(-2)
        Sync-AgentSandboxSkill
        foreach ($i in 1..50) { if (@(Get-SbxCall) -contains 'skills update') { break }; Start-Sleep -Milliseconds 200 }
        Get-SbxCall | Should -Be @('skills ls', 'skills add mookeyj79/Skills --force --no-input', 'skills update')
        (Get-Item $stamp -Force).LastWriteTime | Should -BeGreaterThan (Get-Date).AddMinutes(-1)
    }

    It "doesn't refresh twice in a day" {
        Set-Content $added 'mookeyj79/Skills', 'mattpocock/skills'
        Sync-AgentSandboxSkill
        Start-Sleep -Milliseconds 500
        Get-SbxCall | Should -Be @('skills ls')
    }
}
