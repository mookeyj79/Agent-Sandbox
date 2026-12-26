#!/usr/bin/env bats
# install.sh end to end, against fakes of apt-get, dpkg, sudo, curl, gh, usermod and id
# (tests/fake-tools) and sbx (tests/fake-sbx), in a throwaway HOME. PATH holds only those and the
# system tools the install needs, so a real gh or sbx on this machine stays out of it.
# The PowerShell side is tests/install.Tests.ps1.

REPO_ROOT="$(cd "$BATS_TEST_DIRNAME/.." && pwd)"

setup() {
    [ "$(uname -s)" = Linux ] || skip "install.sh is for Debian and Ubuntu"
    local t sys=$BATS_TEST_TMPDIR/sys
    mkdir -p "$sys"
    ZSH_BIN=$(command -v zsh || true)   # before PATH is narrowed
    for t in bash sh env cat mkdir mktemp rm cp mv ln dirname basename chmod tee tail head cut tr \
        grep awk sed sort cmp git python3 uname touch ls stat readlink; do
        ln -s "$(command -v "$t")" "$sys/$t"
    done
    export HOME=$BATS_TEST_TMPDIR/home
    export FAKE_TOOLS_DIR=$BATS_TEST_TMPDIR/tools FAKE_SBX_DIR=$BATS_TEST_TMPDIR/sbx
    export FAKE_TOOLS_SRC=$REPO_ROOT/tests/fake-tools FAKE_TOOLS_SBX=$REPO_ROOT/tests/fake-sbx/sbx
    mkdir -p "$HOME" "$FAKE_TOOLS_DIR/bin" "$FAKE_SBX_DIR"
    : >"$FAKE_TOOLS_DIR/calls"; : >"$FAKE_TOOLS_DIR/packages"; : >"$FAKE_SBX_DIR/calls"
    for t in apt-get dpkg sudo curl usermod id; do ln -s "$FAKE_TOOLS_SRC/$t" "$FAKE_TOOLS_DIR/bin/$t"; done

    # The remote: a repo with the wrapper in it
    origin=$BATS_TEST_TMPDIR/origin
    mkdir -p "$origin"
    # Skill sync has its own tests; here it only leaves a mark.
    echo '_agent_sandbox_sync_skills() { echo synced >>"$FAKE_SBX_DIR/skill-syncs"; }' >"$origin/agent-sandbox.sh"
    git -C "$origin" init -q
    git -C "$origin" add agent-sandbox.sh
    git -C "$origin" -c user.name=t -c user.email=t@example.com commit -qm init

    export PATH="$FAKE_TOOLS_DIR/bin:$sys"
    export SHELL=/bin/bash
    export AGENT_SANDBOX_REPO=$origin
    export AGENT_SANDBOX_OS_RELEASE=$BATS_TEST_TMPDIR/os-release
    export AGENT_SANDBOX_KVM=$BATS_TEST_TMPDIR/kvm
    export AGENT_SANDBOX_APT_DIR=$BATS_TEST_TMPDIR/apt
    export AGENT_SANDBOX_TTY=$BATS_TEST_TMPDIR/tty
    unset AGENT_SANDBOX_DIR NOWHERE_ROLE NOWHERE_DIR
    os debian 13
    touch "$AGENT_SANDBOX_KVM" "$AGENT_SANDBOX_TTY"
    clone=$HOME/.agent-sandbox
}

os() { printf 'ID=%s\nVERSION_ID="%s"\n' "$1" "$2" >"$AGENT_SANDBOX_OS_RELEASE"; }

# The one-liner: the script arrives on stdin, as with curl | bash
# (its output is printed too, so bats shows it when a test fails)
# Arguments go to the script, as with curl | bash -s -- --agents claude.
install() { run bash -c 'f=$1; shift; bash -s -- "$@" <"$f"' _ "$REPO_ROOT/install.sh" "$@"; echo "$output"; }

# The agent ids in tests/agents.tsv, in table order.
tsv_ids() { grep -v '^#' "$REPO_ROOT/tests/agents.tsv" | cut -f1; }

# The agent set recorded in a profile block
agents_in() { sed -n "s/^export AGENT_SANDBOX_AGENTS='\(.*\)'$/\1/p" "$1"; }

# Answers typed at the terminal, one per line
answers() { printf '%s\n' "$@" >"$AGENT_SANDBOX_TTY"; }

# A host binary on PATH for every agent in the table
host_binaries() {
    local id host rest
    while IFS=$'\t' read -r id host rest; do
        case "$id" in '#'*|'') continue ;; esac
        host=${host%%|*}   # the first of the row's host binaries, which install looks for
        printf '#!/bin/sh\n' >"$FAKE_TOOLS_DIR/bin/$host"; chmod +x "$FAKE_TOOLS_DIR/bin/$host"
    done <"$REPO_ROOT/tests/agents.tsv"
}

# A profile block as the install writes it
our_block() {
    printf '# >>> agent-sandbox >>>\n# Written by Agent-Sandbox'"'"'s install.sh; re-running it rewrites this block.\n%s\n# <<< agent-sandbox <<<\n' "$@"
}

