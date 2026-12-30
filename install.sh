#!/usr/bin/env bash
# =============================================================================
#  install.sh: the install for Debian 13+ and Ubuntu 24.04+, and distros built on
#  them such as Linux Mint 22+ (see GLOSSARY.md).
#
#    curl -fsSL https://raw.githubusercontent.com/mookeyj79/Agent-Sandbox/main/install.sh | bash
#
#  or from a clone: bash install.sh
#
#  First it asks which agents to choose (--agents a,b chooses them instead, and
#  skips the question), so the rest needs no input. Then:
#
#    1. KVM: /dev/kvm must exist; adds you to the kvm group when you aren't in it
#    2. tools with apt: git, curl, gh (from GitHub's repository; the distro's is
#       too old), sbx (Docker's repository on Ubuntu, the release .deb on Debian)
#    3. the clone: AGENT_SANDBOX_DIR, else the clone your shell already loads
#       the wrapper from (when it's still there), else ~/.agent-sandbox; cloned
#       when absent, fast-forwarded when not. Running this script from a clone
#       doesn't make that clone the install: set AGENT_SANDBOX_DIR to it for that.
#    4. sign-ins: gh auth login and sbx login, each only when not signed in
#    5. sandbox settings: sbx policy init balanced when there is no global
#       policy yet, and the github secret as the command 'gh auth token'
#       Then sbx's own settings, off by default: copying text to this machine's
#       clipboard, pasting images from it, and Claude's /remote-control. Every
#       sandbox gets them; --no-sbx-settings leaves them as they are.
#       Then the skills every sandbox gets (mookeyj79/Skills, mattpocock/skills), when
#       sbx is signed in; otherwise the first run of an agent installs them.
#    6. the wrapper in new shells: a marked block, with the chosen agents as
#       AGENT_SANDBOX_AGENTS, in Nowhere's local override
#       (~/.config/nowhere/local.zsh, with a 'goto as' bookmark) when Nowhere is
#       bootstrapped, else in ~/.zshrc or ~/.bashrc, for your login shell
#       (docs/adr/0003-install-is-nowhere-aware-not-nowhere-dependent.md)
#       With Nowhere, also an update module, ~/.config/nowhere/update.d/Agent-Sandbox.sh,
#       so its update-system updates the clone
#
#  Safe to re-run: a step that is already done is skipped, and the block is
#  rewritten in place, with the agents it holds asked about again. Steps 4 and 5 never stop the install: what they couldn't
#  do is listed at the end, with the commands to run.
#
#  What each command prints goes to ~/.local/state/agent-sandbox/install.log; --debug
#  shows it on screen too (docs/adr/0006).
#
#  AGENT_SANDBOX_REPO points it at another remote. The tests move the system
#  paths it reads with AGENT_SANDBOX_OS_RELEASE (/etc/os-release),
#  AGENT_SANDBOX_KVM (/dev/kvm), AGENT_SANDBOX_APT_DIR (/etc/apt) and
#  AGENT_SANDBOX_TTY (/dev/tty).
# =============================================================================
set -euo pipefail

