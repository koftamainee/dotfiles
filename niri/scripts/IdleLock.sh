#!/bin/sh
set -eu

exec 9>"${XDG_RUNTIME_DIR:?}/niri-idle-lock-daemon"
flock -n 9 || exit 0

exec swayidle -C /dev/null \
    timeout 540 '"${XDG_CONFIG_HOME:-$HOME/.config}/niri/scripts/IdleNotice.sh" warn' \
    resume '"${XDG_CONFIG_HOME:-$HOME/.config}/niri/scripts/IdleNotice.sh" dismiss' \
    timeout 600 '"${XDG_CONFIG_HOME:-$HOME/.config}/niri/scripts/LockScreen.sh"' \
    lock '"${XDG_CONFIG_HOME:-$HOME/.config}/niri/scripts/LockScreen.sh"'