tool_calls() { grep -E "$1" "$FAKE_TOOLS_DIR/calls" || true; }
sbx_calls() {
    python3 -c 'import json,sys
for line in open(sys.argv[1]): print(" ".join(json.loads(line)))' "$FAKE_SBX_DIR/calls" | grep -E "$1" || true
}
blocks() { grep -c '^# >>> agent-sandbox >>>$' "$1" || true; }

# A machine where everything is already done
ready() {
    for p in git curl ca-certificates gh docker-sbx; do echo "$p" >>"$FAKE_TOOLS_DIR/packages"; done
    ln -s "$FAKE_TOOLS_SRC/gh" "$FAKE_TOOLS_DIR/bin/gh"
    ln -s "$FAKE_TOOLS_SBX" "$FAKE_TOOLS_DIR/bin/sbx"
    mkdir -p "$AGENT_SANDBOX_APT_DIR/sources.list.d"
    touch "$AGENT_SANDBOX_APT_DIR/sources.list.d/github-cli.list"
    echo kvm >"$FAKE_TOOLS_DIR/account-groups"; echo kvm >"$FAKE_TOOLS_DIR/session-groups"
    touch "$FAKE_TOOLS_DIR/gh-signed-in" "$FAKE_SBX_DIR/signed-in" "$FAKE_SBX_DIR/policy-set"
}

# A bootstrapped Nowhere: its clone, its stub at ~/.zshrc and its local override
nowhere() {
    mkdir -p "$HOME/.nowhere/bootstrap" "$HOME/.config/nowhere"
    touch "$HOME/.nowhere/bootstrap/bootstrap.sh"
    printf 'export NOWHERE_ROLE=devbox\nsource %s/.nowhere/zsh/profile.zsh\n' "$HOME" >"$HOME/.zshrc"
    printf '# my settings\ntypeset -A NowhereGotoBookmarks=(src /src)\nexport GITHUB_TOKEN=x\n' >"$HOME/.config/nowhere/local.zsh"
    chmod 600 "$HOME/.config/nowhere/local.zsh"
}

@test "fresh Debian machine: installs the tools, signs in, sets up sbx and loads the wrapper" {
    install
    [ "$status" -eq 0 ]
    for p in git curl ca-certificates gh docker-sbx; do grep -qx "$p" "$FAKE_TOOLS_DIR/packages"; done
    [ -n "$(tool_calls '^usermod -aG kvm tester$')" ]
    [ -n "$(tool_calls 'sbx-releases/releases/latest/download/DockerSandboxes-linux-amd64-ubuntu2404\.deb')" ]
    grep -q 'https://cli.github.com/packages stable main' "$AGENT_SANDBOX_APT_DIR/sources.list.d/github-cli.list"
    [ -f "$clone/agent-sandbox.sh" ]
    [ -n "$(tool_calls '^gh auth login$')" ]
    [ -n "$(sbx_calls '^login$')" ]
    [ -n "$(sbx_calls '^policy init balanced --no-input$')" ]
    [ -n "$(sbx_calls '^secret set github --command gh auth token -f --no-input$')" ]
    [ "$(cat "$FAKE_SBX_DIR/secret-github")" = "gh auth token" ]
    grep -qx "source '$clone/agent-sandbox.sh'" "$HOME/.bashrc"
    [ "$(blocks "$HOME/.bashrc")" -eq 1 ]
    ! grep -q NowhereGotoBookmarks "$HOME/.bashrc"
    [[ "$output" == *"Log out and back in"* ]]
    [[ "$output" != *"    Run: "* ]]
}

@test "Ubuntu: sbx comes from Docker's apt repository" {
    os ubuntu 24.04
    install
    [ "$status" -eq 0 ]
    [ -n "$(tool_calls '^get-docker REPO_ONLY=1$')" ]
    grep -qx docker-sbx "$FAKE_TOOLS_DIR/packages"
    [ -z "$(tool_calls 'sbx-releases')" ]
}

@test "Linux Mint on Ubuntu 24.04: installs as Ubuntu" {
    printf 'ID=linuxmint\nVERSION_ID="22.1"\nID_LIKE="ubuntu debian"\nUBUNTU_CODENAME=noble\n' >"$AGENT_SANDBOX_OS_RELEASE"
    install
    [ "$status" -eq 0 ]
    [[ "$output" == *"linuxmint 22.1 (ubuntu noble): installing as ubuntu"* ]]
    [ -n "$(tool_calls '^get-docker REPO_ONLY=1$')" ]
    grep -qx docker-sbx "$FAKE_TOOLS_DIR/packages"
}

@test "LMDE on Debian 13: installs as Debian" {
    printf 'ID=linuxmint\nVERSION_ID="7"\nID_LIKE=debian\nDEBIAN_CODENAME=trixie\n' >"$AGENT_SANDBOX_OS_RELEASE"
    install
    [ "$status" -eq 0 ]
    [ -n "$(tool_calls 'sbx-releases/releases/latest/download/DockerSandboxes-linux-amd64-ubuntu2404\.deb')" ]
}

