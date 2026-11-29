#!/usr/bin/env bash
set -euo pipefail

packages=(
    base-devel curl git jq psmisc cmake ninja pkgconf
    hyprwayland-scanner hyprlang hyprutils hyprgraphics wayland wayland-protocols
    libglvnd libxkbcommon cairo pango libdrm mesa sdbus-cpp pam
    niri xwayland-satellite waybar quickshell qt6-shadertools
    xdg-desktop-portal xdg-desktop-portal-gnome xdg-desktop-portal-gtk
    polkit-gnome gnome-keyring awww mako libnotify swayidle swaylock
    wl-clipboard cliphist libqalculate brightnessctl playerctl
    pipewire pipewire-audio pipewire-pulse wireplumber sound-theme-freedesktop power-profiles-daemon
    ghostty nautilus blueman bluez bluez-utils pavucontrol firefox telegram-desktop steam
    qt5ct qt6ct kvantum kvantum-qt5 orchis-theme papirus-icon-theme
    adwaita-fonts inter-font ttf-firacode-nerd noto-fonts-cjk noto-fonts-emoji
    zsh zsh-autosuggestions zsh-syntax-highlighting tmux fzf
    bat direnv dust eza fastfetch fd procs ripgrep starship tree zoxide lazygit
    emacs neovim tree-sitter-cli go clang python gopls
)

if ! pacman-conf --repo-list | grep -Fx multilib >/dev/null; then
    sudo cp --backup=numbered /etc/pacman.conf /etc/pacman.conf.dotfiles-backup
    printf '\n[multilib]\nInclude = /etc/pacman.d/mirrorlist\n' | sudo tee -a /etc/pacman.conf >/dev/null
fi
sudo pacman -Syu --needed "${packages[@]}"
