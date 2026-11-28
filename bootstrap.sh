#!/bin/sh
set -eu

main() {
    if [ "$(id -u)" -eq 0 ] || [ "$(uname -m)" != x86_64 ] ||
        ! command -v pacman >/dev/null || ! command -v sudo >/dev/null; then
        printf '%s\n' 'Run as a regular user with sudo on Arch Linux x86_64.' >&2
        exit 1
    fi

    checkout="$HOME/dotfiles"
    if [ -e "$checkout" ] || [ -L "$checkout" ]; then
        printf '%s already exists. If it is your dotfiles checkout, run ./install.sh there.\n' "$checkout" >&2
        exit 1
    fi

    if ! command -v git >/dev/null; then
        sudo pacman -Syu --needed git
    fi
    git clone https://github.com/koftamainee/dotfiles.git "$checkout"
    cd "$checkout"
    exec bash ./install.sh
}

main </dev/tty