@test "a re-run changes nothing" {
    install
    [ "$status" -eq 0 ]
    cp "$HOME/.bashrc" "$BATS_TEST_TMPDIR/bashrc.first"
    : >"$FAKE_TOOLS_DIR/calls"; : >"$FAKE_SBX_DIR/calls"
    install
    [ "$status" -eq 0 ]
    [ -z "$(tool_calls '^(apt-get|usermod|curl|gh auth login)')" ]
    [ -z "$(sbx_calls '^(login|policy)')" ]
    cmp "$HOME/.bashrc" "$BATS_TEST_TMPDIR/bashrc.first"
    [[ "$output" == *"already up to date"* ]]
    # The kvm group still needs a new login session
    [[ "$output" == *"Log out and back in"* ]]
}

@test "keeps an existing network policy and sign-ins" {
    ready
    install
    [ "$status" -eq 0 ]
    [ -z "$(sbx_calls '^(login|policy)')" ]
    [ -z "$(tool_calls '^(gh auth login|usermod|apt-get)')" ]
    [[ "$output" == *"Network policy: already set"* ]]
    [[ "$output" == *"Open a new terminal"* ]]
}

@test "a zsh login shell gets the block in ~/.zshrc" {
    ready
    SHELL=/usr/bin/zsh install
    [ "$status" -eq 0 ]
    [ "$(blocks "$HOME/.zshrc")" -eq 1 ]
    [ ! -e "$HOME/.bashrc" ]
}

@test "keeps the rest of the file and appends the block after a blank line" {
    ready
    printf 'alias ll="ls -l"' >"$HOME/.bashrc"   # no newline at the end
    install
    [ "$status" -eq 0 ]
    [ "$(sed -n 1p "$HOME/.bashrc")" = 'alias ll="ls -l"' ]
    [ -z "$(sed -n 2p "$HOME/.bashrc")" ]
    [ "$(sed -n 3p "$HOME/.bashrc")" = '# >>> agent-sandbox >>>' ]
}

@test "a clone that moved: the block is rewritten, not added again" {
    ready
    AGENT_SANDBOX_DIR=$BATS_TEST_TMPDIR/a install
    [ "$status" -eq 0 ]
    AGENT_SANDBOX_DIR=$BATS_TEST_TMPDIR/b install
    [ "$status" -eq 0 ]
    [ "$(blocks "$HOME/.bashrc")" -eq 1 ]
    grep -qx "source '$BATS_TEST_TMPDIR/b/agent-sandbox.sh'" "$HOME/.bashrc"
    ! grep -q "$BATS_TEST_TMPDIR/a/" "$HOME/.bashrc"
}

@test "Nowhere: the block goes in its local override, with a goto bookmark" {
    ready
    nowhere
    cp "$HOME/.zshrc" "$BATS_TEST_TMPDIR/stub"
    install
    [ "$status" -eq 0 ]
    local o=$HOME/.config/nowhere/local.zsh
    [ "$(sed -n 1,3p "$o")" = "$(printf '# my settings\ntypeset -A NowhereGotoBookmarks=(src /src)\nexport GITHUB_TOKEN=x')" ]
    grep -qx "source '$clone/agent-sandbox.sh'" "$o"
    grep -qx "typeset -gA NowhereGotoBookmarks; NowhereGotoBookmarks\[as\]='$clone'" "$o"
    [ "$(stat -c %a "$o" 2>/dev/null || stat -f %Lp "$o")" = 600 ]
    cmp "$HOME/.zshrc" "$BATS_TEST_TMPDIR/stub"
    [ ! -e "$HOME/.bashrc" ]
}

@test "Nowhere: the bookmark adds to the ones already set" {
    [ -n "$ZSH_BIN" ] || skip "zsh isn't installed"
    ready
    nowhere
    install
    [ "$status" -eq 0 ]
    run "$ZSH_BIN" -fc 'source ~/.config/nowhere/local.zsh; print -r -- ${(t)NowhereGotoBookmarks} $NowhereGotoBookmarks[src] $NowhereGotoBookmarks[as]'
    [ "$output" = "association /src $clone" ]
}

