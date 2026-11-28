#!/bin/sh
set -eu

mode=${1:-open}
config_dir="$HOME/.config/quickshell/glass-launcher"
output=""
if focused=$(niri msg -j focused-output 2>/dev/null); then
    output=$(printf '%s\n' "$focused" | jq -r '.name // empty' 2>/dev/null) || output=""
fi

if qs -p "$config_dir" ipc call launcher "$mode" "$output" 2>/dev/null; then
    exit 0
fi

export GLASS_LAUNCHER_OPEN="$mode" GLASS_LAUNCHER_OUTPUT="$output"
exec qs -n -p "$config_dir"
