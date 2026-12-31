# shellcheck shell=bash
# Runs a coding agent inside a throwaway Docker Sandbox (sbx) instead of directly on the host.
# Works in Linux/macOS bash or zsh, and Git Bash on Windows.
#
# Install: add this line to ~/.bashrc (or ~/.zshrc):
#     source /path/to/agent-sandbox.sh
#
# Usage: agent-sandbox --agent <id> [args...]   runs agent <id> (any in the table below), passing
#        every later argument to it unchanged. Nothing may come before --agent: that place is
#        kept for wrapper flags.
#   agent-sandbox --allow-all-network [sandbox]   approves the blocked network requests waiting
#                                      now, in every sandbox or only that one; later ones still ask
#   <id> [args...]                     the same, for each chosen agent: the ids in
#                                      AGENT_SANDBOX_AGENTS (comma-separated; unset means claude)
#   So with Claude chosen, cd into a project and run `claude`, `claude --resume`, `claude "fix the bug"`, ...
#   - Every run gets a fresh sandbox that is deleted when the agent exits.
#   - Session history is saved on the host and restored into the next sandbox, so --resume works.
#   - Several windows (same or different folders) each get their own sandbox.
#   - On Windows, Git Bash and PowerShell share the same history store.
#
# Defaults: AGENT_SANDBOX_CLAUDE_MODEL, AGENT_SANDBOX_CLAUDE_EFFORT and
# AGENT_SANDBOX_CLAUDE_PERMISSION_MODE override the ones in sandbox/setup.sh; set one to "" or
# "unset" to keep the sandbox's own setting.
#   AGENT_SANDBOX_OPENCODE_CLAUDE_SUBSCRIPTION=1   OpenCode uses your Claude subscription through
#                                    claude-agent (docs/opencode.md: "Claude subscription"), and
#                                    there is one more command, if it's set before this file loads:
#   opencode-claude-login [sandbox]    logs Claude in, in the OpenCode sandbox that's running
#
# opencode-remote-control [sandbox] [--address <ip>]   open the running OpenCode session on another
#                                  device; --stop ends it (docs/opencode.md: "Remote control")
#
# Earlier sessions from every project are mounted read-only so the agent can look things up in them.
#   AGENT_SANDBOX_SHARE_HISTORY=0   keep them out (this folder's own sessions are still restored)
#
# AGENT_SANDBOX_OPENCODE_PERMISSION_MODE: auto (default) has a model judge each of OpenCode's
# actions (allow, ask or deny); allow, "" or "unset" keeps the sandbox's allow-all.
#
# AGENT_SANDBOX_OPENCODE_MODEL=<provider>/<model> is OpenCode's default model; not set, setup picks
# one that works (docs/opencode.md: "Model and providers"); "" or "unset" keeps OpenCode's own.
#
# AGENT_SANDBOX_OLLAMA=<host>:<port> gives OpenCode an ollama provider for that Ollama server
# (localhost reaches this machine). sandbox/setup.sh warns and skips it when the server is down.
# Not set, setup detects a server at this machine's localhost:11434, silently when there's none;
# "" or "unset" turns Ollama off. AGENT_SANDBOX_OLLAMA_CONTEXT=<tokens> tells OpenCode the server's
# OLLAMA_CONTEXT_LENGTH, which Ollama doesn't report.
#
# Each new sandbox gets AGENT_SANDBOX_CPUS CPUs (default 4, at most the host's) and
# AGENT_SANDBOX_MEMORY memory (default 4g); "" or "unset" leaves that one to sbx.
#
# Escape hatches:
#   <id>-local ...            run the agent on the host (an error if it isn't installed there)
#   command claude ...        the same, without the wrapper
#   AGENT_SANDBOX_NO_SANDBOX=1   make `<id>` use the host
#
# Self-update: once a day, the first command fast-forwards this clone when it's on its remote's
# default branch with no local changes or commits. However this file changed since the shell
# loaded it (that update, one in another window, a git pull), a command reruns on the new version.
#   AGENT_SANDBOX_NO_UPDATE=1   turn it off
#
# Git Bash note: run it inside Windows Terminal (the old mintty window has no real console).

_AGENT_SANDBOX_DIR="$(cd "$(dirname "${BASH_SOURCE[0]:-$0}")" && pwd)"
_AGENT_SANDBOX_LOADED="$(cksum 2>/dev/null < "$_AGENT_SANDBOX_DIR/agent-sandbox.sh" || :)"   # the version this shell runs

# ---- Messages and the log -------------------------------------------------------------------
# Every line starts with a marker: [*] progress, [!] worth knowing, [X] failed, [D] detail, which
# is on screen only with AGENT_SANDBOX_DEBUG=1 (a flag would be the agent's). Only the marker has
# a color, one of the terminal's own sixteen; without a terminal, or with NO_COLOR, there is none.
# All of it, and what the commands behind it print, goes to launch.log in
# ${XDG_STATE_HOME:-~/.local/state}/agent-sandbox (docs/adr/0006). Everything goes to stderr: stdout
# is the agent's.
_AGENT_SANDBOX_LOG="${_AGENT_SANDBOX_LOG:-}"   # install.sh passes its own on
_AGENT_SANDBOX_LINE=""                         # a line on screen that waits for its result

_agent_sandbox_log() { [ -z "$_AGENT_SANDBOX_LOG" ] || printf '%s\n' "$*" 2>/dev/null >> "$_AGENT_SANDBOX_LOG" || :; }

# Start this run's part of launch.log, under a header with the wrapper's commit, so a stale
# checkout shows. At 5 MB the log becomes launch.log.1; .1 to .5 are kept. Windows can share it.
_agent_sandbox_log_open() {
    local dir="${XDG_STATE_HOME:-$HOME/.local/state}/agent-sandbox" log size n
    log="$dir/launch.log"
    _AGENT_SANDBOX_LOG=""
    { mkdir -p "$dir" && chmod 700 "$dir" && (umask 077; : >> "$log"); } 2>/dev/null || return 0
    size=$(wc -c < "$log" | tr -d ' ')
    if [ "$size" -ge "${_AGENT_SANDBOX_LOG_MAX:-5242880}" ]; then
        for n in 4 3 2 1; do
            [ ! -e "$log.$n" ] || mv -f "$log.$n" "$log.$((n + 1))" 2>/dev/null
        done
        mv -f "$log" "$log.1" 2>/dev/null
        (umask 077; : >> "$log") 2>/dev/null
    fi
    _AGENT_SANDBOX_LOG="$log"
    _agent_sandbox_log ""
    _agent_sandbox_log "=== $(date '+%Y-%m-%d %H:%M:%S') agent-sandbox ($(git -C "$_AGENT_SANDBOX_DIR" rev-parse --short HEAD 2>/dev/null || echo unknown)): $* ==="
}

# _agent_sandbox_mark <color number> <sign>: the marker, colored when stderr is a terminal
_agent_sandbox_mark() {
    if [ -t 2 ] && [ -z "${NO_COLOR:-}" ]; then printf '\033[%sm[%s]\033[0m ' "$1" "$2" >&2; else printf '[%s] ' "$2" >&2; fi
}
_agent_sandbox_message() {
    _agent_sandbox_log "[$2] $3"
    [ -z "$_AGENT_SANDBOX_LINE" ] || printf '\r\033[K' >&2
    _AGENT_SANDBOX_LINE=""
    _agent_sandbox_mark "$1" "$2"
    printf '%s\n' "$3" >&2
}
_agent_sandbox_say() { _agent_sandbox_message 32 '*' "$*"; }
_agent_sandbox_warn() { _agent_sandbox_message 33 '!' "$*"; }
_agent_sandbox_fail() { _agent_sandbox_message 31 X "$*"; }
_agent_sandbox_detail() {
    if [ "${AGENT_SANDBOX_DEBUG-}" = 1 ]; then _agent_sandbox_message 36 D "$*"; else _agent_sandbox_log "[D] $*"; fi
}

# What a command printed: all of it to the log ...
_agent_sandbox_output() {
    [ -n "$1" ] || return 0
    _agent_sandbox_log "$(printf '%s\n' "$1" | sed 's/^/    /')"
    [ "${AGENT_SANDBOX_DEBUG-}" != 1 ] || printf '%s\n' "$1" | sed 's/^/    /' >&2
}
# ... and, after the [X] or [!] line of one that failed, its last 10 lines on screen too.
_agent_sandbox_why() {
    [ -z "$1" ] || printf '%s\n' "$1" | tail -n 10 | sed 's/^/    /' >&2
    [ -z "$_AGENT_SANDBOX_LOG" ] || printf '    Log: %s\n' "$_AGENT_SANDBOX_LOG" >&2
    _agent_sandbox_log "$(printf '%s\n' "$1" | sed 's/^/    /')"
}

# What sandbox/setup.sh reports on stderr, line by line as it comes: its marked lines become ours.
# Anything else is a command's own output, for the log and for file $1.
_agent_sandbox_relay() {
    local line
    while IFS= read -r line; do
        line="${line%$'\r'}"
        case "$line" in
            "[*] "*) _agent_sandbox_say "${line#"[*] "}" ;;
            "[!] "*) _agent_sandbox_warn "${line#"[!] "}" ;;
            "[X] "*) _agent_sandbox_fail "${line#"[X] "}" ;;
            "[D] "*) _agent_sandbox_detail "${line#"[D] "}" ;;
            *) printf '%s\n' "$line" >> "$1"; _agent_sandbox_output "$line" ;;
        esac
    done
}

# ---- Agent table --------------------------------------------------------------------------
# Every agent the wrapper can run, by sbx agent id: its host binary (alternatives split by "|",
# the first installed one wins; one may carry arguments, as "docker agent"), whether it defines a
# plain `<id>` command (no for IDE launchers), how it gets skills (kit: sbx mounts them; copy:
# prepare copies them in), and the user settings passed to sandbox/setup.sh. tests/agents.tsv
# holds the same table, which the PowerShell wrapper must match too.
_agent_sandbox_agent_ids() { printf '%s' "claude opencode codex copilot cursor devin docker-agent droid kiro"; }   # table order

# One agent's row after its id, tab-separated; fails for an id not in the table.
_agent_sandbox_agent() {
    case "$1" in
        claude) printf '%s\t%s\t%s\t%s' claude yes kit \
                    "AGENT_SANDBOX_CLAUDE_MODEL AGENT_SANDBOX_CLAUDE_EFFORT AGENT_SANDBOX_CLAUDE_PERMISSION_MODE" ;;
        opencode) printf '%s\t%s\t%s\t%s' opencode yes kit \
                    "AGENT_SANDBOX_OPENCODE_PERMISSION_MODE AGENT_SANDBOX_OLLAMA AGENT_SANDBOX_OLLAMA_CONTEXT AGENT_SANDBOX_OPENCODE_CLAUDE_SUBSCRIPTION AGENT_SANDBOX_OPENCODE_MODEL" ;;
        codex) printf '%s\t%s\t%s\t%s' codex yes kit AGENT_SANDBOX_OLLAMA ;;
        copilot) printf '%s\t%s\t%s\t%s' copilot yes kit AGENT_SANDBOX_OLLAMA ;;
        cursor) printf '%s\t%s\t%s\t%s' "cursor-agent|agent" no kit "" ;;
        devin) printf '%s\t%s\t%s\t%s' devin yes kit "" ;;
        docker-agent) printf '%s\t%s\t%s\t%s' "docker-agent|docker agent" yes copy AGENT_SANDBOX_OLLAMA ;;
        droid) printf '%s\t%s\t%s\t%s' droid yes kit "" ;;
        kiro) printf '%s\t%s\t%s\t%s' kiro-cli no copy "" ;;
        *) return 1 ;;
    esac
}