REPO=${AGENT_SANDBOX_REPO:-https://github.com/mookeyj79/Agent-Sandbox.git}
OS_RELEASE=${AGENT_SANDBOX_OS_RELEASE:-/etc/os-release}
KVM=${AGENT_SANDBOX_KVM:-/dev/kvm}
APT_DIR=${AGENT_SANDBOX_APT_DIR:-/etc/apt}
TTY=${AGENT_SANDBOX_TTY:-/dev/tty}
BEGIN_MARK="# >>> agent-sandbox >>>"
END_MARK="# <<< agent-sandbox <<<"
SBX_MIN=0.51.0

# The agents, in table order, as "<id> <host binary>" (the first of the row's host binaries). The
# wrappers hold the full table; tests/agents.tsv keeps all three in step.
AGENT_TABLE=("claude claude" "opencode opencode" "codex codex" "copilot copilot" "cursor cursor-agent"
    "devin devin" "docker-agent docker-agent" "droid droid" "kiro kiro-cli")
# Agents whose row defines no plain <id> command: on the host that name is their IDE's launcher.
NO_PLAIN_COMMAND="cursor kiro"

# --- Messages and the log ----------------------------------------------------------------
# [*] progress, [!] worth knowing, [X] failed, [?] waiting for you. Only the marker has a color,
# one of the terminal's own sixteen; without a terminal, or with NO_COLOR, there is none.
LOG="" DEBUG=""
COLOR=""
if [ -t 1 ] && [ -z "${NO_COLOR:-}" ]; then COLOR=1; fi
marker() { if [ -n "$COLOR" ]; then printf '\033[%sm[%s]\033[0m' "$1" "$2"; else printf '[%s]' "$2"; fi; }
to_log() { [ -z "$LOG" ] || printf '%s\n' "$*" >>"$LOG"; }
step() { to_log "[*] $*"; echo "$(marker 32 '*') $*"; }
warn() { to_log "[!] $*"; echo "$(marker 33 '!') $*" >&2; }
error() { to_log "[X] $*"; echo "$(marker 31 X) $*" >&2; }
die() { error "$*"; exit 1; }

# At 5 MB the log becomes install.log.1; .1 to .5 are kept. Without a log the install goes on.
open_log() {
    local dir=${XDG_STATE_HOME:-$HOME/.local/state}/agent-sandbox log n
    log=$dir/install.log
    { mkdir -p "$dir" && chmod 700 "$dir" && (umask 077 && : >>"$log"); } 2>/dev/null || return 0
    if [ -n "$(tail -c +5242880 "$log" | head -c 1 | tr '\0' x)" ]; then
        for n in 4 3 2 1; do [ ! -e "$log.$n" ] || mv -f "$log.$n" "$log.$((n + 1))"; done
        mv -f "$log" "$log.1"
        (umask 077 && : >"$log")
    fi
    LOG=$log
    to_log ""
    to_log "=== $(printf '%(%Y-%m-%d %H:%M:%S)T' -1) install.sh ==="
}

# run <text> <command>...: one line, "[*] <text>...done." What the command prints goes to the log;
# when it fails, its last 10 lines are shown too. Returns its status. run_optional is for a command
# the install goes on without: a [!], not an [X].
run() {
    local text=$1 out=$TMP/run.out rc=0
    shift
    if [ -n "$DEBUG" ]; then
        if "$@" </dev/null 2>&1 | tee "$out" >&2; then :; else rc=${PIPESTATUS[0]}; fi
    else
        "$@" </dev/null >"$out" 2>&1 || rc=$?
    fi
    to_log "$(sed 's/^/    /' "$out")"
    if [ "$rc" -eq 0 ]; then
        step "$text...done."
    else
        if [ -n "${OPTIONAL:-}" ]; then warn "$text...failed (exit $rc)."; else error "$text...failed (exit $rc)."; fi
        { tail -n 10 "$out" | sed 's/^/    /'; [ -z "$LOG" ] || echo "    Log: $LOG"; } >&2
    fi
    return "$rc"
}
run_optional() { local OPTIONAL=1; run "$@"; }

# installed CMD: CMD is on PATH, and isn't a stub that only says its agent isn't installed (VS
# Code's copilot, in a copilot-shim folder; agent-sandbox.sh's _agent_sandbox_stub).
installed() {
    local path
    path=$(command -v "$1" 2>/dev/null) || return 1
    case "$(readlink -f "$path" 2>/dev/null || printf '%s' "$path")/$path" in */copilot-shim/*) return 1 ;; esac
}

agent_ids() { local r; for r in "${AGENT_TABLE[@]}"; do printf '%s\n' "${r%% *}"; done; }
agent_list() { local r out=""; for r in "${AGENT_TABLE[@]}"; do out="$out${out:+, }${r%% *}"; done; printf '%s' "$out"; }

# parse_agents ANSWER [ids]: the agents in ANSWER (ids, or with no second argument their numbers
# too, separated by commas or spaces) as PARSED, comma-separated in table order. Fails with the
# first unknown entry in BAD, or BAD empty when ANSWER names no agent.
parse_agents() {
    local item id out="" ids items
    local -A pick=()
    mapfile -t ids < <(agent_ids)
    IFS=', ' read -ra items <<<"$1"
    BAD=""
    for item in "${items[@]}"; do
        [ -n "$item" ] || continue
        if [ -z "${2:-}" ] && [[ "$item" =~ ^[0-9]+$ ]] && [ "$item" -ge 1 ] && [ "$item" -le ${#ids[@]} ]; then
            pick[${ids[item - 1]}]=1
        # Not `agent_ids | grep -q`: grep quits at the match, and under pipefail the SIGPIPE that can
        # give agent_ids fails the test now and then.
        elif [[ " ${ids[*]} " == *" $item "* ]]; then
            pick[$item]=1
        else
            BAD=$item
            return 1
        fi
    done
    for id in "${ids[@]}"; do [ -z "${pick[$id]:-}" ] || out="$out${out:+,}$id"; done
    [ -n "$out" ] || return 1
    PARSED=$out
}

usage="usage: install.sh [--agents id,id...] [--[no-]opencode-claude-subscription] [--no-sbx-settings] [--debug]   (the header of install.sh lists its steps)"
CHOSEN="" FROM_FLAG="" SUB="" SUB_FROM_FLAG="" SBX_SETTINGS=1
while [ $# -gt 0 ]; do
    case "$1" in
        -h | --help) echo "$usage"; exit 0 ;;
        --agents) [ $# -ge 2 ] || { echo "$usage" >&2; exit 2; }; CHOSEN=$2 FROM_FLAG=1; shift 2 ;;
        --agents=*) CHOSEN=${1#*=} FROM_FLAG=1; shift ;;
        --opencode-claude-subscription) SUB=1 SUB_FROM_FLAG=1; shift ;;
        --no-opencode-claude-subscription) SUB=0 SUB_FROM_FLAG=1; shift ;;
        --no-sbx-settings) SBX_SETTINGS=""; shift ;;
        --debug) DEBUG=1; shift ;;
        *) echo "$usage" >&2; exit 2 ;;
    esac
done
# Checked before any step runs, so a typo leaves nothing half done
if [ -n "$FROM_FLAG" ]; then
    if parse_agents "$CHOSEN" ids; then
        CHOSEN=$PARSED
    elif [ -n "$BAD" ]; then
        die "Unknown agent '$BAD' in --agents; the agents are: $(agent_list)"
    else
        die "--agents needs at least one agent; the agents are: $(agent_list)"
    fi
fi

LEFT=()   # commands the install couldn't run for you, printed at the end
left() { LEFT+=("$1"); }

as_root() { if [ "$(id -u)" -eq 0 ]; then "$@"; else sudo "$@"; fi; }
# Before the first command that needs root: ask for the password once, on a line of its own, and
# keep sudo active until the install ends.
SUDO_OPEN=""
open_sudo() {
    [ -z "$SUDO_OPEN" ] && [ "$(id -u)" -ne 0 ] || return 0
    SUDO_OPEN=1
    if ! sudo -n true 2>/dev/null; then
        # Our own question and an empty one from sudo: sudo-rs puts any -p text inside its own
        { printf '%s Password for sudo: ' "$(marker 35 '?')" >/dev/tty; } 2>/dev/null || true
        sudo -v -p '' || die "Sudo is needed to go on"
    fi
    (while sleep 60; do kill -0 "$$" 2>/dev/null && sudo -n true 2>/dev/null || exit 0; done) >/dev/null 2>&1 &
}

# version_ge A B: A is B or newer
version_ge() { [ "$(printf '%s\n%s\n' "$2" "$1" | sort -V | head -n 1)" = "$2" ]; }

TMP=$(mktemp -d)
# The last line of every install, failed or not, is where its log is.
trap 'rm -rf "$TMP"; [ -z "$LOG" ] || step "Log: $LOG"' EXIT
open_log

# --- Platform -------------------------------------------------------------------------
unsupported="the install supports Debian 13+ and Ubuntu 24.04+, and distros built on them; on other systems follow Setup by hand in docs/setup.md"
command -v apt-get >/dev/null 2>&1 || die "apt-get not found: $unsupported"
[ -r "$OS_RELEASE" ] || die "Can't read $OS_RELEASE: $unsupported"
# os_release KEY: a value from os-release (the system's, read in a subshell)
# shellcheck disable=SC1090
os_release() { (. "$OS_RELEASE" && printf '%s' "${!1:-}"); }
DISTRO=$(os_release ID)
DISTRO_VERSION=$(os_release VERSION_ID)
case "$DISTRO" in
    debian) version_ge "${DISTRO_VERSION:-0}" 13 || die "Debian $DISTRO_VERSION: $unsupported" ;;
    ubuntu) version_ge "${DISTRO_VERSION:-0}" 24.04 || die "Ubuntu $DISTRO_VERSION: $unsupported" ;;
    *)
        # A derivative (Linux Mint, Pop!_OS, LMDE, ...): its own version means nothing to sbx, so
        # judge the Ubuntu or Debian release it is built on, by codename. Old codenames are listed,
        # so a release newer than this script still passes.
        case " $(os_release ID_LIKE) " in
            *" ubuntu "*) base=ubuntu codename=$(os_release UBUNTU_CODENAME)
                old="trusty xenial bionic cosmic disco eoan focal groovy hirsute impish jammy kinetic lunar mantic" ;;
            *" debian "*) base=debian codename=$(os_release DEBIAN_CODENAME)
                old="jessie stretch buster bullseye bookworm" ;;
            *) die "${DISTRO:-this distro}: $unsupported" ;;
        esac
        what="${DISTRO:-this distro} ${DISTRO_VERSION} ($base ${codename:-release unknown})"
        case " $old " in *" ${codename:-?} "*) die "$what: $unsupported" ;; esac
        [ -n "$codename" ] || die "$what: $unsupported"
        step "$what: installing as $base"
        DISTRO=$base ;;
esac
ARCH=$(dpkg --print-architecture)
case "$ARCH" in amd64 | arm64) ;; *) die "sbx has no build for $ARCH" ;; esac

# --- Agents ---------------------------------------------------------------------------
# Where the block goes (step 6) decides where the current set is read from.
NOWHERE_LOCAL=$HOME/.config/nowhere/local.zsh
NOWHERE=""
FILES=()
if [ -f "$NOWHERE_LOCAL" ]; then   # Nowhere's bootstrap creates it
    NOWHERE=1
    TARGET=$NOWHERE_LOCAL
    FILES=("$TARGET" "$HOME/.zshrc")   # ~/.zshrc is Nowhere's stub, which bootstrap rewrites
    step "Nowhere found: loading the wrapper from its local override"
else
    case "$(basename "${SHELL:-bash}")" in
        zsh) TARGET=$HOME/.zshrc ;;
        *) TARGET=$HOME/.bashrc ;;
    esac
    FILES=("$TARGET")
fi

# Under curl | bash, stdin is the script, so questions and sign-ins read the terminal itself.
have_tty() { { : <"$TTY"; } 2>/dev/null; }

# The set recorded in our block in $1, as written there; empty when there is none
recorded_agents() {
    [ -f "$1" ] || return 0
    awk -v b="$BEGIN_MARK" -v e="$END_MARK" '
        $0 == b { s = 1; next }
        s && $0 == e { s = 0; next }
        s && sub(/^export AGENT_SANDBOX_AGENTS=/, "") { gsub(/["\047]/, ""); print; exit }' "$1"
}
RECORDED=$(recorded_agents "$TARGET")

# Ask at the terminal. Ticked: the recorded set, else claude and the agents found on the host.
choose_agents() {
    local ticked=$RECORDED r id host i=0 mark note answer
    if [ -z "$ticked" ]; then
        ticked=claude
        for r in "${AGENT_TABLE[@]}"; do
            ! installed "${r#* }" || ticked="$ticked,${r%% *}"
        done
        parse_agents "$ticked" && ticked=$PARSED
    fi
    echo "$(marker 35 '?') Which agents do you want? Each one gets a command that runs it in a sandbox."
    for r in "${AGENT_TABLE[@]}"; do
        id=${r%% *} host=${r#* } i=$((i + 1)) mark=" " note=""
        case ",$ticked," in *",$id,"*) mark=x ;; esac
        ! installed "$host" || note="  (installed here)"
        printf '  [%s] %d) %s%s\n' "$mark" "$i" "$id" "$note"
    done
    exec 3<"$TTY"
    while :; do
        printf '    Numbers or ids, separated by commas (Enter keeps %s): ' "$ticked"
        IFS= read -r answer <&3 || { answer=""; echo; }   # no more input: as Enter
        if [ -z "${answer//[[:space:]]/}" ]; then
            CHOSEN=$ticked
            break
        elif parse_agents "$answer"; then
            CHOSEN=$PARSED
            break
        elif [ -n "$BAD" ]; then
            warn "Unknown agent '$BAD'; the agents are: $(agent_list)"
        else
            warn "Choose at least one agent"
        fi
    done
    # fd 3 stays open: the Claude-subscription question below reads on from where this stopped.
}
if [ -n "$FROM_FLAG" ]; then
    step "Agents: $CHOSEN (from --agents)"
elif have_tty; then
    choose_agents
    step "Agents: $CHOSEN"
else
    CHOSEN=${RECORDED:-claude}
    step "Agents: keeping $CHOSEN (no terminal to ask in; choose them with --agents id,id...)"
fi

# Say which chosen agents get no plain <id> command, and how to run them instead.
note_no_plain_command() {
    local id
    for id in $NO_PLAIN_COMMAND; do
        case ",$CHOSEN," in *",$id,"*) ;; *) continue ;; esac
        step "$id has no plain '$id' command, which stays your IDE's; run it with: agent-sandbox --agent $id (or $id-local on this machine)"
    done
}
note_no_plain_command

# Claude subscription in OpenCode: asked once when both claude and opencode are chosen (the
# flags answer it instead); the current value is the default. Without a terminal or a flag, or
# with only one of them chosen, the current value is kept.
recorded_subscription() {
    [ -f "$1" ] || return 0
    awk -v b="$BEGIN_MARK" -v e="$END_MARK" '
        $0 == b { s = 1; next }
        s && $0 == e { s = 0; next }
        s && sub(/^export AGENT_SANDBOX_OPENCODE_CLAUDE_SUBSCRIPTION=/, "") { gsub(/["\047]/, ""); print; exit }' "$1"
}
ask_subscription() {
    local answer hint="y/N"
    [ "$SUB" = 1 ] && hint="Y/n"
    # The agent question's fd 3, if it was asked, so a typed-ahead answer isn't read twice.
    { : <&3; } 2>/dev/null || exec 3<"$TTY"
    while :; do
        printf '%s Use your Claude subscription in OpenCode? [%s] ' "$(marker 35 '?')" "$hint"
        IFS= read -r answer <&3 || { answer=""; echo; }   # no more input: as Enter
        case "$answer" in
            "") break ;;
            [yY] | [yY][eE][sS]) SUB=1; break ;;
            [nN] | [nN][oO]) SUB=0; break ;;
            *) warn "Answer y or n" ;;
        esac
    done
    exec 3<&-
}
if [ -z "$SUB_FROM_FLAG" ]; then
    SUB=0
    [ "$(recorded_subscription "$TARGET")" != 1 ] || SUB=1
    if [[ ",$CHOSEN," == *,claude,* && ",$CHOSEN," == *,opencode,* ]] && have_tty; then ask_subscription; fi
fi

# --- 1. KVM ---------------------------------------------------------------------------
[ -e "$KVM" ] || die "$KVM is missing, and sbx runs each sandbox as a KVM microVM. Turn on virtualization (Intel VT-x / AMD-V) in the BIOS/UEFI, or nested virtualization if this machine is a VM, then re-run."
RELOGIN=""
ME=$(id -un)
in_kvm() { [[ " $(id -nG "$@") " == *" kvm "* ]]; }   # no grep -q pipe, as in parse_agents
if [ "$(id -u)" -ne 0 ]; then
    if ! in_kvm "$ME"; then
        open_sudo
        run "Adding $ME to the kvm group" as_root usermod -aG kvm "$ME" || exit 1
        RELOGIN=1
    elif ! in_kvm; then
        RELOGIN=1   # added earlier, but this login session predates it
    fi
fi

# --- 2. Tools -------------------------------------------------------------------------
APT_UPDATED=""
apt_install() {
    local pkg missing=()
    for pkg in "$@"; do dpkg -s "$pkg" >/dev/null 2>&1 || missing+=("$pkg"); done
    [ ${#missing[@]} -gt 0 ] || return 0
    open_sudo
    if [ -z "$APT_UPDATED" ]; then
        run "Refreshing the package list" as_root apt-get update || exit 1
        APT_UPDATED=1
    fi
    run "Installing ${missing[*]}" as_root env DEBIAN_FRONTEND=noninteractive apt-get install -y "${missing[@]}" || exit 1
}
apt_install git curl ca-certificates

# gh: GitHub's own repository. The distro's gh (2.45/2.46) no longer works with GitHub's API,
# so a gh from dpkg without that repository is replaced; a gh installed some other way is kept.
GH_LIST=$APT_DIR/sources.list.d/github-cli.list
GH_KEY=$APT_DIR/keyrings/githubcli-archive-keyring.gpg
GH_URI=https://cli.github.com/packages
# gh_listed_elsewhere: another sources file (Nowhere's nowhere-gh.sources, a hand-made one) lists
# GitHub's repository; it's kept, since apt refuses two entries for one URI with different keys
GH_OTHER=""
gh_listed_elsewhere() {
    local f
    for f in "$APT_DIR"/sources.list "$APT_DIR"/sources.list.d/*; do
        { [ -f "$f" ] && [ "$f" != "$GH_LIST" ]; } || continue
        grep -qF -- "$GH_URI" "$f" && GH_OTHER=$f && return 0
    done
    return 1
}
if command -v gh >/dev/null 2>&1 && ! dpkg -s gh >/dev/null 2>&1; then
    step "gh: installed outside apt; keeping it"
elif gh_listed_elsewhere; then
    [ ! -f "$GH_LIST" ] || die "$GH_LIST and $GH_OTHER both list GitHub's gh repository, so apt refuses to run. Remove this install's copy: sudo rm -f $GH_LIST $GH_KEY, then re-run"
    step "gh: GitHub's apt repository is already listed in $GH_OTHER; keeping it"
    apt_install gh
elif [ -f "$GH_LIST" ]; then
    apt_install gh
else
    open_sudo
    step "Adding GitHub's apt repository for gh"
    as_root mkdir -p -m 755 "$APT_DIR/keyrings" "$APT_DIR/sources.list.d"
    curl -fsSL https://cli.github.com/packages/githubcli-archive-keyring.gpg | as_root tee "$GH_KEY" >/dev/null ||
        die "Couldn't download GitHub's apt key; check the network and re-run"
    as_root chmod go+r "$GH_KEY"
    echo "deb [arch=$ARCH signed-by=$GH_KEY] https://cli.github.com/packages stable main" | as_root tee "$GH_LIST" >/dev/null
    APT_UPDATED=""
    if dpkg -s gh >/dev/null 2>&1; then
        run "Removing the distro's gh" as_root apt-get remove -y gh || exit 1
    fi
    apt_install gh
fi

if ! command -v sbx >/dev/null 2>&1; then
    if [ "$DISTRO" = ubuntu ]; then
        # Docker's apt repository, so apt upgrade keeps sbx current
        open_sudo
        curl -fsSL -o "$TMP/get-docker.sh" https://get.docker.com || die "Couldn't download https://get.docker.com; check the network and re-run"
        run "Adding Docker's apt repository" as_root env REPO_ONLY=1 sh "$TMP/get-docker.sh" || exit 1
        APT_UPDATED=""
        apt_install docker-sbx
    else
        # Docker's repository has no sbx for Debian: the release package instead
        deb=DockerSandboxes-linux-$ARCH-ubuntu2404.deb
        open_sudo
        run "Downloading $deb" curl -fsSL -o "$TMP/$deb" "https://github.com/docker/sbx-releases/releases/latest/download/$deb" || exit 1
        run "Installing sbx" as_root env DEBIAN_FRONTEND=noninteractive apt-get install -y "$TMP/$deb" || exit 1
    fi
    command -v sbx >/dev/null 2>&1 || die "sbx installed, but it isn't on PATH; open a new terminal and re-run"
fi
SBX_VERSION=$(sbx version 2>/dev/null | grep -oE '[0-9]+\.[0-9]+\.[0-9]+' | head -n 1 || true)
if [ -n "$SBX_VERSION" ] && ! version_ge "$SBX_VERSION" "$SBX_MIN"; then
    warn "sbx $SBX_VERSION is older than $SBX_MIN, which the wrappers need; update it (README: Updating)"
fi

# Lines outside our block that already source agent-sandbox.sh, as "<line number><tab><path>"
hand_loads() {
    [ -f "$1" ] || return 0
    awk -v b="$BEGIN_MARK" -v e="$END_MARK" '
        !skip && $0 == b { skip = e; next }
        skip { if ($0 == skip) skip = ""; next }
        /^[[:space:]]*(source|\.)[[:space:]]+/ && /agent-sandbox\.sh/ {
            p = $0
            sub(/^[[:space:]]*(source|\.)[[:space:]]+/, "", p)
            sub(/[[:space:]]+#.*$/, "", p)
            sub(/[[:space:]]+$/, "", p)
            gsub(/["\047]/, "", p)
            print FNR "\t" p
        }' "$1"
}
# A path from a hand-written line, with a leading ~, $HOME or ${HOME} expanded
home_path() {
    local p=$1
    # shellcheck disable=SC2088,SC2016  # a literal ~ or $HOME, as a hand-written line has them
    case "$p" in
        "~/"*) p=$HOME/${p#"~/"} ;;
        '$HOME/'*) p=$HOME/${p#'$HOME/'} ;;
        '${HOME}/'*) p=$HOME/${p#'${HOME}/'} ;;
    esac
    printf '%s' "$p"
}

# --- 3. The clone ---------------------------------------------------------------------
# The clone a loaded wrapper's line names, when that clone is still there: our block's line in
# $TARGET first, then a line of your own in any of $FILES. Empty when there is none.
loaded_clone() {
    local f line path=""
    [ ! -f "$TARGET" ] || path=$(awk -v b="$BEGIN_MARK" -v e="$END_MARK" '
        $0 == b { s = 1; next }
        s && $0 == e { s = 0; next }
        s && sub(/^source[[:space:]]+/, "") { gsub(/["\047]/, ""); print; exit }' "$TARGET")
    [ -z "$path" ] || [ ! -f "$path" ] || { dirname "$path"; return; }
    for f in "${FILES[@]}"; do
        while IFS=$'\t' read -r line path; do
            [ -n "$line" ] || continue
            path=$(home_path "$path")
            [ ! -f "$path" ] || { dirname "$path"; return; }
        done < <(hand_loads "$f")
    done
}
SELF=""
if [ -n "${BASH_SOURCE[0]:-}" ] && [ -f "${BASH_SOURCE[0]}" ]; then
    SELF=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd -P)
fi
if [ -n "${AGENT_SANDBOX_DIR:-}" ]; then
    DIR=$AGENT_SANDBOX_DIR
else
    DIR=$(loaded_clone)
    if [ -n "$DIR" ]; then
        step "Keeping the clone your shell loads, at $DIR (set AGENT_SANDBOX_DIR to move it)"
    else
        DIR=$HOME/.agent-sandbox
    fi
fi
if [ -n "$SELF" ] && [ -d "$DIR" ] && [ "$(cd "$DIR" && pwd -P)" = "$SELF" ]; then
    step "Using the clone at $DIR, which this script runs from"   # yours to update, maybe on a branch
elif [ -d "$DIR/.git" ]; then
    run "Updating $DIR" git -C "$DIR" pull --ff-only || exit 1
elif [ -e "$DIR" ]; then
    die "$DIR exists and isn't a git clone; move it or set AGENT_SANDBOX_DIR, then re-run"
else
    run "Downloading Agent-Sandbox to $DIR" git clone "$REPO" "$DIR" || exit 1
fi
DIR=$(cd "$DIR" && pwd)
case "$DIR" in *"'"*) die "The clone's path must not contain a single quote: $DIR" ;; esac
[ -f "$DIR/agent-sandbox.sh" ] || die "$DIR has no agent-sandbox.sh; is it an Agent-Sandbox clone?"

# --- 4. Sign-ins ----------------------------------------------------------------------

if gh auth status >/dev/null 2>&1; then
    step "GitHub: signed in"
elif have_tty; then
    echo "$(marker 35 '?') GitHub needs you to sign in (gh auth login)"
    gh auth login <"$TTY" || warn "gh auth login didn't finish"
fi
GH_OK=""
if gh auth status >/dev/null 2>&1; then GH_OK=1; else left "gh auth login"; fi

# sbx has no status command; sbx diagnose reports both the sign-in and the global policy.
DIAG=""
diagnose() { DIAG=$(sbx diagnose 2>&1 || true); }
sbx_signed_in() { grep -Eq 'Authentication[[:space:]]+[^[:space:]]+[[:space:]]+authenticated[[:space:]]*$' <<<"$DIAG"; }
sbx_policy_set() { grep -Eq 'Global network policy[[:space:]]+[^[:space:]]+[[:space:]]+initialized[[:space:]]*$' <<<"$DIAG"; }

diagnose
if sbx_signed_in; then
    step "Docker: signed in"
elif have_tty; then
    echo "$(marker 35 '?') Docker needs you to sign in (sbx login)"
    if sbx login <"$TTY"; then diagnose; else warn "sbx login didn't finish"; fi
fi

# --- 5. Sandbox settings --------------------------------------------------------------
SECRET_CMD="sbx secret set github --command 'gh auth token' -f"
if ! sbx_signed_in; then
    left "sbx login"
    left "sbx policy init balanced   # skip it if sbx diagnose says the global network policy is initialized"
    left "$SECRET_CMD"
else
    if sbx_policy_set; then
        step "Network policy: already set"
    else
        run_optional "Setting the network policy" sbx policy init balanced --no-input || left "sbx policy init balanced"
    fi
    if [ -n "$GH_OK" ]; then
        # Stored as a command, so sbx reads the current token itself and a new token needs nothing.
        run_optional "Giving sandboxes GitHub access" sbx secret set github --command 'gh auth token' -f --no-input || left "$SECRET_CMD"
    else
        left "$SECRET_CMD   # after gh auth login"
    fi
fi

# sbx's own settings, for every sandbox on this machine; they don't need the sign-in.
if [ -n "$SBX_SETTINGS" ]; then
    for key in clipboard.textCopy clipboard.imagePaste claude.remoteControl; do
        run_optional "Turning on the sbx setting $key" sbx settings set "$key" true --no-input || left "sbx settings set $key true"
    done
else
    step "sbx settings: left as they are (--no-sbx-settings)"
fi

# The skills, through the wrapper's own skill sync, so the list of repos and the record of what's
# installed stay in one place. It reports a failed install itself, and each run of an agent
# retries it.
if sbx_signed_in; then
    step "Installing the skills for sandboxes (mookeyj79/Skills, mattpocock/skills)"
    # shellcheck disable=SC2016  # $1 is the child's
    _AGENT_SANDBOX_LOG=$LOG bash -c 'source "$1/agent-sandbox.sh" && _agent_sandbox_sync_skills' _ "$DIR" </dev/null ||
        warn "Couldn't install the skills; the first run of an agent tries again"
fi

# --- 6. The wrapper in new shells -----------------------------------------------------
same_clone() {
    local p d
    p=$(home_path "$1")
    d=$(cd "$(dirname "$p")" 2>/dev/null && pwd -P) || return 1
    [ "$d" = "$(cd "$DIR" && pwd -P)" ]
}
LOADED="" LOADED_AT=""
for f in "${FILES[@]}"; do
    while IFS=$'\t' read -r line path; do
        [ -n "$line" ] || continue
        if ! same_clone "$path"; then
            die "$f already loads a wrapper from another clone ($path, line $line). Remove that line, or re-run with AGENT_SANDBOX_DIR set to that clone."
        fi
        if [ "$f" = "$TARGET" ]; then
            LOADED=1
            [ -n "$LOADED_AT" ] || LOADED_AT=$line
        else
            warn "$f also loads the wrapper (line $line). Nowhere's bootstrap rewrites that file, so the line will be lost then; the local override loads it now, so remove that line."
        fi
    done < <(hand_loads "$f")
done

BLOCK=""
add() { BLOCK="$BLOCK$1"$'\n'; }
add "export AGENT_SANDBOX_AGENTS='$CHOSEN'"   # read by the wrapper as it loads, so before it
[ "$SUB" != 1 ] || add "export AGENT_SANDBOX_OPENCODE_CLAUDE_SUBSCRIPTION=1"
if [ -n "$LOADED" ]; then
    step "$TARGET already loads the wrapper; leaving that line as it is"
else
    add "source '$DIR/agent-sandbox.sh'"
fi
[ -z "$NOWHERE" ] || add "typeset -gA NowhereGotoBookmarks; NowhereGotoBookmarks[as]='$DIR'"
BLOCK="$BEGIN_MARK"$'\n'"# Written by Agent-Sandbox's install.sh; re-running it rewrites this block."$'\n'"$BLOCK$END_MARK"

# Replace our block in $1 with $BLOCK, where the first one was.
# When the wrapper is loaded by a line of your own, the block goes just above that line instead,
# so the agent set is read first; with neither, it goes at the end. The rest of the file is kept
# as it is, and so are its permissions (the local override is owner-only).
write_block() {
    local file=$1 new=$TMP/block blockfile=$TMP/block.text
    mkdir -p "$(dirname "$file")"
    [ -e "$file" ] || : >"$file"
    printf '%s\n' "$BLOCK" >"$blockfile"
    awk -v b="$BEGIN_MARK" -v e="$END_MARK" -v at="$LOADED_AT" -v bf="$blockfile" '
        function emit(   l) { if (!done) { while ((getline l < bf) > 0) print l; done = 1 } }
        !skip && $0 == b { skip = e; if (!at) emit(); next }
        skip { if ($0 == skip) skip = ""; next }
        FNR == at { emit() }
        { print }' "$file" >"$new"
    if ! grep -qxF -- "$BEGIN_MARK" "$new"; then
        local sep=""   # end the last line, then one blank line before the block
        if [ -s "$new" ]; then
            [ -z "$(tail -c 1 "$new")" ] || sep=$'\n'
            [ -z "$(tail -n 1 "$new")" ] || sep="$sep"$'\n'
        fi
        printf '%s%s\n' "$sep" "$BLOCK" >>"$new"
    fi
    if cmp -s "$new" "$file"; then
        step "$file: already up to date"
    else
        cat "$new" >"$file"
        step "$file: wrapper block written"
    fi
}
write_block "$TARGET"

# Nowhere's update-system runs each executable in update.d and shows its file name. The work is the
# wrapper's; a file there that isn't ours stays as it is.
write_update_module() {
    local file=$HOME/.config/nowhere/update.d/Agent-Sandbox.sh new=$TMP/module
    cat >"$new" <<EOF
#!/usr/bin/env bash
# Written by Agent-Sandbox's install.sh; re-running it rewrites this file.
# Nowhere's update-system runs it to update the clone: 0 updated, 100 already the latest,
# 101 not installed.
[ -f '$DIR/agent-sandbox.sh' ] || exit 101
source '$DIR/agent-sandbox.sh'
_agent_sandbox_update_module
EOF
    if [ -e "$file" ] && ! grep -q "^# Written by Agent-Sandbox's install" "$file"; then
        warn "$file isn't the install's, so it was left alone. To have update-system update Agent-Sandbox, move it away and run the install again"
    elif [ -x "$file" ] && cmp -s "$new" "$file"; then
        step "$file: already up to date"
    else
        mkdir -p "$(dirname "$file")"
        cat "$new" >"$file"
        chmod 755 "$file"
        step "Nowhere's update-system now updates Agent-Sandbox too"
    fi
}
[ -z "$NOWHERE" ] || write_update_module

# --- Done -----------------------------------------------------------------------------
step "Agent-Sandbox is installed in $DIR"
# What to run first: the first chosen agent with a plain <id> command; for IDE launchers alone,
# the entry point, as their plain name opens the IDE.
first="agent-sandbox --agent ${CHOSEN%%,*}"
for id in ${CHOSEN//,/ }; do
    case " $NO_PLAIN_COMMAND " in *" $id "*) continue ;; esac
    first=$id
    break
done
login=""
case ",$CHOSEN," in *,claude,*) login=" Inside Claude, run /login once." ;; esac
step "Left to do:"
[ ${#LEFT[@]} -eq 0 ] || printf '    Run: %s\n' "${LEFT[@]}"
if [ -n "$RELOGIN" ]; then
    echo "    Log out and back in (or reboot) so the kvm group applies, then cd into a project and run $first."
else
    echo "    Open a new terminal, cd into a project and run $first.$login"
fi
if [ "$SUB" = 1 ]; then
    echo "    Log in to Claude for OpenCode: docs/opencode.md, \"Claude subscription\""
fi
