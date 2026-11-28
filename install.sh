#!/usr/bin/env bash
set -euo pipefail

cd -- "$(dirname -- "${BASH_SOURCE[0]}")"
if (( EUID == 0 )) || [[ $(uname -m) != x86_64 ]] ||
    ! command -v pacman >/dev/null || ! command -v sudo >/dev/null; then
    printf '%s\n' 'Run as a regular user with sudo on Arch Linux x86_64.' >&2
    exit 1
fi

export XDG_CONFIG_HOME="$HOME/.config"
export PATH="$HOME/.local/bin:$HOME/go/bin:${CARGO_HOME:-$HOME/.cargo}/bin:$PATH"

run_step() {
    printf '\n==> %s\n' "$1"
    if ! bash "$1"; then
        printf 'Installation stopped at %s. Fix the error and rerun ./install.sh.\n' "$1" >&2
        exit 1
    fi
}

for step in configs pacman rustup paru aur; do
    run_step "install/$step.sh"
done
for script in install/custom/*.sh; do
    run_step "$script"
done

printf '\nInstallation complete. Start a new Niri session.\n'