# Whether Docker's CLI has plugin docker-$1, by a look in the folders it loads plugins from (not
# by running docker, which is slow and may start Docker Desktop).
_agent_sandbox_docker_plugin() {
    local d
    for d in "${DOCKER_CONFIG:-$HOME/.docker}/cli-plugins" /usr/local/lib/docker/cli-plugins \
             /usr/local/libexec/docker/cli-plugins /usr/lib/docker/cli-plugins /usr/libexec/docker/cli-plugins \
             /Applications/Docker.app/Contents/Resources/cli-plugins \
             "${PROGRAMFILES:-/nonexistent}/Docker/cli-plugins" "${PROGRAMDATA:-/nonexistent}/Docker/cli-plugins"; do
        [ -f "$d/docker-$1" ] || [ -f "$d/docker-$1.exe" ] && return 0
    done
    return 1
}

# The host command for an agent: the first of its row's host binaries that is installed, with any
# arguments that go with it (as "docker agent", which also needs that Docker CLI plugin); fails if
# none is. The subshell drops the wrapper's own functions, so `command -v` finds only a real binary.
_agent_sandbox_host_command() {
    local row alts alt path
    row="$(_agent_sandbox_agent "$1")" || return 1
    alts=${row%%$'\t'*}
    while [ -n "$alts" ]; do
        alt=${alts%%|*}
        if path="$(unset -f "$1" "${alt%% *}" 2>/dev/null; command -v "${alt%% *}" 2>/dev/null)" &&
           ! _agent_sandbox_stub "$path" &&
           { [[ "$alt" != "docker "* ]] || _agent_sandbox_docker_plugin "${alt#docker }"; }; then
            printf '%s' "$alt"
            return 0
        fi
        [ "$alt" = "$alts" ] && break
        alts=${alts#*|}
    done
    return 1
}

# A stub that only says its agent isn't installed: VS Code puts one named copilot on PATH, in a
# copilot-shim folder (on Linux through a link in /usr/bin). install.sh and the PowerShell
# wrapper and installer treat it the same.
_agent_sandbox_stub() {
    case "$(readlink -f "$1" 2>/dev/null || printf '%s' "$1")/$1" in */copilot-shim/*) return 0 ;; esac
    return 1
}

_agent_sandbox_is_windows() {
    case "$(uname -s)" in MINGW*|MSYS*|CYGWIN*) return 0 ;; *) return 1 ;; esac
}

# Host path in the form sbx expects (Windows: C:/Users/...).
_agent_sandbox_hostpath() {
    if _agent_sandbox_is_windows; then cygpath -m "$1"; else printf '%s' "$1"; fi
}

# The VM size flags for `sbx create`, one per line. Left to sbx, a sandbox gets every host CPU
# and half the host's RAM, so a few busy sandboxes and a local model can run the host out of
# memory, and its OOM killer takes a whole VM (docs/research/sbx-vm-resilience.md).
# AGENT_SANDBOX_CPUS (default 4, at most the host's CPUs) and AGENT_SANDBOX_MEMORY (default 4g);
# "" or "unset" leaves that one to sbx.
_agent_sandbox_size_args() {
    local cpus="${AGENT_SANDBOX_CPUS-4}" mem="${AGENT_SANDBOX_MEMORY-4g}" host
    case "$cpus" in
        ""|unset) ;;
        *[!0-9]*|0*) _agent_sandbox_warn "AGENT_SANDBOX_CPUS=$cpus isn't a whole number of CPUs, so sbx picks the sandbox's CPUs" ;;
        *)  host="$(getconf _NPROCESSORS_ONLN 2>/dev/null || nproc 2>/dev/null)"
            [[ "$host" =~ ^[1-9][0-9]*$ ]] && [ "$cpus" -gt "$host" ] && cpus="$host"
            printf -- '--cpus\n%s\n' "$cpus" ;;
    esac
    case "$mem" in
        ""|unset) ;;
        *)  if [[ "$mem" =~ ^[1-9][0-9]*[mMgG]$ ]]; then printf -- '--memory\n%s\n' "$mem"
            else _agent_sandbox_warn "AGENT_SANDBOX_MEMORY=$mem isn't a size like 4g or 6144m, so sbx picks the sandbox's memory"
            fi ;;
    esac
}

# ---- History store ------------------------------------------------------------------------
# Session history lives on the host, one folder per agent and project
# (<data>/agent-sandbox/history/<agent>/<key>), so --resume works across throwaway sandboxes.
# Callers only need: project_key, new_name, prepare, close.
# The sandbox name carries the agent and project key, so a leftover sandbox can be traced to its
# folder.

# Where the history store and the one before the rename live: %LOCALAPPDATA% on Windows (shared
# with the PowerShell wrapper), else the XDG data folder.
_agent_sandbox_data_home() {
    if _agent_sandbox_is_windows; then
        cygpath -u "$LOCALAPPDATA"
    else
        printf '%s' "${XDG_DATA_HOME:-$HOME/.local/share}"
    fi
}

_agent_sandbox_store_root() { printf '%s/agent-sandbox/history' "$(_agent_sandbox_data_home)"; }

# The project folder as its key is built from: Windows form on Windows (`pwd -W`), else with
# symlinks resolved (`pwd -P`), so a folder reached by two paths has one key and one history.
_agent_sandbox_here() {
    if _agent_sandbox_is_windows; then pwd -W; else pwd -P; fi
}

# One-time merge of history saved under the key of the path as typed ($1), from before keys
# used the resolved path, into the resolved path's key ($2), for every agent. A move when the
# new folder doesn't exist yet; otherwise files the new folder lacks are copied over and the
# old folder is marked done, so it's merged once and nothing is overwritten. The agents come
# from the table, not a glob of the store: zsh fails a glob that matches nothing (a fresh install).
_agent_sandbox_merge_moved_history() {
    local old_key="$1" new_key="$2" root agent old new
    [ "$old_key" != "$new_key" ] || return 0
    root="$(_agent_sandbox_store_root)"
    for agent in $(_agent_sandbox_agent_ids); do
        old="$root/$agent/$old_key" new="$root/$agent/$new_key"
        if [ ! -d "$old" ] || [ -e "$old/.merged" ]; then continue; fi
        if [ ! -e "$new" ]; then
            mv "$old" "$new" 2>/dev/null || true
        elif cp -Rn "$old/." "$new/" 2>/dev/null; then
            : > "$old/.merged"
        fi
    done
}

# Project key for a folder: <leaf>-<hash>, with no agent in it. On Windows, pass the Windows form
# of the path (`pwd -W`); it is normalized like the PowerShell wrapper does, so both share a
# history folder (see tests/project-keys.tsv).
_agent_sandbox_project_key() {
    local norm="$1" hash leaf
    if _agent_sandbox_is_windows; then
        # shellcheck disable=SC1003  # '\\' is a literal backslash for tr, not an escaped quote
        # A-Z only (C locale), whatever tr would do with other capitals: the PowerShell wrapper matches.
        norm="$(printf '%s' "$norm" | tr '/' '\\' | LC_ALL=C tr '[:upper:]' '[:lower:]')"
        norm="${norm%\\}"
    fi
    if command -v sha256sum >/dev/null 2>&1; then
        hash="$(printf '%s' "$norm" | sha256sum | cut -c1-8)"
    else
        hash="$(printf '%s' "$norm" | shasum -a 256 | cut -c1-8)"
    fi
    leaf="${norm##*[\\/]}"
    leaf="$(printf '%s' "$leaf" | tr '[:upper:]' '[:lower:]' | sed -E 's/[^a-z0-9-]+/-/g; s/^-+//; s/-+$//' | cut -c1-24 | sed -E 's/-+$//')"
    [ -n "$leaf" ] || leaf=root
    printf '%s-%s' "$leaf" "$hash"
}

# A fresh sandbox name: <agent>-<key>-<4 random chars>, so several windows can share a folder.
_agent_sandbox_new_name() {
    # Bounded read: with SIGPIPE ignored, `tr </dev/urandom | head` never ends (BSD tr).
    printf '%s-%s-%s' "$1" "$2" "$(head -c 512 /dev/urandom | LC_ALL=C tr -dc 'a-z0-9' | head -c 4)"
}

# The agent a sandbox runs, from its name; fails if the sandbox isn't one of ours. Every id in the
# table is tried, longest first, so an id that starts another one can't take its sandboxes.
# Sandboxes from the wrappers before the rename were claude-<leaf>-<hash>[-<rand>]: the same
# shape, so a leftover one is claude's too. (Names without the random part come from older
# versions still.)
_agent_sandbox_agent_of() {
    local id
    for id in $(_agent_sandbox_agent_ids | tr ' ' '\n' | awk '{ print length, $0 }' | sort -rn | cut -d' ' -f2); do
        printf '%s' "$1" | grep -Eq "^$id-.+-[0-9a-f]{8}(-[a-z0-9]{4})?\$" || continue
        printf '%s' "$id"
        return 0
    done
    return 1
}

# The history store folder a sandbox saves to, history/<agent>/<key>; fails if the sandbox isn't
# one of ours.
_agent_sandbox_store_of() {
    local id key
    id="$(_agent_sandbox_agent_of "$1")" || return 1
    key="$(printf '%s' "${1#"$id"-}" | sed -E 's/^(.+-[0-9a-f]{8})(-[a-z0-9]{4})?$/\1/')"
    printf '%s/%s/%s' "$(_agent_sandbox_store_root)" "$id" "$key"
}

# Where a new sandbox gets this repo's sandbox/ folder, with the project's history in history/.
# sandbox/setup.sh finds everything relative to itself, so this is the one path both sides share.
_AGENT_SANDBOX_STAGE=/tmp/agent-sandbox

# One user setting for sandbox/setup.sh: "NAME-" if the variable isn't set, else "NAME=<value>"
# (so "set but empty" survives as "NAME="). Unexported shell variables count. eval, not ${!name},
# which zsh lacks; the names come from the agent table.
_agent_sandbox_setting() {
    if eval "[ -n \"\${$1+x}\" ]"; then eval "printf '%s=%s' \"\$1\" \"\${$1}\""; else printf '%s-' "$1"; fi
}

# Prepare a new sandbox: copy in sandbox/ and the project's history, then run setup once with
# the agent's settings. Fails, having said why, if any step did; the agent shouldn't start in a
# half-prepared sandbox.
_agent_sandbox_prepare() {
    local name="$1" id store row v out
    id="$(_agent_sandbox_agent_of "$name")"
    store="$(_agent_sandbox_store_of "$name")"
    mkdir -p "$store"
    # sandbox/ first: copied to a path that doesn't exist yet, it lands as the folder itself.
    if ! sbx cp "$(_agent_sandbox_hostpath "$_AGENT_SANDBOX_DIR/sandbox")" "$name:$_AGENT_SANDBOX_STAGE" >/dev/null 2>&1 ||
       ! sbx cp "$(_agent_sandbox_hostpath "$store")" "$name:$_AGENT_SANDBOX_STAGE/history" >/dev/null 2>&1; then
        _agent_sandbox_fail "Couldn't copy setup files and history into $name, so $id wasn't started. Run it again to retry."
        return 1
    fi
    row="$(_agent_sandbox_agent "$id")"
    if [ "$(printf '%s' "$row" | cut -f3)" = copy ] && ! _agent_sandbox_copy_skills "$name"; then
        _agent_sandbox_fail "Couldn't copy the host's skills into $name, so $id wasn't started. Run it again to retry; to see why, run: sbx skills ls"
        return 1
    fi
    local settings=()
    # Split by $(...), not a bare ${...}, which zsh doesn't split.
    # shellcheck disable=SC2046
    for v in $(printf '%s' "${row##*$'\t'}"); do settings+=("$(_agent_sandbox_setting "$v")"); done
    if [ "$id" = opencode ] && v="$(_agent_sandbox_secrets "$name")"; then settings+=("SBX_SECRETS=$v"); fi
    # The project's path on the host, so setup can name its folder of host Claude sessions.
    settings+=("HOST_DIR=$(_agent_sandbox_here)")
    _agent_sandbox_subscription_in "$name" "$id"
    # setup.sh reports progress on stderr; its stdout is for requests to the wrapper. fd 3 carries
    # that around the relay, with setup's exit status as its last line.
    local said rc raw
    raw="$(mktemp)" || return 1
    said="$({
        { sbx exec "$name" bash "$_AGENT_SANDBOX_STAGE/setup.sh" --agent "$id" ${settings[@]+"${settings[@]}"}; echo "exit-status $?"; } \
            2>&1 >&3 | _agent_sandbox_relay "$raw"
    } 3>&1)"
    rc="${said##*exit-status }"
    said="${said%exit-status *}"
    _agent_sandbox_setup_said "$name" "${said%$'\n'}"
    out="$(cat "$raw")"
    rm -f "$raw"
    if [ "$rc" -ne 0 ]; then
        _agent_sandbox_fail "Setting up $name failed, so $id wasn't started. Run it again to retry."
        _agent_sandbox_why "$out"
        return 1
    fi
}

# For an agent whose kit doesn't mount sbx's skills store: copy the store into the staging
# skills/, from where sandbox/setup.sh puts it in the agent's own skills folder. The store is the
# STORE column of `sbx skills ls` (docs/sbx-cli.md): each row is a skill name, which has no spaces,
# then the store path, which can. No skills installed means nothing to copy. Fails if sbx
# couldn't list the skills or the copy failed.
_agent_sandbox_copy_skills() {
    local list store
    list="$(sbx skills ls </dev/null 2>/dev/null)" || return 1
    store="$(printf '%s\n' "$list" | tr -d '\r' | awk '
        $1 == "SKILL" && $2 == "STORE" { on = 1; next }
        on && NF >= 2 { sub(/^[ \t]*[^ \t]+[ \t]+/, ""); sub(/[ \t]+$/, ""); print; exit }')"
    [ -n "$store" ] || return 0
    sbx cp "$store" "$1:$_AGENT_SANDBOX_STAGE/skills" >/dev/null 2>&1
}

# The host's sbx secrets that reach sandbox $1, for OpenCode's setup to tell which providers have a
# real key: the global rows of `sbx secret ls` and those scoped to $1 (docs/sbx-cli.md), as
# "<name>[:oauth],...", :oauth for "(oauth configured)". Fails if sbx couldn't list them.
_agent_sandbox_secrets() {
    local list
    list="$(sbx secret ls </dev/null 2>/dev/null)" || return 1
    printf '%s\n' "$list" | tr -d '\r' | awk -v box="$1" '
        $1 == "SCOPE" && $3 == "NAME" { on = 1; next }
        on && NF >= 4 && ($1 == "(global)" || $1 == box) {
            name = $3; sub(/^[ \t]*[^ \t]+[ \t]+[^ \t]+[ \t]+[^ \t]+[ \t]+/, "")
            if ($0 ~ /^\(oauth configured\)/) name = name ":oauth"
            if (!(name in seen)) { seen[name] = 1; out = out (n++ ? "," : "") name }
        }
        END { printf "%s", out }'
}

# What sandbox/setup.sh printed on stdout while preparing sandbox $1: claude-login-needed asks for
# the login warning, which only the wrapper can give (it knows the sandbox's name), and
# agent-updated sets agent_updated, the caller's. Anything else is passed on.
_agent_sandbox_setup_said() {
    local line
    [ -n "$2" ] || return 0
    while IFS= read -r line; do
        case "$line" in
            claude-login-needed)
                _agent_sandbox_warn "Claude isn't logged in in $1, so OpenCode's claude-agent models won't work until it is; OpenCode starts anyway. To log in, run this in a new terminal and finish in the browser: opencode-claude-login (or: sbx exec -it $1 claude auth login)" ;;
            agent-updated) agent_updated=1 ;;
            *) printf '%s\n' "$line" ;;
        esac
    done <<EOF
$2
EOF
}

# ---- Claude subscription (OpenCode) -------------------------------------------------------
# With AGENT_SANDBOX_OPENCODE_CLAUDE_SUBSCRIPTION=1, OpenCode runs on the user's Claude
# subscription through its claude-agent provider, which runs claude inside the sandbox. Its
# login and a cached claude binary for the sandbox live in a per-user folder beside the history
# store, never in it: prepare copies them in, close keeps what the sandbox's save step wrote. The
# host's own Claude login is never copied in.
_agent_sandbox_subscription_dir() { printf '%s/agent-sandbox/claude-subscription' "$(_agent_sandbox_data_home)"; }

_agent_sandbox_subscription_on() { [ "$1" = opencode ] && [ "${AGENT_SANDBOX_OPENCODE_CLAUDE_SUBSCRIPTION:-}" = 1 ]; }

# Copy the saved login and claude into new sandbox $1 running agent $2, if there are any. A failed
# copy only warns: setup then installs claude and asks for a login.
_agent_sandbox_subscription_in() {
    local dir
    _agent_sandbox_subscription_on "$2" || return 0
    dir="$(_agent_sandbox_subscription_dir)"
    [ -d "$dir" ] && [ -n "$(ls -A "$dir" 2>/dev/null)" ] || return 0
    sbx cp "$(_agent_sandbox_hostpath "$dir")" "$1:$_AGENT_SANDBOX_STAGE/claude-subscription" >/dev/null 2>&1 ||
        _agent_sandbox_warn "Couldn't copy the saved Claude login into $1; starting anyway, and OpenCode's claude-agent may need a new login (the next start retries)."
}

# When the access token in Claude credentials file $1 expires (0 if unknown), which says which of
# two saved logins is newer: a refresh moves expiresAt forward but leaves refreshTokenExpiresAt
# where login set it (docs/sbx-cli.md), and rotates the refresh token, so the older file's no
# longer works. grep, not jq, which isn't on stock macOS or Git Bash.
_agent_sandbox_expires_at() {
    local t
    t="$(grep -o '"expiresAt"[[:space:]]*:[[:space:]]*[0-9]*' "$1" 2>/dev/null | head -n 1 | grep -o '[0-9]*$')"
    printf '%s' "${t:-0}"
}

# Keep what sandbox $1's save step wrote to claude-subscription-out/: its claude, and its login
# unless the one kept already expires later (another window may have saved a newer one).
_agent_sandbox_subscription_out() {
    local id dir tmp keep
    id="$(_agent_sandbox_agent_of "$1")" || return 0
    _agent_sandbox_subscription_on "$id" || return 0
    dir="$(_agent_sandbox_subscription_dir)"
    tmp="$(mktemp -d)" || return 0
    keep="$tmp/keep"
    if sbx cp "$1:$_AGENT_SANDBOX_STAGE/claude-subscription-out" "$(_agent_sandbox_hostpath "$tmp")/keep" >/dev/null 2>&1 && [ -d "$keep" ] &&
       mkdir -p "$dir" &&
       { [ ! -f "$keep/claude" ] || { cp "$keep/claude" "$dir/claude.tmp" && mv -f "$dir/claude.tmp" "$dir/claude"; }; } &&
       { [ ! -f "$keep/.credentials.json" ] ||
         { [ -f "$dir/.credentials.json" ] &&
           [ "$(_agent_sandbox_expires_at "$keep/.credentials.json")" -le "$(_agent_sandbox_expires_at "$dir/.credentials.json")" ]; } ||
         { cp "$keep/.credentials.json" "$dir/.credentials.tmp" && mv -f "$dir/.credentials.tmp" "$dir/.credentials.json"; }; }; then
        :
    else
        _agent_sandbox_warn "Couldn't keep the Claude login from $1, so the next OpenCode sandbox may ask for a new one (sbx exec -it <sandbox> claude auth login)."
    fi
    rm -rf "$tmp"
}

# The running OpenCode sandboxes, one per line, for command $1; fails, saying why, with none.
_agent_sandbox_opencode_boxes() {
    local list boxes box
    if ! list="$(sbx ls 2>&1 </dev/null)"; then
        _agent_sandbox_fail "Couldn't list the sandboxes; to see why, run: sbx ls"
        _agent_sandbox_why "$list"
        return 1
    fi
    # The table as the sweep reads it.
    boxes="$(printf '%s\n' "$list" | tr -d '\r' | awk '$3 == "running" || $4 == "running" { print $1 }' | while read -r box; do
        [ "$(_agent_sandbox_agent_of "$box")" != opencode ] || printf '%s\n' "$box"
    done)"
    if [ -z "$boxes" ]; then
        _agent_sandbox_fail "No OpenCode session is running. Start opencode in a project and leave it open, then run $1 in a new terminal."
        return 1
    fi
    printf '%s\n' "$boxes"
}

# What opencode-claude-login runs: log Claude in, in the running OpenCode sandbox: $1 if given, else
# the only one, else this folder's only one.
_agent_sandbox_claude_login() {
    if _agent_sandbox_reload_if_changed; then _agent_sandbox_claude_login "$@"; return; fi
    local boxes here box=""
    case "${1-}" in -*) set -- "$1" extra ;; esac   # a flag isn't a sandbox name
    if [ $# -gt 1 ]; then
        _agent_sandbox_fail "opencode-claude-login takes at most a sandbox name. Run: opencode-claude-login [sandbox]"
        return 2
    fi
    if ! command -v sbx >/dev/null 2>&1; then
        _agent_sandbox_fail "'sbx' not found. See https://docs.docker.com/ai/sandboxes/install/"
        return 127
    fi
    _agent_sandbox_log_open "opencode-claude-login${1:+ $1}"
    boxes="$(_agent_sandbox_opencode_boxes opencode-claude-login)" || return 1
    if [ -n "${1-}" ]; then
        box="$(printf '%s\n' "$boxes" | grep -Fx -- "$1")"
    else
        box="$boxes"
        if [ "$(printf '%s\n' "$box" | wc -l)" -gt 1 ]; then
            here="opencode-$(_agent_sandbox_project_key "$(_agent_sandbox_here)")-"
            box="$(printf '%s\n' "$boxes" | awk -v p="$here" 'index($0, p) == 1')"
            [ "$(printf '%s\n' "$box" | wc -l)" -eq 1 ] || box=""
        fi
    fi
    if [ -z "$box" ]; then
        if [ -n "${1-}" ]; then _agent_sandbox_fail "$1 isn't a running OpenCode sandbox. Run opencode-claude-login with one of these:"
        else _agent_sandbox_fail "Several OpenCode sessions are running. Run opencode-claude-login with one of these:"; fi
        printf '%s\n' "$boxes" | sed 's/^/    /' >&2
        return 1
    fi
    _agent_sandbox_say "Logging in to Claude in $box; finish in your browser"
    if ! sbx exec -it "$box" claude auth login; then
        _agent_sandbox_fail "The Claude login in $box didn't finish. If OpenCode is still starting, wait until it's open, then run opencode-claude-login again."
        return 1
    fi
    _agent_sandbox_say "Claude is logged in. Exit OpenCode normally when you're done, which saves the login for later sandboxes"
}

# ---- Sharing an OpenCode sandbox ------------------------------------------------------------
# opencode-remote-control publishes OpenCode's server, through the relay sandbox/share.sh runs, on
# one of this machine's addresses, so its web app opens on another device. The server's password
# protects it, and is never printed or logged.
_AGENT_SANDBOX_SHARE_PORT=49380   # the relay's (sandbox/share.sh)

# This machine's IPv4 addresses, one per line with the interface: "192.168.1.5 eth0". First the one
# on the default route, marked "default", if it's a private address: never a public one by itself.
_agent_sandbox_addresses() {
    local list main=""
    if _agent_sandbox_is_windows; then
        # shellcheck disable=SC2016  # PowerShell's variables
        list="$(powershell.exe -NoProfile -Command 'Get-NetIPAddress -AddressFamily IPv4 | Where-Object { $_.IPAddress -notlike "127.*" -and $_.IPAddress -notlike "169.254.*" } | ForEach-Object { "$($_.IPAddress) $($_.InterfaceAlias)" }' 2>/dev/null </dev/null | tr -d '\r')"
        # shellcheck disable=SC2016
        main="$(powershell.exe -NoProfile -Command '$r = Get-NetRoute -DestinationPrefix 0.0.0.0/0 | Sort-Object { $_.RouteMetric + $_.InterfaceMetric } | Select-Object -First 1; (Get-NetIPAddress -InterfaceIndex $r.InterfaceIndex -AddressFamily IPv4 | Select-Object -First 1).IPAddress' 2>/dev/null </dev/null | tr -d '\r')"
    elif command -v ip >/dev/null 2>&1; then
        list="$(ip -4 -o addr show up scope global 2>/dev/null | awk '{ sub(/\/.*/, "", $4); print $4, $2 }')"
        main="$(ip -4 route get 1.1.1.1 2>/dev/null | sed -n 's/.* src \([0-9.]*\).*/\1/p')"
    else   # macOS
        list="$(ifconfig 2>/dev/null | awk '/^[^ \t]/ { sub(/:.*/, "", $1); dev = $1 } $1 == "inet" && $2 !~ /^(127|169\.254)\./ { print $2, dev }')"
        main="$(route -n get default 2>/dev/null | awk '$1 == "interface:" { print $2 }')"
        main="$(printf '%s\n' "$list" | awk -v d="$main" '$2 == d { print $1; exit }')"
    fi
    printf '%s\n' "$main" | grep -Eq '^(10|192\.168|172\.(1[6-9]|2[0-9]|3[01]))\.' || main=""
    printf '%s\n' "$list" | awk -v m="$main" 'NF && $1 == m && !n++ { print $0, "(default)" }'
    printf '%s\n' "$list" | awk -v m="$main" 'NF && $1 != m'
}

