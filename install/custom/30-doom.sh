#!/usr/bin/env bash
set -euo pipefail

emacs_dir="$HOME/.config/emacs"
export DOOMDIR="$HOME/.config/doom"
if [[ ! -x $emacs_dir/bin/doom ]]; then
    git clone --depth 1 https://github.com/doomemacs/core "$emacs_dir"
fi
if [[ ! -f $emacs_dir/sources/doom+/README.md ]]; then
    "$emacs_dir/bin/doom" install --env
else
    "$emacs_dir/bin/doom" sync --env
fi

unit_dir="$HOME/.config/systemd/user/default.target.wants"
mkdir -p "$unit_dir"
if [[ ! -e $unit_dir/emacs.service && ! -L $unit_dir/emacs.service ]]; then
    ln -s /usr/lib/systemd/user/emacs.service "$unit_dir/emacs.service"
fi
