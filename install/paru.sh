#!/usr/bin/env bash
set -euo pipefail

if command -v paru >/dev/null && paru --version >/dev/null 2>&1; then
    exit 0
fi

build_dir=$(mktemp -d)
trap 'rm -rf -- "$build_dir"' EXIT
git clone https://aur.archlinux.org/paru.git "$build_dir/paru"
cd "$build_dir/paru"
# The Rustup Cargo toolchain is outside Pacman's package database.
rustup which --toolchain stable cargo >/dev/null
RUSTUP_TOOLCHAIN=stable makepkg --nodeps --install