# What answers at http://$1:$2/api/info: "free" when nothing listens there, else the HTTP status
# (000: something that isn't HTTP). OpenCode without its password answers 401.
_agent_sandbox_http_status() {
    local code rc
    code="$(curl -s -o /dev/null --noproxy '*' -m 3 -w '%{http_code}' "http://$1:$2/api/info" 2>/dev/null)"
    rc=$?
    if [ "$rc" -eq 7 ]; then printf free; else printf '%s' "${code:-000}"; fi
}

_agent_sandbox_can_ask() { [ -t 0 ] && [ -t 2 ]; }

# Ask which of the lines $2 is meant, by number. Enter takes the first if $3 is 1. With $4, anything
# else typed is the answer as it is. The line goes in _AGENT_SANDBOX_CHOICE; fails at end of input.
_agent_sandbox_choose() {
    local reply count
    _AGENT_SANDBOX_CHOICE=""
    count="$(printf '%s\n' "$2" | grep -c .)"
    _agent_sandbox_message 35 '?' "$1"
    printf '%s\n' "$2" | awk 'NF { printf "    %d) %s\n", ++n, $0 }' >&2
    while :; do
        printf '    Number%s%s: ' "${4:+, or another IP address}" "$([ "$3" != 1 ] || printf ' [1]')" >&2
        IFS= read -r reply || { printf '\n' >&2; return 1; }
        [ -n "$reply" ] || [ "$3" != 1 ] || reply=1
        case "$reply" in
            "") ;;
            *[!0-9]*) [ -z "${4-}" ] || { _AGENT_SANDBOX_CHOICE="$reply"; return 0; } ;;
            *) if [ "${#reply}" -lt 4 ] && [ "$reply" -ge 1 ] && [ "$reply" -le "$count" ]; then
                   _AGENT_SANDBOX_CHOICE="$(printf '%s\n' "$2" | grep . | sed -n "${reply}p")"
                   return 0
               fi ;;
        esac
    done
}