@test "Nowhere: update-system gets a module that updates the clone and says how it went" {
    ready
    nowhere
    local module=$HOME/.config/nowhere/update.d/Agent-Sandbox.sh
    unset AGENT_SANDBOX_NO_UPDATE
    commit() { git -C "$origin" -c user.name=t -c user.email=t@example.com commit -qam "$1"; }
    cp "$REPO_ROOT/agent-sandbox.sh" "$origin/agent-sandbox.sh"; commit wrapper
    install
    [ "$status" -eq 0 ]
    [[ "$output" == *"[*] Nowhere's update-system now updates Agent-Sandbox too"* ]]
    [ -x "$module" ]
    run "$module"; [ "$status" -eq 100 ]
    # Again on the same day, which a launch wouldn't check.
    echo '# new' >>"$origin/agent-sandbox.sh"; commit new
    run "$module"; [ "$status" -eq 0 ]
    [ "$(git -C "$clone" rev-parse HEAD)" = "$(git -C "$origin" rev-parse HEAD)" ]
    # Behind, with changes of your own: failed, and why.
    echo '# newer' >>"$origin/agent-sandbox.sh"; commit newer
    echo '# mine' >>"$clone/agent-sandbox.sh"
    run "$module"; [ "$status" -eq 1 ]
    [[ "$output" == *"has local changes or commits"* ]]
    AGENT_SANDBOX_NO_UPDATE=1 run "$module"; [ "$status" -eq 100 ]
    git -C "$clone" checkout -q -- .
    git -C "$clone" remote set-url origin "$BATS_TEST_TMPDIR/gone"
    run "$module"; [ "$status" -eq 1 ]
    rm -rf "$clone"
    run "$module"; [ "$status" -eq 101 ]
}

@test "Nowhere: a re-run keeps the update module, and one that isn't the install's is left alone" {
    ready
    nowhere
    local module=$HOME/.config/nowhere/update.d/Agent-Sandbox.sh
    install
    install
    [[ "$output" == *"$module: already up to date"* ]]
    echo '# my own' >"$module"
    install
    [ "$status" -eq 0 ]
    [[ "$output" == *"[!] $module isn't the install's"* ]]
    [ "$(cat "$module")" = '# my own' ]
}

@test "Nowhere: found wherever its clone is" {
    ready
    nowhere
    mv "$HOME/.nowhere" "$BATS_TEST_TMPDIR/nw"
    install
    [ "$status" -eq 0 ]
    [ "$(blocks "$HOME/.config/nowhere/local.zsh")" -eq 1 ]
}

@test "a Nowhere clone that was never bootstrapped doesn't count" {
    ready
    mkdir -p "$HOME/.nowhere/bootstrap"
    touch "$HOME/.nowhere/bootstrap/bootstrap.sh"
    install
    [ "$status" -eq 0 ]
    [ "$(blocks "$HOME/.bashrc")" -eq 1 ]
    [ ! -e "$HOME/.config/nowhere" ]
}

@test "a wrapper already loaded by hand from the same clone is left alone" {
    ready
    git clone -q "$origin" "$clone"
    printf 'alias ll="ls -l"\nsource %s/agent-sandbox.sh\n' "$clone" >"$HOME/.bashrc"
    install
    [ "$status" -eq 0 ]
    [[ "$output" == *"already loads the wrapper"* ]]
    # The line is kept as it is, and the block goes in just above it, so the agent set is read first
    [ "$(sed -n 1p "$HOME/.bashrc")" = 'alias ll="ls -l"' ]
    [ "$(sed -n 2p "$HOME/.bashrc")" = '# >>> agent-sandbox >>>' ]
    [ "$(tail -n 1 "$HOME/.bashrc")" = "source $clone/agent-sandbox.sh" ]
    [ "$(agents_in "$HOME/.bashrc")" = claude ]
    [ "$(grep -c 'agent-sandbox.sh' "$HOME/.bashrc")" -eq 1 ]
    cp "$HOME/.bashrc" "$BATS_TEST_TMPDIR/bashrc"
    install
    cmp "$HOME/.bashrc" "$BATS_TEST_TMPDIR/bashrc"
}

@test "Nowhere: a hand-added line in its stub gets a warning, and the block goes in the override" {
    ready
    nowhere
    git clone -q "$origin" "$clone"
    echo "source ~/.agent-sandbox/agent-sandbox.sh" >>"$HOME/.zshrc"
    install
    [ "$status" -eq 0 ]
    [[ "$output" == *"$HOME/.zshrc also loads the wrapper (line 3)"*"remove that line"* ]]
    grep -qx "source '$clone/agent-sandbox.sh'" "$HOME/.config/nowhere/local.zsh"
}

@test "a wrapper loaded by hand from another clone that's still there: that clone is kept" {
    ready
    git clone -q "$origin" "$BATS_TEST_TMPDIR/other"
    echo ". '$BATS_TEST_TMPDIR/other/agent-sandbox.sh'" >"$HOME/.bashrc"
    install
    [ "$status" -eq 0 ]
    [[ "$output" == *"Keeping the clone your shell loads, at $BATS_TEST_TMPDIR/other"* ]]
    [ ! -e "$clone" ]
    [ "$(tail -n 1 "$HOME/.bashrc")" = ". '$BATS_TEST_TMPDIR/other/agent-sandbox.sh'" ]
}

