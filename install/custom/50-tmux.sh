#!/usr/bin/env bash
set -euo pipefail

tpm_dir="$HOME/.config/tmux/plugins/tpm"
if [[ ! -x $tpm_dir/tpm ]]; then
    git clone --depth 1 https://github.com/tmux-plugins/tpm.git "$tpm_dir"
fi

socket="dotfiles-install-$$"
trap 'tmux -L "$socket" kill-server 2>/dev/null || true' EXIT
unset TMUX
tmux -L "$socket" -f "$HOME/.config/tmux/tmux.conf" new-session -d
TMUX=$(tmux -L "$socket" display-message -p '#{socket_path},#{pid},0')
export TMUX
"$tpm_dir/bin/install_plugins"