_agent_sandbox_is_ipv4() {
    printf '%s\n' "$1" | awk -F. 'NF != 4 { exit 1 } { for (i = 1; i <= 4; i++) if ($i !~ /^[0-9]+$/ || length($i) > 3 || $i > 255) exit 1 }'
}

# Where sandbox $1 is shared, one "<address> <port>" per line.
_agent_sandbox_shares() {
    sbx port ls "$1" 2>/dev/null </dev/null | tr -d '\r' | awk -v p="$_AGENT_SANDBOX_SHARE_PORT" '$3 == p { print $1, $2 }'
}

# Stop sharing sandbox $1 at each of the lines $2.
_agent_sandbox_unshare() {
    local at out rc=0
    while read -r at; do
        [ -n "$at" ] || continue
        if ! out="$(sbx port unpublish "$1" "${at% *}:${at#* }:$_AGENT_SANDBOX_SHARE_PORT" 2>&1 </dev/null)"; then
            _agent_sandbox_fail "Couldn't stop sharing $1 at ${at% *}:${at#* }. To retry: sbx port unpublish $1 ${at% *}:${at#* }:$_AGENT_SANDBOX_SHARE_PORT"
            _agent_sandbox_why "$out"
            rc=1
        fi
    done <<< "$2"
    return "$rc"
}

# What opencode-remote-control runs: share a running OpenCode sandbox, or with --stop, stop.
_agent_sandbox_remote_control() {
    if _agent_sandbox_reload_if_changed; then _agent_sandbox_remote_control "$@"; return; fi
    local usage="Run: opencode-remote-control [sandbox] [--address <ip>], or opencode-remote-control [sandbox] --stop"
    local only="" address="" stop="" boxes box="" here list shares at="" port="" out rc n new="" tty=""
    while [ $# -gt 0 ]; do
        case "$1" in
            --stop) stop=1 ;;
            --address)
                if ! _agent_sandbox_is_ipv4 "${2-}"; then
                    _agent_sandbox_fail "--address takes an IPv4 address of this machine. $usage"
                    return 2
                fi
                address="$2"
                shift ;;
            -*) _agent_sandbox_fail "Unknown option $1. $usage"; return 2 ;;
            *)
                if [ -n "$only" ] || [ -z "$1" ]; then _agent_sandbox_fail "opencode-remote-control takes one sandbox. $usage"; return 2; fi
                only="$1" ;;
        esac
        shift
    done
    if [ -n "$stop" ] && [ -n "$address" ]; then _agent_sandbox_fail "--stop takes no --address. $usage"; return 2; fi
    for n in sbx curl; do
        command -v "$n" >/dev/null 2>&1 && continue
        _agent_sandbox_fail "'$n' not found; opencode-remote-control needs it"
        return 127
    done
    _agent_sandbox_log_open "opencode-remote-control${only:+ $only}${address:+ --address $address}${stop:+ --stop}"
    boxes="$(_agent_sandbox_opencode_boxes opencode-remote-control)" || return 1

    if [ -n "$only" ]; then
        box="$(printf '%s\n' "$boxes" | grep -Fx -- "$only")"
    elif [ "$(printf '%s\n' "$boxes" | wc -l)" -eq 1 ]; then
        box="$boxes"
    elif _agent_sandbox_can_ask; then
        # This folder's first, so Enter takes one of them.
        here="opencode-$(_agent_sandbox_project_key "$(_agent_sandbox_here)")-"
        list="$(printf '%s\n' "$boxes" | awk -v p="$here" 'index($0, p) == 1 { print $0, "(this folder)" }')"
        n=0
        [ -z "$list" ] || n=1
        list="$list
