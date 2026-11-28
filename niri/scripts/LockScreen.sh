#!/bin/bash
set -eu

config_home=${XDG_CONFIG_HOME:-"$HOME/.config"}
mode=${1:-lock}

case "$mode" in
    lock|sleep) ;;
    *) exit 2 ;;
esac

exec 9>"${XDG_RUNTIME_DIR:?}/niri-session-lock"
if ! flock -n 9; then
    exit 0
fi

"$config_home/niri/scripts/IdleNotice.sh" dismiss || true

if ! command -v hyprlock >/dev/null || [[ ! -f /etc/pam.d/hyprlock ]]; then
    if [[ $mode == sleep ]]; then
        swaylock --daemonize --color 101013 && systemctl suspend
    else
        exec swaylock --color 101013
    fi
    exit
fi

config="$config_home/hypr/hyprlock.conf"
if [[ $mode == lock ]]; then
    exec hyprlock --config "$config"
fi

# Hyprlock 0.9.7 logs this from the compositor's locked callback.
# Leave the session locked if suspend fails.
stdbuf -oL -eL hyprlock --config "$config" 2>&1 | (
    requested=false
    while IFS= read -r line; do
        printf '%s\n' "$line"
        if ! "$requested" && [[ $line == *"onLockLocked called"* ]]; then
            requested=true
            if ! systemctl suspend; then
                notify-send --app-name='Power Menu' 'Could not suspend'
            fi
        fi
    done
    if ! "$requested"; then
        notify-send --app-name='Power Menu' 'Sleep canceled' 'Hyprlock did not confirm the session lock.'
        exit 1
    fi
)
