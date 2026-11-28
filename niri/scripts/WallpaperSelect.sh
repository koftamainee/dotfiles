#!/bin/bash

scripts_dir="$HOME/.config/niri/scripts"
wallpaper_dir="$HOME/Pictures/wallpapers"
wallpaper=${1:-}

shopt -s nullglob nocaseglob
if [[ $wallpaper == --random ]]; then
    wallpapers=("$wallpaper_dir"/*.{jpg,jpeg,png,gif,webp})
    candidates=()
    for image in "${wallpapers[@]}"; do
        [[ -f $image ]] && candidates+=("$image")
    done
    (("${#candidates[@]}")) || exit 1
    wallpaper=${candidates[RANDOM % ${#candidates[@]}]}
fi

if [[ $wallpaper != "$wallpaper_dir/"* || ! -f $wallpaper ]]; then
    printf 'Wallpaper file not found.\n' >&2
    exit 1
fi

awww query >/dev/null || awww restore || exit 1
pkill -f "kitty.*cava"
awww img "$wallpaper" --transition-fps 60 --transition-type grow \
    --transition-duration 3 --transition-bezier 0.4,0.2,0.4,1.0 || exit 1

"$scripts_dir/Wallust.sh" "$wallpaper"
"$scripts_dir/cava.sh"
