#!/usr/bin/env bash
set -euo pipefail

backup_dir="$HOME/dotfiles"
config_dir="$HOME/.config"
sources=("$HOME/scripts" "$HOME/.zshrc")
for dir in niri waybar quickshell hypr wallust gtk-3.0 gtk-4.0 qt5ct qt6ct \
    fontconfig nvim fastfetch cava ghostty tmux tmux-sessionizer doom mako; do
    sources+=("$config_dir/$dir")
done

mkdir -p "$backup_dir"
cd "$backup_dir"
if [[ ! -e .git ]]; then
    git init -b master
    git remote add origin git@github.com:koftamainee/dotfiles
fi

# Check every pending path before copying any source into the checkout.
pending=$(mktemp)
trap 'rm -f -- "$pending"' EXIT
{
    git diff --no-renames --name-only -z
    git diff --cached --no-renames --name-only -z
    git ls-files --others --exclude-standard -z
} > "$pending"

conflicts=false
while IFS= read -r -d '' path; do
    for source in "${sources[@]}"; do
        name=${source##*/}
        case "$path" in
            "$name") live=$source ;;
            "$name/"*) live="$source/${path#*/}" ;;
            *) continue ;;
        esac
        if [[ ! -e $live && ! -L $live ]]; then
            continue
        fi
        if [[ -L $path && -L $live ]] && [[ $(readlink -- "$path") == "$(readlink -- "$live")" ]]; then
            continue
        fi
        if [[ -f $path && ! -L $path && -f $live && ! -L $live ]] &&
            [[ $(stat -c %a -- "$path") == "$(stat -c %a -- "$live")" ]] &&
            cmp -s -- "$path" "$live"; then
            continue
        fi
        printf 'Backup would overwrite a pending change in %s (source: %s)\n' "$path" "$live" >&2
        conflicts=true
        break
    done
done < "$pending"
if [[ $conflicts == true ]]; then
    exit 1
fi

for source in "${sources[@]}"; do
    if [[ -e $source ]]; then
        tar --exclude=.git -C "${source%/*}" -cf - -- "${source##*/}" |
            tar --no-overwrite-dir -xf -
    else
        printf 'Skipping missing source %s\n' "$source" >&2
    fi
done

git add --all
if ! git diff --cached --quiet; then
    git commit -m "Backup on $(date)"
fi
if git rev-parse --verify HEAD >/dev/null 2>&1; then
    git push -u origin HEAD
fi
