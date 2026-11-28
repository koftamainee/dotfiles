#!/bin/sh
set -eu

case "${1:-}" in
    lock|sleep)
        exec "${XDG_CONFIG_HOME:-$HOME/.config}/niri/scripts/LockScreen.sh" "$1"
        ;;
    poweroff|reboot)
        if ! systemctl "$1"; then
            notify-send --app-name='Power Menu' "Could not $1"
            exit 1
        fi
        ;;
    *) exit 2 ;;
esac
