#!/usr/bin/env bash
set -euo pipefail

shader="$HOME/.config/quickshell/glass-launcher/glass.frag"
tmp=$(mktemp)
trap 'rm -f -- "$tmp"' EXIT
/usr/lib/qt6/bin/qsb --glsl '100 es,120,150' -o "$tmp" "$shader"
install -m 644 "$tmp" "${shader}.qsb"
