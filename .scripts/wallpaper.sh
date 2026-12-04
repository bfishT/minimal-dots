#!/usr/bin/env bash
# Set a wallpaper (random from WALLPAPER_DIR, or $1) and retint the bar.
#
#   wallpaper.sh                  random wallpaper, no transition
#   wallpaper.sh <path>           that wallpaper, no transition
#   wallpaper.sh <path> fade      that wallpaper, fade transition
#
# Bindings (hyprland.lua):
#     mainMod + Y        -> qs ipc call popups wallpapers   (picker)
#     mainMod + SHIFT+Y  -> ~/.scripts/wallpaper.sh         (random)
#
# Keeps ~/Pictures/current_wallpaper in sync because hyprlock reads it.
set -euo pipefail

dir="${WALLPAPER_DIR:-$HOME/Pictures/Wallpapers}"
palette="$HOME/.config/quickshell/scripts/palette.py"

transition="${2:-none}"

if [ $# -gt 0 ]; then
	wall="$1"
else
	wall="$(find "$dir" -maxdepth 1 -type f \
		\( -iname '*.jpg' -o -iname '*.jpeg' -o -iname '*.png' \
		-o -iname '*.webp' -o -iname '*.avif' \) | shuf -n 1)"
fi

if [ -z "$wall" ] || [ ! -f "$wall" ]; then
	echo "wallpaper: no image found in $dir" >&2
	exit 1
fi

swww img "$wall" --transition-type "$transition" --transition-duration 0.7
ln -sfn "$wall" "$HOME/Pictures/current_wallpaper"

# Regenerating the palette is what makes the bar pick up the new colours;
# quickshell watches ~/.cache/quickshell/palette.json.
python3 "$palette" "$wall"

# Tell the shell to re-read the palette. Explicit beats relying on a file watch.
qs ipc call popups palette >/dev/null 2>&1 || true

# And push the matching window-border colours into Hyprland.
"$HOME/.scripts/apply-colors.sh" || true
