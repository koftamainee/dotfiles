#!/usr/bin/env bash
set -euo pipefail

if ! command -v rustup >/dev/null; then
    curl --proto '=https' --tlsv1.2 -fsSL https://sh.rustup.rs |
        sh -s -- -y --no-modify-path --default-toolchain none
fi
rustup toolchain install stable --profile minimal --component rustfmt --component rust-analyzer
if ! rustup default >/dev/null 2>&1; then
    rustup default stable
fi
