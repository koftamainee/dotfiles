#!/usr/bin/env python3
"""Apply a wallpaper palette to the desktop configs while keeping their layout."""
import argparse
import colorsys
import hashlib
import fcntl
import json
import os
from pathlib import Path
import re
import shutil
import subprocess
import tempfile

HOME = Path.home()
CONFIG = Path(os.environ.get("XDG_CONFIG_HOME", HOME / ".config"))
WALLUST = Path(__file__).resolve().parent
REFERENCE = "a2849063bf8249569e94885145893c0dfea6ca4f1e58b0e732a75eb62dee891a"
BASE = {
    "background": "#0a0a0a", "foreground": "#e8e4da", "surface": "#1a1414",
    "muted": "#8a9490", "accent": "#c81e2e", "red": "#e0262e",
    "alert": "#ff2d3a", "deep": "#7a0f1a", "teal": "#3ec9b0",
    "mint": "#7fe0cc", "blue": "#5ba3c9", "sky": "#80bfdd",
    "purple": "#b87aaa", "lilac": "#d4a0c8", "silver": "#c8c8c8",
    "gold": "#d0a46e", "glass": "#0d0c0f", "selection": "#a8243d",
    "rim": "#f16a76", "focus": "#7fc8ff", "focus_inactive": "#505050",
}


def rgb(value):
    return tuple(int(value[i:i + 2], 16) / 255 for i in (1, 3, 5))


def hex_color(values):
    return "#" + "".join(f"{round(value * 255):02x}" for value in values)


def mix(a, b, amount):
    return hex_color(x + (y - x) * amount for x, y in zip(rgb(a), rgb(b)))


def extract(image):
    if shutil.which("wallust"):
        output = HOME / ".cache/wallust/dotfiles-colors.json"
        output.parent.mkdir(parents=True, exist_ok=True)
        output.unlink(missing_ok=True)
        subprocess.run([
            "wallust", "--quiet", "--config-file", str(WALLUST / "wallust.toml"),
            "--templates-dir", str(WALLUST / "templates"), "--skip-sequences", "run", str(image),
        ], check=True)
        return json.loads(output.read_text()), "wallust"
    if shutil.which("magick"):
        result = subprocess.check_output([
            "magick", f"{image}[0]", "-resize", "128x128", "-colors", "16",
            "-depth", "8", "-unique-colors", "txt:-",
        ], text=True)
        return re.findall(r"#[0-9a-fA-F]{6}\b", result), "ImageMagick"
    raise RuntimeError("Install Wallust or ImageMagick to extract wallpaper colors.")


def palette(image, colors):
    with image.open("rb") as handle:
        if hashlib.file_digest(handle, "sha256").hexdigest() == REFERENCE:
            return BASE.copy()
    chromatic = [
        (color, *colorsys.rgb_to_hls(*rgb(color))) for color in colors
        if re.fullmatch(r"#[0-9a-fA-F]{6}", color)
    ]
    chromatic = [(color, hue, light, sat) for color, hue, light, sat in chromatic
                 if 0.18 < light < 0.84 and sat > 0.16]
    colors = BASE.copy()
    if chromatic:
        dark = min(chromatic, key=lambda item: item[2])[0]
        light = max(chromatic, key=lambda item: item[2])[0]
        colors["background"] = mix(BASE["background"], dark, 0.055)
        colors["foreground"] = mix(BASE["foreground"], light, 0.10)
        colors["silver"] = mix(BASE["silver"], light, 0.08)
    if not chromatic:
        return colors
    for name, base in BASE.items():
        hue, light, saturation = colorsys.rgb_to_hls(*rgb(base))
        if name in {"background", "foreground", "silver", "muted", "focus_inactive"}:
            continue
        nearest = min(chromatic, key=lambda item: (
            min(abs(item[1] - hue), 1 - abs(item[1] - hue))
            + 0.20 * abs(item[2] - light) + 0.08 * (1 - item[3])
        ))
        shift = (nearest[1] - hue + 0.5) % 1 - 0.5
        hue = (hue + 0.72 * shift) % 1
        saturation = 0.78 * saturation + 0.22 * nearest[3]
        colors[name] = hex_color(colorsys.hls_to_rgb(hue, light, saturation))
    return colors