@test "a wrapper loaded by hand from a clone other than AGENT_SANDBOX_DIR stops the install" {
    ready
    git clone -q "$origin" "$BATS_TEST_TMPDIR/other"
    echo ". '$BATS_TEST_TMPDIR/other/agent-sandbox.sh'" >"$HOME/.bashrc"
    cp "$HOME/.bashrc" "$BATS_TEST_TMPDIR/bashrc"
    AGENT_SANDBOX_DIR=$BATS_TEST_TMPDIR/b install
    [ "$status" -eq 1 ]
    [[ "$output" == *"[X] $HOME/.bashrc already loads a wrapper from another clone"*"AGENT_SANDBOX_DIR"* ]]
    cmp "$HOME/.bashrc" "$BATS_TEST_TMPDIR/bashrc"
}

@test "no terminal: skips the sign-ins and lists them at the end" {
    AGENT_SANDBOX_TTY=$BATS_TEST_TMPDIR/no-tty install
    [ "$status" -eq 0 ]
    [ -z "$(tool_calls '^gh auth login')" ]
    [ -z "$(sbx_calls '^(login|policy|secret)')" ]
    [[ "$output" == *"Left to do:"*"gh auth login"*"sbx login"*"sbx policy init balanced"*"sbx secret set github --command 'gh auth token' -f"* ]]
    [ "$(blocks "$HOME/.bashrc")" -eq 1 ]
}

@test "a failed secret doesn't stop the install" {
    ready
    touch "$FAKE_SBX_DIR/secret-fails"
    install
    [ "$status" -eq 0 ]
    [[ "$output" == *"[!] Giving sandboxes GitHub access...failed"* ]]
    [[ "$output" == *"Left to do"*"sbx secret set github --command 'gh auth token' -f"* ]]
    [ "$(blocks "$HOME/.bashrc")" -eq 1 ]
}

@test "installs the skills through the wrapper's skill sync" {
    ready
    install
    [ "$status" -eq 0 ]
    [ "$(cat "$FAKE_SBX_DIR/skill-syncs")" = synced ]
}

@test "leaves the skills to the first run when sbx isn't signed in" {
    ready
    rm "$FAKE_SBX_DIR/signed-in"
    export AGENT_SANDBOX_TTY=/nonexistent
    install
    [ "$status" -eq 0 ]
    [ ! -e "$FAKE_SBX_DIR/skill-syncs" ]
}

@test "a skill sync that breaks doesn't stop the install" {
    ready
    echo '_agent_sandbox_sync_skills() { return 1; }' >"$origin/agent-sandbox.sh"
    git -C "$origin" -c user.name=t -c user.email=t@example.com commit -qam broken
    install
    [ "$status" -eq 0 ]
    [[ "$output" == *"[!] Couldn't install the skills; the first run of an agent tries again"* ]]
    [ "$(blocks "$HOME/.bashrc")" -eq 1 ]
}

