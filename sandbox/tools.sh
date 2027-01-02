#!/usr/bin/env bash
# The tooling every sandbox gets. Sourced by setup.sh. The wrappers put this file's hash in
# each template's tag, so any change here rebuilds the templates.

# Downloads go here; setup.sh sets it.
: "${work:=$HOME/.cache/agent-sandbox}"

# Whether everything install_tools installs is there.
tools_installed() {
    local t
    for t in chromium shellcheck file node npm bun bats gitleaks ffmpeg resvg python3 pwsh prek pre-commit; do
        command -v "$t" >/dev/null 2>&1 || return 1
    done
    # Install-PSResource ignores XDG_DATA_HOME.
    for t in Pester PSScriptAnalyzer; do
        [ -d "$HOME/.local/share/powershell/Modules/$t" ] || return 1
    done
    python3 -c 'import yaml' 2>/dev/null
}

# Installs Chromium, ShellCheck, file, Node.js with npm, Bun, bats, gitleaks, ffmpeg, resvg, PyYAML,
# PowerShell with Pester and PSScriptAnalyzer, and prek, which the image lacks, and Python 3 if it is
# missing.
# Prints "exit status 0" last on success.
install_tools() {
    local failed="" i
    # The image ships with empty package lists, so nothing installs until an update succeeds.
    # The kit runs `apt-get update -qq -y` in the background at startup, so retry while it holds
    # apt's lock (and in case the network isn't ready yet), for up to 3 minutes. It can hang and
    # hold the lock for all of them, so after a minute stop it (only that exact command).
    for i in $(seq 18); do
        sudo apt-get update && break
        [ "$i" = 6 ] && sudo pkill -x -f 'apt-get update -qq -y'
        [ "$i" = 18 ] && failed=" apt-get-update"
        sleep 10
    done
    # libicu for PowerShell, which needs ICU and gets none from a tarball.
    local icu
    icu="$(apt-cache pkgnames libicu | grep -E '^libicu[0-9]+$' | sort -V | tail -n 1)"
    sudo DEBIAN_FRONTEND=noninteractive apt-get install -y --no-install-recommends -o DPkg::Lock::Timeout=300 chromium shellcheck python3 ${icu:+"$icu"} ||
        failed="$failed chromium shellcheck python3"
    # What projects keep reaching for; installing them mid-session draws auto mode's refusals.
    # nodejs-24, npm-12 (nodejs-24 comes without npm), bun and gitleaks are from the Docker
    # Hardened Images repo, the rest from Debian.
    local pkgs="file nodejs-24 npm-12 bun bats gitleaks ffmpeg resvg python3-yaml"
    # shellcheck disable=SC2086  # one argument per package
    sudo DEBIAN_FRONTEND=noninteractive apt-get install -y --no-install-recommends -o DPkg::Lock::Timeout=300 $pkgs ||
        failed="$failed $pkgs"
    # PowerShell from its GitHub release (github.com is always reachable: git needs it), not
    # Microsoft's apt repo, which sandbox network policies may block.
    local arch tag tgz
    case "$(uname -m)" in x86_64) arch=x64 ;; aarch64) arch=arm64 ;; *) arch=unsupported ;; esac
    tag="$(curl -fsSI https://github.com/PowerShell/PowerShell/releases/latest |
        sed -n 's|^[Ll]ocation: .*/tag/v\([0-9.]*\).*|\1|p')"
    tgz="$work/powershell.tar.gz"
    if [ -n "$tag" ] && [ "$arch" != unsupported ] &&
       curl -fsSL --max-time 300 -o "$tgz" "https://github.com/PowerShell/PowerShell/releases/download/v$tag/powershell-$tag-linux-$arch.tar.gz" &&
       sudo mkdir -p /opt/microsoft/powershell/7 &&
       sudo tar -xzf "$tgz" -C /opt/microsoft/powershell/7 &&
       sudo chmod +x /opt/microsoft/powershell/7/pwsh &&
       sudo ln -sf /opt/microsoft/powershell/7/pwsh /usr/bin/pwsh; then
        rm -f "$tgz"
    else
        failed="$failed powershell"
    fi
    # PowerShell's test runner and linter, from the PowerShell Gallery, for this user.
    timeout 300 pwsh -NoProfile -NonInteractive -Command "\$ErrorActionPreference = 'Stop'; \$ProgressPreference = 'SilentlyContinue'; Install-PSResource Pester, PSScriptAnalyzer -Repository PSGallery -TrustRepository -Scope CurrentUser" ||
        failed="$failed pester psscriptanalyzer"
    # prek, a drop-in for pre-commit that runs the same .pre-commit-config.yaml, also from its
    # GitHub release: one binary, with no Python environment to keep.
    local ptgz="$work/prek.tar.gz" ptriple
    case "$(uname -m)" in x86_64|aarch64) ptriple="$(uname -m)-unknown-linux-gnu" ;; *) ptriple="" ;; esac
    if [ -n "$ptriple" ] &&
       curl -fsSL --max-time 300 -o "$ptgz" "https://github.com/j178/prek/releases/latest/download/prek-$ptriple.tar.gz" &&
       sudo tar -xzf "$ptgz" -C /usr/local/bin --strip-components=1 --no-same-owner "prek-$ptriple/prek"; then
        rm -f "$ptgz"
        # Hooks that `pre-commit install` wrote (in another sandbox, or on the host) fall back to
        # `pre-commit` on PATH: let prek, a drop-in for it, answer to that name.
        command -v pre-commit >/dev/null 2>&1 || sudo ln -sf /usr/local/bin/prek /usr/local/bin/pre-commit
    else
        failed="$failed prek"
    fi
    if [ -z "$failed" ]; then echo "exit status 0"; else echo "exit status 1: failed to install:$failed"; fi
}