$(printf '%s\n' "$boxes" | awk -v p="$here" 'index($0, p) != 1')"
        _agent_sandbox_choose "Which OpenCode session?" "$list" "$n" || return 1
        box="${_AGENT_SANDBOX_CHOICE%% *}"
    fi
    if [ -z "$box" ]; then
        if [ -n "$only" ]; then _agent_sandbox_fail "$only isn't a running OpenCode sandbox. Run opencode-remote-control with one of these:"
        else _agent_sandbox_fail "Several OpenCode sessions are running. Run opencode-remote-control with one of these:"; fi
        printf '%s\n' "$boxes" | sed 's/^/    /' >&2
        return 1
    fi

    shares="$(_agent_sandbox_shares "$box")"
    if [ -n "$stop" ]; then
        if [ -z "$shares" ]; then _agent_sandbox_say "$box isn't shared"; return 0; fi
        _agent_sandbox_unshare "$box" "$shares" || return 1
        sbx exec "$box" bash "$_AGENT_SANDBOX_STAGE/share.sh" stop >/dev/null 2>&1 </dev/null
        _agent_sandbox_say "Stopped sharing $box; OpenCode keeps running"
        return 0
    fi

    # Shared already: the same address and port again, unless another address is asked for.
    if [ -n "$shares" ]; then
        at="$(printf '%s\n' "$shares" | awk -v a="$address" 'a == "" || $1 == a { print; exit }')"
        if [ -n "$at" ]; then address="${at% *}" port="${at#* }"; fi
    fi
    if [ -z "$address" ]; then
        list="$(_agent_sandbox_addresses)"
        if ! _agent_sandbox_can_ask; then
            _agent_sandbox_fail "Which of this machine's addresses should the other device use? Run opencode-remote-control with --address and one of these:"
            printf '%s\n' "$list" | sed 's/^/    /' >&2
            return 1
        fi
        n=0
        case "$list" in *"(default)"*) n=1 ;; esac
        while :; do
            _agent_sandbox_choose "Which of this machine's addresses should the other device use?" "$list" "$n" other || return 1
            address="${_AGENT_SANDBOX_CHOICE%% *}"
            _agent_sandbox_is_ipv4 "$address" && break
            _agent_sandbox_warn "$address isn't an IPv4 address"
        done
    fi

    out="$(sbx exec "$box" bash "$_AGENT_SANDBOX_STAGE/share.sh" start 2>&1 </dev/null)"
    rc=$?
    if [ "$rc" -ne 0 ]; then
        case "$rc" in
            3) _agent_sandbox_fail "OpenCode is still starting in $box. Wait until it's open, then run opencode-remote-control again." ;;
            127) _agent_sandbox_fail "$box was started by an older Agent-Sandbox, which can't share it. Exit OpenCode, run opencode -c to carry on in a new sandbox, then run opencode-remote-control again." ;;
            *) _agent_sandbox_fail "Couldn't make OpenCode's server in $box reachable. To retry, run opencode-remote-control again." ;;
        esac
        _agent_sandbox_why "$out"
        return 1
    fi

    if [ -z "$port" ]; then
        # sbx says "Published" even for a port another program has, so look first.
        for n in 4096 4097 4098 4099 4100 4101 4102 4103 4104 4105; do
            [ "$(_agent_sandbox_http_status "$address" "$n")" = free ] || continue
            port="$n"
            break
        done
        if [ -z "$port" ]; then
            _agent_sandbox_fail "Ports 4096 to 4105 are all in use on $address. Stop sharing another sandbox, or close what uses them, then run opencode-remote-control again."
            return 1
        fi
        if ! out="$(sbx port publish "$box" "$address:$port:$_AGENT_SANDBOX_SHARE_PORT" 2>&1 </dev/null)"; then
            _agent_sandbox_fail "Couldn't share $box at $address:$port"
            _agent_sandbox_why "$out"
            return 1
        fi
        _agent_sandbox_output "$out"
        new=1
        # Asked for another address: the earlier ones stop once this one is there.
        [ -z "$shares" ] || _agent_sandbox_unshare "$box" "$shares"
    fi
    for n in 1 2 3 4 5; do
        out="$(_agent_sandbox_http_status "$address" "$port")"
        [ "$out" != 401 ] || break
        sleep 1
    done
    if [ "$out" != 401 ]; then
        _agent_sandbox_fail "OpenCode doesn't answer at http://$address:$port (got: $out), so $box isn't shared. To retry, run opencode-remote-control again."
        _agent_sandbox_unshare "$box" "$address $port"
        return 1
    fi

    _agent_sandbox_say "Sharing $box at http://$address:$port. It's plain HTTP, so use it only on a network you trust"
    _agent_sandbox_say "Open the link in the other device's browser. The QR code is for the OpenCode app (https://opencode.ai/mobile); a camera can't open it"
    if _agent_sandbox_can_ask; then tty=-it; fi
    # Straight to the screen: the link signs a device in, so it stays out of the log.
    if ! sbx exec ${tty:+"$tty"} "$box" opencode pair --url "http://$address:$port"; then
        _agent_sandbox_fail "OpenCode couldn't make a link for the other device. To retry, run opencode-remote-control again."
        [ -z "$new" ] || _agent_sandbox_unshare "$box" "$address $port"
        return 1
    fi
    _agent_sandbox_say "If the other device can't connect, allow TCP port $port in this machine's firewall: https://github.com/mookeyj79/Agent-Sandbox/blob/main/docs/opencode.md#firewall"
    _agent_sandbox_say "From a terminal: OPENCODE_PASSWORD=<password> opencode --server http://$address:$port (the password: sbx exec $box opencode service get password)"
    _agent_sandbox_say "To stop: opencode-remote-control $box --stop. Closing OpenCode stops it too"
}

# Save a sandbox's history into the store for its project: the agent's save step writes it to the
# staging out/ (sandbox/setup.sh --save), which is then merged into the store. Fails if the save
# step or the copy did.
_agent_sandbox_save_history() {
    local sandbox="$1" id store tmp out failed=0
    id="$(_agent_sandbox_agent_of "$sandbox")" || return 1
    store="$(_agent_sandbox_store_of "$sandbox")"
    out="$(sbx exec "$sandbox" bash "$_AGENT_SANDBOX_STAGE/setup.sh" --agent "$id" --save </dev/null 2>&1)" || failed=1
    _agent_sandbox_output "$out"
    [ "$failed" = 0 ] || return 1
    tmp="$(mktemp -d)" || return 1
    if sbx cp "$sandbox:$_AGENT_SANDBOX_STAGE/out" "$(_agent_sandbox_hostpath "$tmp")/out" >/dev/null 2>&1 && [ -d "$tmp/out" ]; then
        mkdir -p "$store" && cp -R "$tmp/out/." "$store/" || failed=1
    else
        failed=1
    fi
    rm -rf "$tmp"
    return "$failed"
}

# Close a sandbox: save its history, then delete it. If the save fails the sandbox is kept,
# stopped, so the next run's sweep retries it; nothing is lost.
_agent_sandbox_close() {
    if _agent_sandbox_save_history "$1"; then
        _agent_sandbox_subscription_out "$1"
        sbx rm --force "$1" >/dev/null 2>&1
    else
        sbx stop "$1" >/dev/null 2>&1
        _agent_sandbox_warn "Couldn't save history from $1, so the sandbox was kept. The next launch will retry. To give up on it and delete it: sbx rm --force $1"
        return 1
    fi
}

# Close sandbox $1 as its agent ends, on one line: "Saving history...done."
_agent_sandbox_finish() {
    if [ -t 2 ] && [ "${AGENT_SANDBOX_DEBUG-}" != 1 ]; then
        _agent_sandbox_mark 32 '*'
        printf 'Saving history...' >&2
        _AGENT_SANDBOX_LINE=1
    fi
    _agent_sandbox_close "$1" || return   # it said why
    _agent_sandbox_say "Saving history...done."
}

# Sweep: close sandboxes left behind (window closed, crash).
# Only *stopped* ones are touched; a running one may belong to another open window.
# Also removes a template build's prep sandbox that outlived its build (a crash or reboot): one
# whose agent's build lock is gone, or over an hour old, as the build itself counts it.
_agent_sandbox_sweep() {
    local name list lock
    # `sbx ls` prints a table: SANDBOX AGENT STATUS PORTS WORKSPACE CREATED, where STATUS may
    # carry a dot first ("● running"). Name and status never contain spaces; the workspace can,
    # but it comes later. So the status is the 3rd or 4th word. (No --json here: that needs jq,
    # which isn't on stock macOS or Git Bash.)
    list=$(sbx ls 2>/dev/null)
    printf '%s\n' "$list" | awk '$3 == "stopped" || $4 == "stopped" { print $1 }' | while read -r name; do
        _agent_sandbox_agent_of "$name" >/dev/null || continue
        _agent_sandbox_say "Cleaning up leftover sandbox $name"
        _agent_sandbox_close "$name" || :   # kept and reported; retried next run
    done
    printf '%s\n' "$list" | awk '$1 ~ /^agent-sandbox-template-./ { print $1 }' | while read -r name; do
        lock="$(_agent_sandbox_template_dir)/${name#agent-sandbox-template-}.lock"
        [ -f "$lock" ] && [ -z "$(find "$lock" -mmin +60 2>/dev/null)" ] && continue
        _agent_sandbox_detail "Removing leftover template build sandbox $name"
        sbx rm --force "$name" >/dev/null 2>&1 || :
    done
}

# Run a command with a time limit in seconds, killing it if it overruns. Exit status is the
# command's (or the signal's, if killed). Portable: stock macOS has no `timeout`. A subshell, as
# your interactive shell would announce each background job on screen ("[4] 20839").
_agent_sandbox_with_limit() (
    local secs="$1" pid watcher rc
    shift
    "$@" &
    pid=$!
    # The watcher takes its sleep down with it, so nothing lingers once the command is done.
    # shellcheck disable=SC2016  # $s expands in the subshell, when the trap runs
    (
        trap 'kill "$s" 2>/dev/null; exit 0' TERM
        sleep "$secs" & s=$!
        wait "$s" && kill "$pid"
    ) >/dev/null 2>&1 &
    watcher=$!
    wait "$pid"
    rc=$?
    kill "$watcher" 2>/dev/null
    wait "$watcher" 2>/dev/null
    exit "$rc"
)

# Self-update: fast-forward the clone to its remote's default branch, at most once a day, when
# it's on that branch with no local changes or commits (untracked files don't count). With local
# changes or commits it says how to update by hand; on another branch, or outside a clone with an
# origin/HEAD, it does nothing. A failed or stuck fetch warns, and this run keeps its version.
# Returns 0 only when the clone moved.
#   $1  the clone
#   $2  "now" checks even when it already did today
# Sets _AGENT_SANDBOX_UPDATE_FAILED to 1 when it couldn't check or take an update, else to nothing.
# State in $HOME: .agent-sandbox-updated (time of the last check). AGENT_SANDBOX_NO_UPDATE=1
# turns it off.
_agent_sandbox_self_update() {
    local dir="$1" stamp="$HOME/.agent-sandbox-updated" limit="${_AGENT_SANDBOX_UPDATE_TIMEOUT:-15}"
    local top upstream branch old new n
    _AGENT_SANDBOX_UPDATE_FAILED=""
    [ "${AGENT_SANDBOX_NO_UPDATE-}" = 1 ] && return 1
    [ "${2-}" != now ] && [ -n "$(find "$stamp" -mmin -1440 2>/dev/null)" ] && return 1
    # The clone itself, not some repo that happens to hold the folder.
    top=$(git -C "$dir" rev-parse --show-toplevel 2>/dev/null) || return 1
    [ "$(cd "$top" && pwd -P)" = "$(cd "$dir" && pwd -P)" ] || return 1
    # The remote's default branch, as `git clone` recorded it.
    upstream=$(git -C "$dir" symbolic-ref --quiet --short refs/remotes/origin/HEAD 2>/dev/null) || return 1
    branch=$(git -C "$dir" symbolic-ref --quiet --short HEAD 2>/dev/null) || return 1
    [ "$branch" = "${upstream#origin/}" ] || return 1

    # Before the fetch, so a network that's down costs one timeout a day, not one a run.
    date > "$stamp"
    _agent_sandbox_log_open self-update
    if ! _agent_sandbox_with_limit "$limit" env GIT_TERMINAL_PROMPT=0 \
            git -C "$dir" fetch --quiet origin </dev/null >/dev/null 2>&1; then
        _AGENT_SANDBOX_UPDATE_FAILED=1
        _agent_sandbox_warn "Couldn't check for updates to $dir (git fetch failed or took over ${limit}s), so this run keeps the version you have; it checks again tomorrow. To update now: git -C '$dir' pull --ff-only"
        return 1
    fi
    n=$(git -C "$dir" rev-list --count "HEAD..$upstream" 2>/dev/null) || return 1
    [ "$n" -gt 0 ] || return 1
    if [ "$(git -C "$dir" rev-list --count "$upstream..HEAD")" -gt 0 ] ||
        ! git -C "$dir" diff --quiet HEAD -- 2>/dev/null; then
        _AGENT_SANDBOX_UPDATE_FAILED=1
        _agent_sandbox_warn "Updates available, but $dir has local changes or commits, so it was left as it is. To update when ready: git -C '$dir' pull"
        return 1
    fi
    old=$(git -C "$dir" rev-parse --short HEAD)
    if ! git -C "$dir" merge --ff-only --quiet "$upstream" </dev/null >/dev/null 2>&1; then
        _AGENT_SANDBOX_UPDATE_FAILED=1
        _agent_sandbox_warn "Updates available, but couldn't fast-forward $dir, so it was left as it is. To update by hand: git -C '$dir' pull --ff-only"
        return 1
    fi
    new=$(git -C "$dir" rev-parse --short HEAD)
    [ "$n" -eq 1 ] && n="1 commit" || n="$n commits"
    _agent_sandbox_say "Updated Agent-Sandbox $old -> $new ($n)"
}

