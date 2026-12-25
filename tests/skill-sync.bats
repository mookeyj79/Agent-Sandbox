#!/usr/bin/env bats
# Skill sync: _agent_sandbox_sync_skills

load helpers

setup() {
    setup_fake_sbx
    # Most tests aren't about the daily refresh: make it look recent.
    date > "$HOME/.agent-sandbox-skills-updated"
    # And sbx has skills, so what's recorded as installed is believed.
    mkdir -p "$FAKE_SBX_DIR/skills-store/land"
}

installed() { cat "$HOME/.agent-sandbox-skills-added" 2>/dev/null; }
record() { printf '%s\n' "$@" > "$HOME/.agent-sandbox-skills-added"; }

@test "installs our skills and the skill repos, whole, and records them" {
    run _agent_sandbox_sync_skills
    [ "$status" -eq 0 ]
    [ "$output" = "" ]
    [ "$(installed)" = $'mookeyj79/Skills\nmattpocock/skills' ]
    [ "$(sbx_calls)" = $'skills add mookeyj79/Skills --force --no-input\nskills add mattpocock/skills --no-input' ]
}

@test "installs nothing that's already recorded" {
    record mookeyj79/Skills mattpocock/skills
    _agent_sandbox_sync_skills
    [ "$(sbx_calls)" = "skills ls" ]
}

@test "recorded skills that sbx has lost are installed again" {
    record mookeyj79/Skills mattpocock/skills
    rm -r "$FAKE_SBX_DIR/skills-store"
    run _agent_sandbox_sync_skills
    [ "$status" -eq 0 ]
    [ "$output" = "" ]
    [ "$(sbx_calls)" = $'skills ls\nskills add mookeyj79/Skills --force --no-input\nskills add mattpocock/skills --no-input' ]
    [ "$(installed)" = $'mookeyj79/Skills\nmattpocock/skills' ]
}

@test "when sbx can't list its skills, the record is believed" {
    record mookeyj79/Skills mattpocock/skills
    rm -r "$FAKE_SBX_DIR/skills-store"
    touch "$FAKE_SBX_DIR/skills-ls-fails"
    run _agent_sandbox_sync_skills
    [ "$status" -eq 0 ]
    [ "$output" = "" ]
    [ "$(sbx_calls)" = "skills ls" ]
    [ "$(installed)" = $'mookeyj79/Skills\nmattpocock/skills' ]
}

@test "skills recorded from this repo are replaced from the skills repo, and forgotten" {
    record clean-git land mattpocock/skills other/repo
    echo exists > "$FAKE_SBX_DIR/skill-mookeyj79__Skills"
    run _agent_sandbox_sync_skills
    [ "$status" -eq 0 ]
    [ "$output" = "" ]
    [ "$(sbx_calls)" = $'skills ls\nskills add mookeyj79/Skills --force --no-input' ]
    [ "$(installed)" = $'mattpocock/skills\nother/repo\nmookeyj79/Skills' ]
}

@test "a failed install is reported, not recorded, and retried next run" {
    record clean-git mattpocock/skills
    echo fail > "$FAKE_SBX_DIR/skill-mookeyj79__Skills"
    run _agent_sandbox_sync_skills
    [ "$status" -eq 0 ]
    [[ "$output" == *"network error"* ]]
    [[ "$output" == *"Couldn't install skill mookeyj79/Skills, will retry next run. To try now: sbx skills add mookeyj79/Skills --force"* ]]
    [ "$(installed)" = $'clean-git\nmattpocock/skills' ]

    rm "$FAKE_SBX_DIR/skill-mookeyj79__Skills"
    _agent_sandbox_sync_skills
    [ "$(installed)" = $'mattpocock/skills\nmookeyj79/Skills' ]
}

@test "a stuck install is cut off by the time limit, even without timeout(1)" {
    echo hang > "$FAKE_SBX_DIR/skill-mookeyj79__Skills"
    export _AGENT_SANDBOX_SKILL_TIMEOUT=1
    # Hide GNU timeout, as on stock macOS.
    timeout() { return 127; }
    SECONDS=0
    run _agent_sandbox_sync_skills
    [ "$SECONDS" -lt 10 ]
    [[ "$output" == *"Installing skill mookeyj79/Skills took over 1s, skipped."* ]]
    [[ "$output" == *"Couldn't install skill mookeyj79/Skills"* ]]
    [ "$(installed)" = "mattpocock/skills" ]
}

@test "mattpocock/skills already added by hand counts as installed" {
    record mookeyj79/Skills
    echo exists > "$FAKE_SBX_DIR/skill-mattpocock__skills"
    run _agent_sandbox_sync_skills
    [ "$output" = "" ]
    [ "$(installed)" = $'mookeyj79/Skills\nmattpocock/skills' ]
}

@test "a failed mattpocock/skills install is reported with the retry command" {
    record mookeyj79/Skills
    echo fail > "$FAKE_SBX_DIR/skill-mattpocock__skills"
    run _agent_sandbox_sync_skills
    [ "$status" -eq 0 ]
    [[ "$output" == *"Couldn't install skill mattpocock/skills, will retry next run. To try now: sbx skills add mattpocock/skills"* ]]
    [ "$(installed)" = "mookeyj79/Skills" ]
}

@test "when the last refresh is over a day old, reinstalls our skills, then refreshes the rest" {
    record mookeyj79/Skills mattpocock/skills
    touch -t 202001010000 "$HOME/.agent-sandbox-skills-updated"
    _agent_sandbox_sync_skills
    # The refresh runs in the background.
    for _ in $(seq 25); do [[ "$(sbx_calls)" == *"skills update"* ]] && break; sleep 0.2; done
    [ "$(sbx_calls)" = $'skills ls\nskills add mookeyj79/Skills --force --no-input\nskills update' ]
    [ -n "$(find "$HOME/.agent-sandbox-skills-updated" -mmin -1)" ]
}

@test "doesn't refresh twice in a day" {
    record mookeyj79/Skills mattpocock/skills
    _agent_sandbox_sync_skills
    sleep 0.5
    [ "$(sbx_calls)" = "skills ls" ]
}
