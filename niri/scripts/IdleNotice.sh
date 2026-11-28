#!/bin/sh
set -eu

notice="${XDG_RUNTIME_DIR:?}/niri-idle-lock-notice"
exec 9>"$notice.lock"
flock 9

if [ -f "$notice" ]; then
    read -r id < "$notice"
    makoctl dismiss -n "$id" >/dev/null 2>&1 || :
    rm -f -- "$notice"
fi

if [ "${1:-}" = warn ] && ! pgrep -u "$(id -u)" -x 'hyprlock|swaylock' >/dev/null; then
    id=$(notify-send --print-id --app-name='Screen Lock' --icon=system-lock-screen \
        'Screen locks in 1 minute' 'Move the mouse or press a key to stay unlocked.')
    printf '%s\n' "$id" > "$notice"
fi