# What the update module that install.sh writes for Nowhere's update-system runs: self-update this
# clone now. Its status is the module's answer: 0 updated, 100 nothing to update, 1 failed.
_agent_sandbox_update_module() {
    if _agent_sandbox_self_update "$_AGENT_SANDBOX_DIR" now; then return 0; fi
    [ -z "$_AGENT_SANDBOX_UPDATE_FAILED" ] || return 1
    return 100
}

# Self-update this clone, and when the wrapper on disk isn't the one this shell loaded, load it.
# Returns 0 when it did: the caller then reruns itself, so the whole command runs on the new
# version. Going on with the old functions would copy the new sandbox/ into sandboxes the old
# wrapper prepares.
_agent_sandbox_reload_if_changed() {
    local now
    _agent_sandbox_self_update "$_AGENT_SANDBOX_DIR"
    now="$(cksum 2>/dev/null < "$_AGENT_SANDBOX_DIR/agent-sandbox.sh")"
    if [ -z "$now" ] || [ "$now" = "$_AGENT_SANDBOX_LOADED" ]; then return 1; fi
    _AGENT_SANDBOX_LOADED="$now"   # first, so a file that can't be loaded isn't tried forever
    # shellcheck source=/dev/null  # this file: following it would lint it twice
    source "$_AGENT_SANDBOX_DIR/agent-sandbox.sh"
    return 0
}

# Our own skills (github.com/mookeyj79/Skills), installed whole. Reinstalled with --force once a
# day, because `sbx skills update` never installs a skill added to a repo since.
_AGENT_SANDBOX_OWN_SKILLS=mookeyj79/Skills
# Other skill repos every sandbox gets in full. Each is installed once; after that the daily
# `sbx skills update` keeps it current.
_AGENT_SANDBOX_SKILL_REPOS=(mattpocock/skills)

# Skill sync: make sure our own skills, and every repo in _AGENT_SANDBOX_SKILL_REPOS, are
# installed in sbx, and refresh installed skills at most once a day. Never stops the agent from
# starting: a failed or stuck install prints how to retry, and the next run tries again.
# The record can outlive the skills (sbx reinstalled, its state deleted): when sbx says it has
# none at all, forget the record and install them again. One skill removed by hand stays removed.
# State in $HOME: .agent-sandbox-skills-added (installed skill repos, one per line) and
# .agent-sandbox-skills-updated (time of the last refresh).
_agent_sandbox_sync_skills() {
    local added="$HOME/.agent-sandbox-skills-added" stamp="$HOME/.agent-sandbox-skills-updated"
    local own="$_AGENT_SANDBOX_OWN_SKILLS" src

    if [ -s "$added" ] && [[ "$(sbx skills ls </dev/null 2>/dev/null)" == *"No skills found in "* ]]; then
        rm -f "$added"
    fi
    if ! grep -qxF "$own" "$added" 2>/dev/null; then
        # --force: copies installed from this repo, where these skills used to live, have to be
        # replaced, or `sbx skills update` keeps looking for them here.
        _agent_sandbox_add_skill "$added" "$own" "$own" --force
        # Those copies were recorded by bare name. Forget them once they're replaced.
        if grep -qxF "$own" "$added" 2>/dev/null; then
            grep / "$added" > "$added.tmp"
            mv "$added.tmp" "$added"
        fi
    fi
    for src in "${_AGENT_SANDBOX_SKILL_REPOS[@]}"; do
        grep -qxF "$src" "$added" 2>/dev/null && continue
        _agent_sandbox_add_skill "$added" "$src" "$src"
    done

    if [ -z "$(find "$stamp" -mmin -1440 2>/dev/null)" ]; then
        date > "$stamp"
        # One after the other: both write to sbx's skills store.
        ({ sbx skills add "$own" --force --no-input; sbx skills update; } </dev/null >/dev/null 2>&1 &)
    fi
}

# One `sbx skills add`, recorded in the added file if it worked.
#   $1  added file   $2  name to record and report   $3...  arguments after `sbx skills add`
# Runs with --no-input. If the skill is already installed (say, by an earlier manual
# `sbx skills add`), sbx would ask before overwriting it; --no-input makes it fail with
# "prompts are disabled by --no-input" instead. That's the only question it asks, so the skill
# is there and counts as installed.
_agent_sandbox_add_skill() {
    local added="$1" what="$2" limit="${_AGENT_SANDBOX_SKILL_TIMEOUT:-120}" out rc
    shift 2
    out=$(_agent_sandbox_with_limit "$limit" sbx skills add "$@" --no-input </dev/null 2>&1)
    rc=$?
    if [ "$rc" -eq 0 ] || [[ "$out" == *"prompts are disabled by --no-input"* ]]; then
        echo "$what" >> "$added"
    else
        [ "$rc" -eq 143 ] && _agent_sandbox_warn "Installing skill $what took over ${limit}s, skipped."
        _agent_sandbox_warn "Couldn't install skill $what, will retry next run. To try now: sbx skills add $*"
        _agent_sandbox_why "$out"
    fi
}

# Image cleanup: sbx keeps every image it has pulled, and never deletes one, so a new sbx/claude
# image every few days adds up to tens of GB (docs/sbx-cli.md). At every start, remove each image
# no sandbox uses, running or stopped, unless it is the newest image of an agent started in the
# last $_AGENT_SANDBOX_IMAGE_DAYS days: that agent's kit (sbx/<agent>) and template
# (agent-sandbox-<agent>) stay, so its next start pulls and builds nothing. An agent not started
# for that long loses both, and its template is forgotten, so its next start goes the normal way.
# Called just after this window's sandbox is created, so the image it runs on is in use and kept.
# Starts at the same time don't get in each other's way: each start records its agent before
# creating its sandbox (_agent_sandbox_mark_started), and one cleanup runs at a time (a lock
# older than 10 minutes is from one that died); a start that finds the lock taken skips it.
# State in <data>/agent-sandbox: started/<agent> (time of the agent's last start), images.lock.
_AGENT_SANDBOX_IMAGE_DAYS=7

_agent_sandbox_mark_started() {
    local dir
    dir="$(_agent_sandbox_data_home)/agent-sandbox/started"
    mkdir -p "$dir" && : > "$dir/$1"
}

_agent_sandbox_prune_images() {
    local dir lock recent df ids id n agent
    dir="$(_agent_sandbox_data_home)/agent-sandbox"
    mkdir -p "$dir/started" || return 0
    # The lock is a file made only if it doesn't exist (noclobber), as the PowerShell wrapper's.
    lock="$dir/images.lock"
    if ! (set -C; : > "$lock") 2>/dev/null; then
        [ -n "$(find "$lock" -mmin +10 2>/dev/null)" ] || return 0
        rm -f "$lock"
        (set -C; : > "$lock") 2>/dev/null || return 0
    fi
    recent=$(find "$dir/started" -type f -mtime "-$_AGENT_SANDBOX_IMAGE_DAYS" -exec basename {} \; 2>/dev/null | tr '\n' ' ')
    df=$(sbx df --verbose </dev/null 2>/dev/null | tr -d '\r')
    if [[ "$df" == *"Images space usage"* ]]; then
        ids=$(printf '%s\n' "$df" | _agent_sandbox_unused_images "$recent")
        if [ -n "$ids" ]; then
            n=$(printf '%s\n' "$ids" | wc -l | tr -d ' ')
            _agent_sandbox_detail "Removing $n unused sandbox images"
            while IFS= read -r id; do
                sbx template rm --force --no-input "$id" </dev/null >/dev/null 2>&1 ||
                    _agent_sandbox_warn "Couldn't remove image $id. To try now: sbx template rm $id"
            done <<EOT
$ids
EOT
        fi
        # A template whose agent isn't recent was just removed, or soon will be.
        # find, not a glob: with no template yet, zsh stops at a pattern that matches nothing.
        while IFS= read -r agent; do
            agent="${agent##*/}"
            case " $recent " in *" $agent "*) ;; *) rm -f "$dir/templates/${agent:-.none}" ;; esac
        done <<EOT
$(find "$dir/templates" -type f ! -name '*.*' 2>/dev/null)
EOT
    fi
    rm -f "$lock"
}

