#!/usr/bin/env bash
set -euo pipefail

if ! command -v wallust >/dev/null; then
    cargo +stable install --locked --root "$HOME/.local" \
        --git https://codeberg.org/explosion-mental/wallust.git --tag 3.5.2 wallust
fi
if ! command -v emacs-lsp-booster >/dev/null; then
    cargo +stable install --locked --root "$HOME/.local" emacs-lsp-booster
fi
