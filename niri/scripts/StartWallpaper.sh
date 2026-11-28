#!/usr/bin/env bash
set -eu

cache_dir="${XDG_CACHE_HOME:-$HOME/.cache}/awww"
wallpaper="$HOME/Pictures/wallpapers/dotfiles-default.webp"
shopt -s nullglob

if [[ ! -f $wallpaper ]]; then
    exec awww-daemon
fi
for entry in "$cache_dir"/*/*; do
    if [[ -f $entry ]]; then
        exec awww-daemon
    fi
done

awww-daemon &
daemon=$!
for ((attempt = 0; attempt < 50; attempt++)); do
    if awww query >/dev/null 2>&1 && awww img "$wallpaper" --transition-type none; then
        break
    fi
    sleep 0.1
done
wait "$daemon"