# Image IDs to remove, one per line, from the Images table of `sbx df --verbose` on stdin:
# REPOSITORY TAG IMAGE-ID CREATED SIZE SHARED-SIZE UNIQUE-SIZE CONTAINERS. $1 holds the agents
# started recently, separated by spaces. One image can show on several rows (a tag and an
# untagged one, as sandbox-kit-assembled and the kit's sbx/<agent>); it's in use if any of them
# has containers. A repository belongs to an agent by its last part: <agent> (the kit) or
# agent-sandbox-<agent> (its template); sandbox-kit-assembled, which every kit shares, belongs to
# none. An image is kept if in use, or if it is the newest by CREATED (an age such as 3h or 2w;
# one that can't be read counts as new) in a repository of a recent agent.
_agent_sandbox_unused_images() {
    awk -v recent=" $1 " '
        function age(t,   n, u) {
            if (!match(t, /^[0-9]+/)) return 0
            n = substr(t, 1, RLENGTH); u = substr(t, RLENGTH + 1)
            if (u == "s") return n
            if (u == "m") return n * 60
            if (u == "h") return n * 3600
            if (u == "d") return n * 86400
            if (u == "w") return n * 604800
            if (u == "mo") return n * 2592000
            if (u == "y") return n * 31536000
            return 0
        }
        function agent(repo,   a) {
            a = repo; sub(/.*\//, "", a); sub(/^agent-sandbox-/, "", a)
            return a
        }
        /Images space usage/ { on = 1; next }
        /space usage/        { on = 0 }
        on && NF >= 8 && $3 ~ /^[0-9a-f]+$/ && $NF ~ /^[0-9]+$/ {
            id = $3
            if (!(id in old)) { order[++n] = id; old[id] = age($4) }
            if ($NF > 0) used[id] = 1
            if ($1 !~ /sandbox-kit-assembled$/ && index(recent, " " agent($1) " ")) repos[id] = repos[id] SUBSEP $1
        }
        END {
            for (i = 1; i <= n; i++) {
                id = order[i]
                k = split(substr(repos[id], 2), r, SUBSEP)
                for (j = 1; j <= k; j++) if (!(r[j] in newest) || old[id] < newest[r[j]]) newest[r[j]] = old[id]
            }
            for (i = 1; i <= n; i++) {
                id = order[i]
                if (id in used) continue
                keep = 0
                k = split(substr(repos[id], 2), r, SUBSEP)
                for (j = 1; j <= k; j++) if (old[id] == newest[r[j]]) keep = 1
                if (!keep) print id
            }
        }'
}

# ---- Templates ----------------------------------------------------------------------------
# Each agent's sandboxes start from a template: a sandbox from the agent's kit with the tooling
# installed and the agent updated, saved as an image (docs/sbx-cli.md, "Templates"), so setup has
# nothing to install. The tag names the kit and the tooling it was built from, and the day,
# agent-sandbox-<agent>:<kit digest>-<hash of sandbox/tools.sh>-<yyyymmdd>, and the one in use is
# kept in <data>/agent-sandbox/templates/<agent>. A start whose kit or tooling differs from the
# template's, or with no template, goes the normal way and then rebuilds it, without waiting for
# the build. A start that finds the agent has a newer version uses the template, updates the agent
# for itself and rebuilds the template the same way, unless it was built today. A template
# problem never stops a start: it falls back to the kit, with a warning.
# _AGENT_SANDBOX_TEMPLATE_MODE is for the tests: off (no templates), sync (build in the
# foreground); anything else builds in the background.
_agent_sandbox_template_dir() { printf '%s/agent-sandbox/templates' "$(_agent_sandbox_data_home)"; }

_agent_sandbox_template_on() { [ "${_AGENT_SANDBOX_TEMPLATE_MODE:-}" != off ]; }

# The kit digest on the Kit: line of `sbx create`'s output $1, cut to 12 characters; empty if
# there's none.
# The line of sbx's output that says why it failed: its error line, else its last line. sbx writes
# the error to stderr and the rest to stdout, so the error line isn't always last.
_agent_sandbox_sbx_said() {
    local lines
    lines=$(printf '%s\n' "$1" | tr -d '\r' | sed 's/^[[:space:]]*//' | grep .)
    printf '%s\n' "$lines" | grep '^error:' | tail -n 1 | grep . || printf '%s\n' "$lines" | tail -n 1
}

# Whether `sbx create`'s output $2 says the Docker sign-in is missing or has expired, which no other
# way of creating the sandbox gets past; says how to sign $1 (the agent) back in. It isn't done
# here: signing out stops sbx's daemon, and other windows' sandboxes with it.
_agent_sandbox_signed_out() {
    [[ "$2" == *"not signed in to Docker"* ]] || return 1
    _agent_sandbox_fail "Your Docker sign-in is missing or has expired. Run sbx logout, then sbx login, and start $1 again. sbx login alone can say you're signed in when you aren't. Signing out stops any sandboxes that are open."
    _agent_sandbox_output "$2"
}

_agent_sandbox_kit_of() {
    printf '%s\n' "$1" | tr -d '\r' | sed -n 's/^[[:space:]]*Kit:[[:space:]].*@sha256:\([0-9a-f]\{12\}\).*/\1/p' | head -n 1
}

# "-" and the first 8 characters of the hash of sandbox/tools.sh, which installs the tooling; empty
# if git can't hash it.
_agent_sandbox_tools_suffix() {
    local h
    h="$(git -C "$_AGENT_SANDBOX_DIR" hash-object sandbox/tools.sh 2>/dev/null)" || return 0
    printf -- '-%s' "${h:0:8}"
}

# Agent $1's template tag for kit $2 and today's tooling, without the "-<date>" it was built on.
_agent_sandbox_template_base() { printf 'agent-sandbox-%s:%s%s' "$1" "$2" "$(_agent_sandbox_tools_suffix)"; }

# Agent $1's template tag, empty if it has none.
_agent_sandbox_template_current() {
    local f
    f="$(_agent_sandbox_template_dir)/$1"
    [ -f "$f" ] && tr -d '\r\n' < "$f"
    return 0
}

# Pass on the warning agent $1's last template build left, once.
_agent_sandbox_template_warning() {
    local f
    f="$(_agent_sandbox_template_dir)/$1.warning"
    [ -f "$f" ] || return 0
    _agent_sandbox_warn "$(cat "$f")"
    rm -f "$f"
}

# Start rebuilding agent $1's template from kit $2, without waiting for it: the session starts
# meanwhile. $3 is the template it had when this start began (empty: none). Its own process group
# would outlive the window, so it ignores the hangup and Ctrl+C that the agent's terminal sends.
_agent_sandbox_template_rebuild() {
    _agent_sandbox_template_on && [ -n "$2" ] || return 0
    if [ "${_AGENT_SANDBOX_TEMPLATE_MODE:-}" = sync ]; then
        _agent_sandbox_template_build "$1" "$2" "$3"
        return 0
    fi
    ( (trap '' HUP INT; _agent_sandbox_template_build "$1" "$2" "$3") </dev/null >/dev/null 2>&1 & )
}

# Build agent $1's template from its kit ($2 the digest seen at start; the prep sandbox's own
# create says which kit it really got): create a prep sandbox with no workspace or mounts, install
# the tooling with setup.sh --template (which also clears the staging folder), stop it, save it,
# and remove it. The prep sandbox never runs the agent or logs in, so the template holds nothing
# private. On success the new tag becomes current and the agent's older templates are removed;
# on failure it leaves a warning for the next start, and keeps the install's log as <id>.failed.log.
# One build per agent at a time: a lock older than an hour is from a build that died. It builds
# nothing when another window has saved a template for this kit since the start ($3 the template
# there was then).
_agent_sandbox_template_build() {
    local id="$1" kit="$2" seen="$3" dir prep tag out why="" log="" now
    dir="$(_agent_sandbox_template_dir)"
    mkdir -p "$dir" || return 1
    # The lock is a file made only if it doesn't exist (noclobber), as the PowerShell wrapper's.
    if ! (set -C; : > "$dir/$id.lock") 2>/dev/null; then
        [ -n "$(find "$dir/$id.lock" -mmin +60 2>/dev/null)" ] || return 0
        rm -f "$dir/$id.lock"
        (set -C; : > "$dir/$id.lock") 2>/dev/null || return 0
    fi
    now="$(_agent_sandbox_template_current "$id")"
    if [ "$now" != "$seen" ] && [ "${now%-*}" = "$(_agent_sandbox_template_base "$id" "$kit")" ]; then
        rm -f "$dir/$id.lock"
        return 0
    fi
    # Not a session sandbox's name, so the sweep never takes it for one.
    prep="agent-sandbox-template-$id"
    sbx rm --force "$prep" >/dev/null 2>&1   # left by a build that died
    local size=() line
    while IFS= read -r line; do size+=("$line"); done < <(_agent_sandbox_size_args 2>/dev/null)
    if ! out="$(sbx create --no-input "${size[@]}" --name "$prep" "$id" 2>&1)"; then
        why="sbx create --no-input ${size[*]} --name $prep $id"
    else
        kit="$(_agent_sandbox_kit_of "$out")" || :
        [ -n "$kit" ] || kit="$2"
        tag="$(_agent_sandbox_template_base "$id" "$kit")-$(date +%Y%m%d)"
        if ! sbx cp "$(_agent_sandbox_hostpath "$_AGENT_SANDBOX_DIR/sandbox")" "$prep:$_AGENT_SANDBOX_STAGE" >/dev/null 2>&1; then
            why="sbx cp of sandbox/ into $prep"
        elif ! sbx exec "$prep" bash "$_AGENT_SANDBOX_STAGE/setup.sh" --template "$id" </dev/null >"$dir/$id.log" 2>&1; then
            # install_tools ends with the names of what failed.
            why="$(tr -d '\r' < "$dir/$id.log" | sed -n 's/^exit status 1: failed to install: *//p' | tail -n 1)"
            why="installing ${why:-the tooling}"
            log="; log: $dir/$id.failed.log"
            mv -f "$dir/$id.log" "$dir/$id.failed.log"
        elif ! sbx stop "$prep" >/dev/null 2>&1; then
            why="sbx stop $prep"
        elif ! sbx template save --no-input "$prep" "$tag" </dev/null >/dev/null 2>&1; then
            why="sbx template save --no-input $prep $tag"
        fi
    fi
    sbx rm --force "$prep" >/dev/null 2>&1
    if [ -z "$why" ]; then
        printf '%s\n' "$tag" > "$dir/$id.tmp" && mv -f "$dir/$id.tmp" "$dir/$id"
        rm -f "$dir/$id.warning"
        _agent_sandbox_template_prune "$id" "$tag"
    elif [ -n "$now" ] && [ "${now%-*}" = "$(_agent_sandbox_template_base "$id" "$kit")" ]; then
        echo "Couldn't rebuild $id's template ($why failed$log), so $id sandboxes still start from the earlier one." > "$dir/$id.warning"
    else
        echo "Couldn't build $id's template ($why failed$log), so $id sandboxes still install their tooling at each start. The next $id start tries again." > "$dir/$id.warning"
    fi
    rm -f "$dir/$id.lock"
    return 0
}

# Remove agent $1's templates other than $2 (repository:tag) that no sandbox uses, from the
# Images table of `sbx df --verbose` (see _agent_sandbox_unused_images), by image ID, as
# removing a tag leaves the image behind under sandbox-kit-assembled (docs/sbx-cli.md). One in
# use stays; the image prune at a later start removes it, as it isn't its repository's newest.
_agent_sandbox_template_prune() {
    local image
    sbx df --verbose </dev/null 2>/dev/null | tr -d '\r' | awk -v repo="agent-sandbox-$1" -v keep="${2##*:}" '
        /Images space usage/ { on = 1; next }
        /space usage/        { on = 0 }
        on && NF >= 8 && $3 ~ /^[0-9a-f]+$/ && $NF ~ /^[0-9]+$/ {
            if ($NF > 0) used[$3] = 1
            if ($1 == repo || $1 ~ ("/" repo "$")) { if ($2 == keep) used[$3] = 1; else old[$3] = 1 }
        }
        END { for (i in old) if (!(i in used)) print i }' |
    while IFS= read -r image; do
        sbx template rm --force --no-input "$image" </dev/null >/dev/null 2>&1 || :
    done
}

_agent_sandbox_main() {
    export MSYS_NO_PATHCONV=1   # Git Bash: don't rewrite "name:/tmp/..." arguments
    local id="$1"
    shift

    _agent_sandbox_log_open "--agent $id"
    _agent_sandbox_sync_skills
    _agent_sandbox_sweep
    # Before the create, so a cleanup in another window keeps this agent's images.
    _agent_sandbox_mark_started "$id"

    local here name out
    here="$(_agent_sandbox_here)"
    _agent_sandbox_is_windows ||
        _agent_sandbox_merge_moved_history "$(_agent_sandbox_project_key "$PWD")" "$(_agent_sandbox_project_key "$here")"
    name="$(_agent_sandbox_new_name "$id" "$(_agent_sandbox_project_key "$here")")"

    # Read-only views of earlier sessions. sandbox/setup.sh tells the agent where they are.
    local mounts=()
    if [ "${AGENT_SANDBOX_SHARE_HISTORY:-1}" != "0" ]; then
        # sbx asks before creating a missing mount folder, and with --no-input fails instead.
        mkdir -p "$(_agent_sandbox_store_root)"
        mounts+=("$(_agent_sandbox_hostpath "$(_agent_sandbox_store_root)"):/agent-sandbox-history:ro")
        [ -d "$HOME/.claude/projects" ] &&
            mounts+=("$(_agent_sandbox_hostpath "$HOME/.claude/projects"):/claude-history-host:ro")
    fi

    _agent_sandbox_say "Starting $name..."
    local size=() line
    while IFS= read -r line; do size+=("$line"); done < <(_agent_sandbox_size_args)
    _agent_sandbox_template_warning "$id"
    # From the agent's template if it has one for today's tooling and the kit sbx resolves now; else the normal way,
    # after which the template is rebuilt (rebuild_kit holds that start's kit).
    # A template the agent has outgrown still starts this session, which has just updated the agent,
    # and is rebuilt too, at most once a day.
    local tag="" kit="" rebuild_kit="" agent_updated="" had_tag
    _agent_sandbox_template_on && tag="$(_agent_sandbox_template_current "$id")"
    had_tag="$tag"
    # Built with other tooling: setup would install what's missing at every start.
    [[ "${tag%-*}" == *"$(_agent_sandbox_tools_suffix)" ]] || tag=""
    if [ -n "$tag" ]; then
        if out="$(sbx create --no-input "${size[@]}" --name "$name" -t "$tag" "$id" "$(_agent_sandbox_hostpath "$PWD")" "${mounts[@]}" 2>&1)"; then
            kit="$(_agent_sandbox_kit_of "$out")"
            if [ -n "$kit" ] && [ "$(_agent_sandbox_template_base "$id" "$kit")" != "${tag%-*}" ]; then
                # The kit has changed since the template was built.
                sbx rm --force "$name" >/dev/null 2>&1
                tag=""
            fi
        else
            ! _agent_sandbox_signed_out "$id" "$out" || return 1
            # A workspace sbx refuses fails the kit's create too, which says why.
            [[ "$out" == *"overlaps Sandboxes configuration"* ]] ||
            _agent_sandbox_warn "Couldn't create $name from template $tag, so it starts from $id's kit instead and installs its tooling; the template is rebuilt afterwards. sbx said: $(_agent_sandbox_sbx_said "$out")"
            sbx rm --force "$name" >/dev/null 2>&1
            tag=""
        fi
    fi
    if [ -z "$tag" ] && ! out="$(sbx create --no-input "${size[@]}" --name "$name" "$id" "$(_agent_sandbox_hostpath "$PWD")" "${mounts[@]}" 2>&1)"; then
        ! _agent_sandbox_signed_out "$id" "$out" || return 1
        # sbx refuses a workspace that holds its own state: the home folder or anything above it.
        if [[ "$out" == *"overlaps Sandboxes configuration"* ]]; then
            _agent_sandbox_fail "$here can't be a sandbox workspace: it holds sbx's own settings and credentials (your home folder, or a folder above it). Run $id from a project folder, or $id-local to run it on the host."
            return 1
        fi
        # Earlier sessions are a convenience: a bad mount shouldn't stop the agent from starting.
        [ "${#mounts[@]}" -gt 0 ] || { _agent_sandbox_fail "Couldn't create $name"; _agent_sandbox_why "$out"; return 1; }
        _agent_sandbox_warn "Couldn't mount earlier sessions, starting without them: $out"
        _agent_sandbox_warn "These mounts need sbx 0.51.0 or newer. Check with: sbx version"
        sbx rm --force "$name" >/dev/null 2>&1
        if ! out="$(sbx create --no-input "${size[@]}" --name "$name" "$id" "$(_agent_sandbox_hostpath "$PWD")" 2>&1)"; then
            _agent_sandbox_fail "Couldn't create $name"
            _agent_sandbox_why "$out"
            return 1
        fi
    fi
    _agent_sandbox_output "$out"
    [ -n "$tag" ] || rebuild_kit="$(_agent_sandbox_kit_of "$out")"

    # shellcheck disable=SC2064  # expand $name now: it's local and gone by the time the trap runs
    trap "_agent_sandbox_finish '$name'" EXIT
    trap 'exit 130' INT TERM HUP

    _agent_sandbox_prune_images
    _agent_sandbox_prepare "$name" || return 1
    # The current template, not $tag: another window may have rebuilt it since.
    if [ -n "$tag" ] && [ -n "$agent_updated" ] &&
       [[ "$(_agent_sandbox_template_current "$id")" != *"-$(date +%Y%m%d)" ]]; then
        rebuild_kit="$kit"
    fi
    # After setup, so the build's install doesn't slow this one's.
    _agent_sandbox_template_rebuild "$id" "$rebuild_kit" "$had_tag"

    # `sbx exec`, not `sbx run`: run always adds --dangerously-skip-permissions, which overrides
    # the permission mode set in settings.json. exec runs exactly the command we give it.
    local tty=-i
    [ -t 0 ] && [ -t 1 ] && tty=-it
    sbx exec "$tty" "$name" bash "$_AGENT_SANDBOX_STAGE/launch.sh" --agent "$id" "$@"
}

# Whether an agent is chosen: in AGENT_SANDBOX_AGENTS (ids separated by commas or spaces), which
# install writes. Unset means claude only.
_agent_sandbox_chosen() {
    local chosen="${AGENT_SANDBOX_AGENTS-claude}"
    case " ${chosen//,/ } " in *" $1 "*) return 0 ;; esac
    return 1
}

