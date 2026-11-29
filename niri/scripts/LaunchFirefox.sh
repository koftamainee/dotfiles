#!/bin/sh
set -eu

# Keep Firefox's existing profiles, but keep GTK from loading Wallust's gtk.css.
config_home=${XDG_CONFIG_HOME:-"$HOME/.config"}
firefox_config="$config_home/firefox-stock"
mkdir -p "$firefox_config"
if [ ! -e "$firefox_config/mozilla" ] && [ ! -L "$firefox_config/mozilla" ]; then
    ln -s "$config_home/mozilla" "$firefox_config/mozilla"
fi

export XDG_CONFIG_HOME="$firefox_config"
export GTK_THEME=Adwaita:dark
exec /usr/bin/firefox "$@"
