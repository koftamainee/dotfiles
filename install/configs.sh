#!/usr/bin/env bash
set -euo pipefail

config_dir="$HOME/.config"
backup_root="${XDG_STATE_HOME:-$HOME/.local/state}/dotfiles"
mkdir -p "$config_dir/tmux" "$HOME/scripts" "$HOME/.local/bin" "$HOME/Pictures/wallpapers"
staging=$(mktemp -d)
trap 'rm -rf -- "$staging"' EXIT
backup=''

copy() {
    local source=$1 target=$2 relative
    if [[ -e $target || -L $target ]]; then
        if [[ ! -L $target ]] && diff -qr -- "$source" "$target" >/dev/null; then
            return
        fi
        if [[ -z $backup ]]; then
            mkdir -p "$backup_root"
            backup=$(mktemp -d "$backup_root/backup.XXXXXXXX")
            printf 'Existing paths are backed up in %s\n' "$backup"
        fi
        relative=${target#"$HOME/"}
        mkdir -p "$backup/$(dirname -- "$relative")"
        if [[ -L $target || -d $source && ! -d $target || ! -d $source && -d $target ]]; then
            mv -- "$target" "$backup/$relative"
        else
            cp -a -- "$target" "$backup/$relative"
        fi
    fi
    cp -a --remove-destination -T -- "$source" "$target"
}

config_dirs=(cava doom fastfetch fontconfig ghostty gtk-3.0 gtk-4.0 hypr mako niri nvim
    qt5ct qt6ct quickshell tmux-sessionizer wallust waybar)
tar --exclude=.git -cf - -- "${config_dirs[@]}" | tar -xf - -C "$staging"

escaped_home=${HOME//\\/\\\\}
escaped_home=${escaped_home//&/\\&}
escaped_home=${escaped_home//|/\\|}
for qt in qt5ct qt6ct; do
    sed -i "s|^color_scheme_path=.*|color_scheme_path=$escaped_home/.config/$qt/colors/wallust.conf|" "$staging/$qt/$qt.conf"
done
sed -i "s|^file:///home/kofta/|file://$escaped_home/|" "$staging/gtk-3.0/bookmarks"

for dir in "${config_dirs[@]}"; do
    copy "$staging/$dir" "$config_dir/$dir"
done
for file in tmux/*.conf; do
    copy "$file" "$config_dir/$file"
done
for file in scripts/*.sh; do
    copy "$file" "$HOME/$file"
done
copy scripts/t.sh "$HOME/.local/bin/tmux-sessionizer"
copy .zshrc "$HOME/.zshrc"
wallpaper="$HOME/Pictures/wallpapers/dotfiles-default.webp"
if [[ ! -e $wallpaper && ! -L $wallpaper ]]; then
    cp -- niri/wallpaper_effects/.wallpaper_current "$wallpaper"
fi