def write(path, text):
    if path.exists() and path.read_text() == text and not path.is_symlink():
        return
    path.parent.mkdir(parents=True, exist_ok=True)
    with tempfile.NamedTemporaryFile(dir=path.parent, mode="w", delete=False) as buffer:
        temp = Path(buffer.name)
        buffer.write(text)
    try:
        temp.chmod(path.stat().st_mode & 0o777 if path.exists() and not path.is_symlink() else 0o644)
        temp.replace(path)
    finally:
        temp.unlink(missing_ok=True)


def update(path, transform):
    if path.is_file():
        write(path, transform(path.read_text()))


def render(c):
    surfaces = [mix(c["background"], c["foreground"], weight) for weight in (0.04, 0.08, 0.13, 0.21)]
    c = dict(c, panel=surfaces[0], elevated=surfaces[1], button=surfaces[2], border=surfaces[3])

    css = "".join(f"@define-color wallust_{role} {value};\n" for role, value in c.items())
    write(CONFIG / "waybar/wallust.css", css)
    write(CONFIG / "quickshell/glass-launcher/palette.js",
          ".pragma library\n" + "".join(f'var {role} = "{value}";\n' for role, value in c.items()))

    lock_roles = {
        "base": ("background", "ff"), "ink": ("foreground", "ff"),
        "rim": ("rim", "a0"), "glass": ("glass", "d8"),
        "accent": ("teal", "ff"), "error": ("alert", "ff"),
    }
    write(CONFIG / "hypr/wallust-lock.conf", "".join(
        f"${name} = rgba({c[role][1:]}{alpha})\n" for name, (role, alpha) in lock_roles.items()
    ))

    term_roles = "background accent teal red blue purple deep silver surface alert mint muted sky lilac accent foreground".split()
    terminal = "\n".join(f"palette = {idx}={c[role]}" for idx, role in enumerate(term_roles))
    write(CONFIG / "ghostty/wallust.conf", f"""background = {c['background']}
foreground = {c['foreground']}
selection-background = {c['accent']}
selection-foreground = {c['foreground']}
cursor-color = {c['red']}
cursor-text = {c['background']}
{terminal}
""")

    def niri(source):
        replacements = {
            "active-color": c["focus"],
            "inactive-color": c["surface"],
            "urgent-color": c["red"],
        }
        depth = 0
        block = ""
        lines = []
        for line in source.splitlines(keepends=True):
            stripped = line.strip()
            if stripped.startswith(("focus-ring {", "border {")) and depth == 1:
                block = stripped.split()[0]
            if block and depth == 2:
                key = stripped.split()[0] if stripped else ""
                if key in replacements:
                    color = c["focus_inactive"] if block == "focus-ring" and key == "inactive-color" else replacements[key]
                    line = re.sub(r"#[0-9a-fA-F]{6}(?=\")", color, line)
                if key == "active-gradient" and block == "border":
                    line = re.sub(r'from="#[0-9a-fA-F]{6}" to="#[0-9a-fA-F]{6}"',
                                  f'from="{c["deep"]}" to="{c["accent"]}"', line)
            if not stripped.startswith("//"):
                depth += line.count("{") - line.count("}")
            if depth < 2:
                block = ""
            lines.append(line)
        return "".join(lines)

    update(CONFIG / "niri/config.kdl", niri)

    def mako(source):
        section = ""
        lines = []
        for line in source.splitlines(keepends=True):
            if line.startswith("["):
                section = line.strip()
            if line.startswith("border-color="):
                role = (
                    "alert" if "critical" in section else
                    "teal" if "low" in section else "accent"
                )
                line = f"border-color={c[role]}\n"
            elif line.startswith("background-color="):
                line = f"background-color={c['background']}\n"
            elif line.startswith("text-color="):
                line = f"text-color={c['foreground']}\n"
            lines.append(line)
        return "".join(lines)

    update(CONFIG / "mako/config", mako)
    gradient = [mix(c["background"], c["accent"], t) for t in (0.12, 0.12, 0.32, 0.84)]
    update(CONFIG / "cava/config", lambda text: re.sub(
        r"(?m)^(gradient_color_([1-4])\s*=\s*)'#[0-9a-fA-F]{6}'",
        lambda match: f"{match[1]}'{gradient[int(match[2]) - 1]}'", text))

    gtk_roles = {
        "theme_bg_color": "surface", "theme_fg_color": "foreground", "theme_base_color": "background",
        "theme_text_color": "foreground", "theme_selected_bg_color": "accent",
        "theme_selected_fg_color": "foreground", "theme_unfocused_selected_bg_color": "deep",
        "accent_color": "rim", "accent_bg_color": "accent", "accent_fg_color": "foreground",
        "window_bg_color": "surface", "window_fg_color": "foreground", "view_bg_color": "background",
        "view_fg_color": "foreground", "card_bg_color": "elevated", "card_fg_color": "foreground",
        "headerbar_bg_color": "panel", "headerbar_fg_color": "foreground",
        "warning_color": "gold", "error_color": "alert", "success_color": "teal",
    }
    gtk_css = "".join(f"@define-color {key} {c[role]};\n" for key, role in gtk_roles.items())
    for version in ("gtk-3.0", "gtk-4.0"):
        write(CONFIG / version / "wallust.css", gtk_css)

    qt_roles = ("foreground button silver border panel background foreground foreground foreground "
                "background surface background accent foreground sky lilac elevated background background "
                "foreground muted rim").split()
    qt = "[ColorScheme]\n"
    for state in ("active", "disabled", "inactive"):
        roles = [("muted" if role == "foreground" else role) if state == "disabled" else role for role in qt_roles]
        qt += f"{state}_colors=" + ", ".join("#ff" + c[role][1:] for role in roles) + "\n"
    for version in ("qt5ct", "qt6ct"):
        write(CONFIG / version / "colors/wallust.conf", qt)
        update(CONFIG / version / f"{version}.conf", lambda text: re.sub(
            r"(?m)^color_scheme_path=.*$", f"color_scheme_path={CONFIG / version / 'colors/wallust.conf'}", text))

    vim_roles = {
        "black": "background", "bg0": "background", "bg1": "surface", "bg2": "panel",
        "bg3": "elevated", "bg4": "border", "bg5": "button", "fg": "foreground",
        "red": "rim", "orange": "gold", "yellow": "gold", "green": "mint",
        "blue": "sky", "cyan": "teal", "purple": "lilac", "grey": "muted",
        "bg_red": "rim", "bg_green": "mint", "bg_blue": "sky",
        "diff_red": "deep", "diff_green": "teal", "diff_blue": "blue",
        "diff_add": "panel", "diff_change": "elevated", "diff_delete": "surface", "diff_text": "surface",
    }
    vim = "return {\n" + "".join(f'  {key} = "{c[role]}",\n' for key, role in vim_roles.items()) + "}\n"
    write(CONFIG / "nvim/lua/wallust_palette.lua", vim)

    write(CONFIG / "tmux/wallust.conf", f"""set -g status-style 'bg={c['surface']},fg={c['foreground']}'
set -g window-status-current-style 'fg={c['rim']},bold'
set -g pane-border-style 'fg={c['border']}'
set -g pane-active-border-style 'fg={c['accent']}'
set -g message-style 'bg={c['surface']},fg={c['foreground']}'
""")
    logos = {"1": "foreground", "2": "accent"}
    update(CONFIG / "fastfetch/config-compact.jsonc", lambda text: re.sub(
        r'(?m)^([ \t]*"([12])"\s*:\s*)"[^"]+"',
        lambda match: f'{match[1]}"{c[logos[match[2]]]}"', text, count=2))
    for config in (CONFIG / "fastfetch").glob("*.jsonc"):
        update(config, lambda text: re.sub(
            r'("keyColor"\s*:\s*)"[^"]+"(,?\s*// wallust:(\w+))',
            lambda match: f'{match[1]}"{c[match[3]]}"{match[2]}', text))


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("wallpaper", type=Path)
    args = parser.parse_args()
    image = args.wallpaper.resolve(strict=True)
    lock_path = Path(os.environ.get("XDG_CACHE_HOME", HOME / ".cache")) / "wallust/dotfiles.lock"
    lock_path.parent.mkdir(parents=True, exist_ok=True)
    with lock_path.open("a") as lock:
        fcntl.flock(lock, fcntl.LOCK_EX)
        colors, backend = extract(image)
        if not colors:
            raise RuntimeError(f"{backend} returned an empty palette.")
        render(palette(image, colors))
    print(f"Applied wallpaper palette using {backend}.")


if __name__ == "__main__":
    main()
