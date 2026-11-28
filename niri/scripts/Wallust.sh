#!/bin/bash
set -eu

export PATH="$HOME/.local/bin:$PATH"

config_home=${XDG_CONFIG_HOME:-"$HOME/.config"}
cache_home=${XDG_CACHE_HOME:-"$HOME/.cache"}

wallpaper=${1:-}
if [[ -z $wallpaper ]]; then
    output=$(niri msg -j focused-output 2>/dev/null | jq -r '.name // empty') || output=""
    for entry in "$cache_home"/awww/*/"$output" "$cache_home"/awww/*/*; do
        [[ -f $entry ]] || continue
        while IFS= read -r candidate; do
            if [[ $candidate = /* && -f $candidate ]]; then
                wallpaper=$candidate
                break 2
            fi
        done < <(strings -- "$entry")
    done
fi

if [[ ! -f $wallpaper ]]; then
    printf 'No wallpaper found. Pass the image path as the first argument.\n' >&2
    exit 1
fi
wallpaper=$(realpath -- "$wallpaper")

python3 "$config_home/wallust/theme.py" "$wallpaper"
mkdir -p "$config_home/niri/wallpaper_effects"
cp -- "$wallpaper" "$config_home/niri/wallpaper_effects/.wallpaper_current"
if command -v makoctl >/dev/null; then
    makoctl reload >/dev/null 2>&1 || true
fi
pkill -USR2 -x waybar 2>/dev/null || true