@test "turns on sbx's clipboard and remote-control settings, unless --no-sbx-settings" {
    ready
    install
    [ "$status" -eq 0 ]
    [ "$(sbx_calls '^settings')" = "settings set clipboard.textCopy true --no-input
settings set clipboard.imagePaste true --no-input
settings set claude.remoteControl true --no-input" ]
    : >"$FAKE_SBX_DIR/calls"
    install --no-sbx-settings
    [ "$status" -eq 0 ]
    [ -z "$(sbx_calls '^settings')" ]
}

@test "an sbx setting that fails doesn't stop the others or the install" {
    ready
    echo clipboard.textCopy >"$FAKE_SBX_DIR/settings-fails"
    install
    [ "$status" -eq 0 ]
    [ "$(sbx_calls '^settings' | grep -c .)" -eq 3 ]
    [[ "$output" == *"[!] Turning on the sbx setting clipboard.textCopy...failed"* ]]
    [[ "$output" == *"Left to do"*"sbx settings set clipboard.textCopy true"* ]]
    [[ "$output" != *"sbx settings set clipboard.imagePaste true"* ]]
}

@test "GitHub's repository listed by another file (Nowhere's) is kept, not added twice" {
    mkdir -p "$AGENT_SANDBOX_APT_DIR/sources.list.d"
    printf 'Types: deb\nURIs: https://cli.github.com/packages\nSuites: stable\n' >"$AGENT_SANDBOX_APT_DIR/sources.list.d/nowhere-gh.sources"
    install
    [ "$status" -eq 0 ]
    [[ "$output" == *"already listed in $AGENT_SANDBOX_APT_DIR/sources.list.d/nowhere-gh.sources"* ]]
    [ ! -e "$AGENT_SANDBOX_APT_DIR/sources.list.d/github-cli.list" ]
    [ -z "$(tool_calls 'githubcli-archive-keyring')" ]
    grep -qx gh "$FAKE_TOOLS_DIR/packages"
}

@test "GitHub's repository listed twice stops with the command that fixes apt" {
    ready
    printf 'Types: deb\nURIs: https://cli.github.com/packages\nSuites: stable\n' >"$AGENT_SANDBOX_APT_DIR/sources.list.d/nowhere-gh.sources"
    install
    [ "$status" -eq 1 ]
    [[ "$output" == *"[X] $AGENT_SANDBOX_APT_DIR/sources.list.d/github-cli.list and $AGENT_SANDBOX_APT_DIR/sources.list.d/nowhere-gh.sources both list"* ]]
    [[ "$output" == *"sudo rm -f $AGENT_SANDBOX_APT_DIR/sources.list.d/github-cli.list"* ]]
}

@test "the distro's gh is replaced by GitHub's" {
    ready
    rm "$AGENT_SANDBOX_APT_DIR/sources.list.d/github-cli.list"
    install
    [ "$status" -eq 0 ]
    [ -n "$(tool_calls '^apt-get remove -y gh$')" ]
    [ -n "$(tool_calls '^apt-get install -y gh$')" ]
}

@test "a gh installed some other way is kept" {
    ready
    rm "$AGENT_SANDBOX_APT_DIR/sources.list.d/github-cli.list"
    grep -vx gh "$FAKE_TOOLS_DIR/packages" >"$BATS_TEST_TMPDIR/p"; mv "$BATS_TEST_TMPDIR/p" "$FAKE_TOOLS_DIR/packages"
    install
    [ "$status" -eq 0 ]
    [ -z "$(tool_calls '^apt-get')" ]
    [ ! -e "$AGENT_SANDBOX_APT_DIR/sources.list.d/github-cli.list" ]
}

@test "run from a clone, it still installs into ~/.agent-sandbox" {
    ready
    run bash "$REPO_ROOT/install.sh"
    [ "$status" -eq 0 ]
    [[ "$output" == *"Downloading Agent-Sandbox to $clone...done."* ]]
    grep -qx "source '$clone/agent-sandbox.sh'" "$HOME/.bashrc"
}

@test "run from a clone with AGENT_SANDBOX_DIR set to it, it uses that clone as it is" {
    ready
    AGENT_SANDBOX_DIR=$REPO_ROOT run bash "$REPO_ROOT/install.sh"
    [ "$status" -eq 0 ]
    [[ "$output" == *"Using the clone at $REPO_ROOT, which this script runs from"* ]]
    [[ "$output" != *"Updating"* ]]
    [ ! -e "$clone" ]
    grep -qx "source '$REPO_ROOT/agent-sandbox.sh'" "$HOME/.bashrc"
}

@test "a re-run keeps the clone the block loads, while it's still there" {
    ready
    AGENT_SANDBOX_DIR=$BATS_TEST_TMPDIR/a install
    [ "$status" -eq 0 ]
    install
    [ "$status" -eq 0 ]
    [[ "$output" == *"Keeping the clone your shell loads, at $BATS_TEST_TMPDIR/a"* ]]
    [[ "$output" == *"Updating $BATS_TEST_TMPDIR/a"* ]]
    [ ! -e "$clone" ]
    grep -qx "source '$BATS_TEST_TMPDIR/a/agent-sandbox.sh'" "$HOME/.bashrc"
}

@test "a re-run after the block's clone was deleted installs into ~/.agent-sandbox" {
    ready
    AGENT_SANDBOX_DIR=$BATS_TEST_TMPDIR/a install
    [ "$status" -eq 0 ]
    rm -rf "$BATS_TEST_TMPDIR/a"
    install
    [ "$status" -eq 0 ]
    [ -f "$clone/agent-sandbox.sh" ]
    [ "$(blocks "$HOME/.bashrc")" -eq 1 ]
    grep -qx "source '$clone/agent-sandbox.sh'" "$HOME/.bashrc"
}

@test "a folder in the clone's place that isn't a clone stops the install" {
    ready
    mkdir -p "$clone"
    install
    [ "$status" -eq 1 ]
    [[ "$output" == *"$clone exists and isn't a git clone"* ]]
}

@test "an unsupported release stops before installing anything" {
    os debian 12
    install
    [ "$status" -eq 1 ]
    [[ "$output" == *"[X] Debian 12: the install supports Debian 13+ and Ubuntu 24.04+"* ]]
    [ -z "$(tool_calls '^(apt-get|usermod)')" ]
}

@test "a derivative of an old Ubuntu, or of no known base, stops before installing anything" {
    printf 'ID=linuxmint\nVERSION_ID="21.3"\nID_LIKE="ubuntu debian"\nUBUNTU_CODENAME=jammy\n' >"$AGENT_SANDBOX_OS_RELEASE"
    install
    [ "$status" -eq 1 ]
    [[ "$output" == *"[X] linuxmint 21.3 (ubuntu jammy): the install supports"* ]]
    printf 'ID=linuxmint\nVERSION_ID="22"\nID_LIKE="ubuntu debian"\n' >"$AGENT_SANDBOX_OS_RELEASE"
    install
    [ "$status" -eq 1 ]
    [[ "$output" == *"(ubuntu release unknown): the install supports"* ]]
    os arch ""
    install
    [ "$status" -eq 1 ]
    [[ "$output" == *"[X] arch: the install supports"* ]]
    [ -z "$(tool_calls '^(apt-get|usermod)')" ]
}

@test "no /dev/kvm stops before installing anything" {
    rm "$AGENT_SANDBOX_KVM"
    install
    [ "$status" -eq 1 ]
    [[ "$output" == *"is missing, and sbx runs each sandbox as a KVM microVM"* ]]
    [ -z "$(tool_calls '^(apt-get|usermod)')" ]
}

@test "an sbx older than 0.51.0 gets a warning" {
    ready
    echo "v0.50.2 abc" >"$FAKE_SBX_DIR/version"
    install
    [ "$status" -eq 0 ]
    [[ "$output" == *"sbx 0.50.2 is older than 0.51.0"* ]]
}

# --- Choosing agents -------------------------------------------------------------------

@test "the prompt lists the table's agents in order, and Enter takes the ticked ones" {
    ready
    answers ""
    install
    [ "$status" -eq 0 ]
    local i=0 id
    for id in $(tsv_ids); do i=$((i + 1)); [[ "$output" == *"$i) $id"* ]]; done
    [[ "$output" == *"[x] 1) claude"* ]]
    # The set goes in the block, just before the source line
    [ "$(agents_in "$HOME/.bashrc")" = claude ]
    [ "$(grep -A1 '^export AGENT_SANDBOX_AGENTS=' "$HOME/.bashrc" | tail -n 1)" = "source '$clone/agent-sandbox.sh'" ]
}

@test "with nothing recorded, the agents found on the host are pre-ticked" {
    ready
    host_binaries
    answers ""
    install
    [ "$status" -eq 0 ]
    [[ "$output" == *"1) claude  (installed here)"* ]]
    [ "$(agents_in "$HOME/.bashrc")" = "$(tsv_ids | tr '\n' ',' | sed 's/,$//')" ]
}

@test "VS Code's copilot stub doesn't count as an installed copilot" {
    ready
    mkdir -p "$BATS_TEST_TMPDIR/code/copilot-shim"
    printf '#!/bin/sh\nexit 127\n' >"$BATS_TEST_TMPDIR/code/copilot-shim/copilot"
    chmod +x "$BATS_TEST_TMPDIR/code/copilot-shim/copilot"
    ln -s "$BATS_TEST_TMPDIR/code/copilot-shim/copilot" "$FAKE_TOOLS_DIR/bin/copilot"
    answers ""
    install
    [ "$status" -eq 0 ]
    [[ "$output" == *"[ ] 4) copilot"$'\n'* ]]
    [ "$(agents_in "$HOME/.bashrc")" = claude ]
}

@test "an unknown answer asks again; numbers and ids both count" {
    ready
    answers "claud" "1, claude"
    install
    [ "$status" -eq 0 ]
    [[ "$output" == *"Unknown agent 'claud'"* ]]
    [ "$(grep -c 'Numbers or ids' <<<"$output")" -eq 2 ]
    [ "$(agents_in "$HOME/.bashrc")" = claude ]
    answers ","
    install
    [[ "$output" == *"Choose at least one agent"* ]]
}

@test "no terminal and no flag: the recorded set is kept, and install says so" {
    ready
    AGENT_SANDBOX_TTY=$BATS_TEST_TMPDIR/no-tty install
    [ "$status" -eq 0 ]
    [[ "$output" == *"Agents: keeping claude (no terminal to ask in"*"--agents"* ]]
    [ "$(agents_in "$HOME/.bashrc")" = claude ]
    # A set changed by hand is read back from the block
    sed -i "s/^export AGENT_SANDBOX_AGENTS=.*/export AGENT_SANDBOX_AGENTS='claude,later'/" "$HOME/.bashrc"
    AGENT_SANDBOX_TTY=$BATS_TEST_TMPDIR/no-tty install
    [[ "$output" == *"Agents: keeping claude,later"* ]]
    [ "$(agents_in "$HOME/.bashrc")" = claude,later ]
    # and is what Enter keeps at a terminal
    answers ""
    install
    [[ "$output" == *"Enter keeps claude,later"* ]]
    [ "$(agents_in "$HOME/.bashrc")" = claude,later ]
}

@test "choosing cursor or kiro says it gets no plain command, and how to run it" {
    ready
    install --agents claude,cursor,kiro
    [ "$status" -eq 0 ]
    [[ "$output" == *"cursor has no plain 'cursor' command, which stays your IDE's; run it with: agent-sandbox --agent cursor (or cursor-local on this machine)"* ]]
    [[ "$output" == *"kiro has no plain 'kiro' command"*"agent-sandbox --agent kiro (or kiro-local"* ]]
    install --agents claude,codex
    [ "$status" -eq 0 ]
    [[ "$output" != *"no plain"* ]]
}

@test "exactly the agents.tsv rows that define no <id> get the no-plain-command note" {
    ready
    install --agents "$(tsv_ids | tr '\n' , | sed 's/,$//')"
    [ "$status" -eq 0 ]
    [ "$(sed -n "s/^\[\*\] \([a-z-]*\) has no plain '.*/\1/p" <<<"$output")" = "$(grep -v '^#' "$REPO_ROOT/tests/agents.tsv" | awk -F'\t' '$3 == "no" { print $1 }')" ]
}

@test "the last line never says to run an IDE's own command" {
    ready
    install --agents cursor,codex,kiro
    [ "$status" -eq 0 ]
    [[ "$(tail -n 2 <<<"$output" | head -n 1)" == *"cd into a project and run codex."* ]]
    install --agents cursor,kiro
    [ "$status" -eq 0 ]
    [[ "$(tail -n 2 <<<"$output" | head -n 1)" == *"cd into a project and run agent-sandbox --agent cursor."* ]]
}

@test "--agents replaces the set and skips the prompt" {
    ready
    our_block "export AGENT_SANDBOX_AGENTS='claude,later'" >"$HOME/.bashrc"
    answers "claud"
    install --agents claude
    [ "$status" -eq 0 ]
    [[ "$output" != *"Numbers or ids"* ]]
    [ "$(agents_in "$HOME/.bashrc")" = claude ]
}

@test "--agents is checked against the table before any step runs" {
    install --agents claude,nope
    [ "$status" -eq 1 ]
    [[ "$output" == *"[X] Unknown agent 'nope' in --agents; the agents are: $(tsv_ids | tr '\n' ' ' | sed 's/ $//' | sed 's/ /, /g')"* ]]
    install --agents ,
    [ "$status" -eq 1 ]
    [[ "$output" == *"--agents needs at least one agent"* ]]
    install --agents 1
    [ "$status" -eq 1 ]
    install --agents
    [ "$status" -eq 2 ]
    [ -z "$(tool_calls '^(apt-get|usermod)')" ]
    [ ! -e "$HOME/.bashrc" ]
}

# --- Claude subscription in OpenCode --------------------------------------------------------

subscription_in() { sed -n 's/^export AGENT_SANDBOX_OPENCODE_CLAUDE_SUBSCRIPTION=\(.*\)$/\1/p' "$1"; }

@test "asks about the Claude subscription only when claude and opencode are both chosen" {
    ready
    answers "claude"
    install
    [ "$status" -eq 0 ]
    [[ "$output" != *"Claude subscription"* ]]
    answers "opencode"
    install
    [[ "$output" != *"Claude subscription"* ]]
    answers "claude,opencode" "y"
    install
    [ "$status" -eq 0 ]
    [[ "$output" == *"Use your Claude subscription in OpenCode? [y/N]"* ]]
    [ "$(subscription_in "$HOME/.bashrc")" = 1 ]
    # Before the wrapper loads, like the agent set.
    [ "$(grep -A1 '^export AGENT_SANDBOX_OPENCODE_CLAUDE_SUBSCRIPTION=' "$HOME/.bashrc" | tail -n 1)" = "source '$clone/agent-sandbox.sh'" ]
    # The login steps.
    [[ "$output" == *"Log in to Claude for OpenCode"* ]]
}

@test "the Claude subscription question defaults to No, and on a re-run to the current value" {
    ready
    answers "claude,opencode" ""
    install
    [ -z "$(subscription_in "$HOME/.bashrc")" ]
    [[ "$output" != *"Log in to Claude for OpenCode"* ]]
    answers "" "yes"
    install
    [ "$(subscription_in "$HOME/.bashrc")" = 1 ]
    answers "" ""
    install
    [[ "$output" == *"Use your Claude subscription in OpenCode? [Y/n]"* ]]
    [ "$(subscription_in "$HOME/.bashrc")" = 1 ]
    answers "" "n"
    install
    [ -z "$(subscription_in "$HOME/.bashrc")" ]
}

@test "--opencode-claude-subscription and --no-opencode-claude-subscription answer it unattended" {
    ready
    AGENT_SANDBOX_TTY=$BATS_TEST_TMPDIR/no-tty install --agents claude,opencode --opencode-claude-subscription
    [ "$status" -eq 0 ]
    [[ "$output" != *"[y/N]"* ]]
    [ "$(subscription_in "$HOME/.bashrc")" = 1 ]
    [[ "$output" == *"Log in to Claude for OpenCode"* ]]
    # No terminal and no flag: kept.
    AGENT_SANDBOX_TTY=$BATS_TEST_TMPDIR/no-tty install --agents claude,opencode
    [ "$(subscription_in "$HOME/.bashrc")" = 1 ]
    answers "y"
    install --agents claude,opencode --no-opencode-claude-subscription
    [[ "$output" != *"[Y/n]"* ]]
    [ -z "$(subscription_in "$HOME/.bashrc")" ]
}

@test "the last line says where the log is, also after a failure" {
    ready
    install --agents claude
    [ "$status" -eq 0 ]
    [ "$(tail -n 1 <<<"$output")" = "[*] Log: $HOME/.local/state/agent-sandbox/install.log" ]
    export AGENT_SANDBOX_OS_RELEASE=$BATS_TEST_TMPDIR/no-such-file
    install
    [ "$status" -eq 1 ]
    [ "$(tail -n 1 <<<"$output")" = "[*] Log: $HOME/.local/state/agent-sandbox/install.log" ]
}