# agent-sandbox --allow-all-network [sandbox]: allow every network request waiting for approval, in
# every sandbox or only the named one. sbx keeps each as a rule for that destination and sandbox;
# a request made later still asks, and one a deny rule blocks never waits here.
_agent_sandbox_allow_network() {
    local only="${1-}" out rows id box title failed=0
    _agent_sandbox_log_open "--allow-all-network${only:+ $only}"
    if ! out="$(sbx policy approval ls --no-input 2>&1 </dev/null)"; then
        _agent_sandbox_fail "Couldn't list the waiting requests; retry with: sbx policy approval ls. sbx said: $out"
        return 1
    fi
    rows="$(printf '%s\n' "$out" | awk -v box="$only" '$1 ~ /^network:/ && (box == "" || $2 == box) { print $1 "\t" $2 "\t" $3 }')"
    if [ -z "$rows" ]; then
        _agent_sandbox_say "No network requests are waiting for approval${only:+ in $only}"
        return 0
    fi
    while IFS=$'\t' read -r id box title; do
        if out="$(sbx policy approval respond "$id" --option allow --no-input 2>&1 </dev/null)"; then
            _agent_sandbox_say "Allowed $title in $box"
        else
            _agent_sandbox_fail "Couldn't allow $title in $box; retry with: sbx policy approval respond $id --option allow. sbx said: $out"
            failed=1
        fi
    done <<EOF
$rows
EOF
    return "$failed"
}

# The entry point: agent-sandbox --agent <id> [args...]. Every argument after the id goes to the
# agent unchanged. Nothing else may come before --agent: that place is kept for wrapper flags.
agent-sandbox() {
    local a id ids=""
    case "${1-}" in
        --allow-all-network | --agent)
            if _agent_sandbox_reload_if_changed; then agent-sandbox "$@"; return; fi ;;
    esac
    for id in $(_agent_sandbox_agent_ids); do ids="${ids:+$ids, }$id"; done
    if [ "${1-}" = --allow-all-network ]; then
        case "${2-}" in -*) set -- "$1" "$2" extra ;; esac   # a flag isn't a sandbox name
        if [ $# -gt 2 ]; then
            _agent_sandbox_fail "--allow-all-network takes at most a sandbox name, and can't be combined with --agent. Run: agent-sandbox --allow-all-network [sandbox]"
            return 2
        fi
        if ! command -v sbx >/dev/null 2>&1; then
            _agent_sandbox_fail "'sbx' not found. See https://docs.docker.com/ai/sandboxes/install/"
            return 127
        fi
        _agent_sandbox_allow_network "${2-}"
        return
    fi
    if [ "${1-}" != --agent ]; then
        for a in "$@"; do
            [ "$a" = --agent ] || continue
            _agent_sandbox_fail "'$1' before --agent is reserved for wrapper flags, and that isn't one. Put --agent first: agent-sandbox --agent <id> [args...]"
            return 2
        done
        {
            _agent_sandbox_fail "Missing --agent. Run: agent-sandbox --agent <id> [args...]"
            echo "Agents (* = chosen, with their own <id> command):"
            for id in $(_agent_sandbox_agent_ids); do
                if _agent_sandbox_chosen "$id"; then echo "  * $id"; else echo "    $id"; fi
            done
        } >&2
        return 2
    fi
    id="${2-}"
    if [ -z "$id" ] || ! _agent_sandbox_agent "$id" >/dev/null; then
        _agent_sandbox_fail "Unknown agent '$id'. Valid ids: $ids"
        return 2
    fi
    shift 2
    if ! command -v sbx >/dev/null 2>&1; then
        _agent_sandbox_fail "'sbx' not found. See https://docs.docker.com/ai/sandboxes/install/ (or use: $id-local)"
        return 127
    fi
    # Subshell so the cleanup trap fires on exit / Ctrl+C without touching your shell.
    ( _agent_sandbox_main "$id" "$@" )
}

# Whether AGENT_SANDBOX_NO_SANDBOX=1 sends `<id>` to the host.
_agent_sandbox_no_sandbox() {
    [ "${AGENT_SANDBOX_NO_SANDBOX-}" = 1 ]
}

# What `<id>-local` runs: agent $1's host binary with the rest of the arguments, after any update.
# With none installed it only says so: it never installs one.
_agent_sandbox_local() {
    if _agent_sandbox_reload_if_changed; then _agent_sandbox_local "$@"; return; fi
    local id="$1" row bins run
    shift
    if ! _agent_sandbox_host_command "$id" >/dev/null; then
        row="$(_agent_sandbox_agent "$id")"
        bins="$(printf '%s' "${row%%$'\t'*}" | sed 's/|/ or /g')"
        row=${row#*$'\t'}
        run="$id"
        [ "${row%%$'\t'*}" = yes ] || run="agent-sandbox --agent $id"
        _agent_sandbox_fail "$id isn't installed on this machine: no $bins on your PATH. To run it in a sandbox instead: $run"
        return 127
    fi
    # Split by $(...), as the host command may carry arguments.
    # shellcheck disable=SC2046
    command $(_agent_sandbox_host_command "$id") "$@"
}

# `<id>` for each chosen agent whose row defines it: the same as agent-sandbox --agent <id>.
# `<id>-local` for each chosen agent: its host binary with the same arguments.
# An agent that isn't chosen keeps its plain command as the host binary. eval, as the names come
# from the table.
_agent_sandbox_define_commands() {
    local id row defines
    for id in $(_agent_sandbox_agent_ids); do
        row="$(_agent_sandbox_agent "$id")"
        defines=${row#*$'\t'} defines=${defines%%$'\t'*}
        unset -f "$id-local" 2>/dev/null
        if ! _agent_sandbox_chosen "$id"; then
            unset -f "$id" 2>/dev/null
            continue
        fi
        if [ "$defines" = yes ]; then
            # AGENT_SANDBOX_NO_SANDBOX=1: the host binary instead. Split by $(...), as the host
            # command may carry arguments.
            eval "$id() {
                if _agent_sandbox_reload_if_changed; then $id \"\$@\"; return; fi
                if _agent_sandbox_no_sandbox; then
                    command \$(_agent_sandbox_host_command $id || echo $id) \"\$@\"
                    return
                fi
                agent-sandbox --agent $id \"\$@\"
            }"
        fi
        eval "$id-local() { _agent_sandbox_local $id \"\$@\"; }"
    done
    unset -f opencode-remote-control 2>/dev/null
    if _agent_sandbox_chosen opencode; then
        eval 'opencode-remote-control() { _agent_sandbox_remote_control "$@"; }'
    fi
    # With OpenCode on the Claude subscription only.
    unset -f opencode-claude-login 2>/dev/null
    if _agent_sandbox_subscription_on opencode; then
        eval 'opencode-claude-login() { _agent_sandbox_claude_login "$@"; }'
    fi
}
_agent_sandbox_define_commands
