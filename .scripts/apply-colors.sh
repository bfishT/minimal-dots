#!/usr/bin/env bash
# Push the palette's window-border colours into Hyprland.
#
# Called by ~/.scripts/wallpaper.sh after palette.py runs, and once at login so
# the borders match the wallpaper from the start.
#
# Why hyprctl eval: this config uses Hyprland's new (Lua) parser, where
# `hyprctl keyword general:col.active_border ...` refuses with "keyword can't
# work with non-legacy parsers".
set -euo pipefail

palette="$HOME/.cache/quickshell/palette.json"
[ -f "$palette" ] || exit 0

cmd="$(python3 - "$palette" <<'PY'
import json
import sys

path = sys.argv[1]
try:
    with open(path, encoding="utf-8") as handle:
        data = json.load(handle)
except (OSError, json.JSONDecodeError):
    sys.exit(1)

hypr = data.get("hypr") or {}
active = hypr.get("active") or []
if len(active) < 2:
    sys.exit(1)
inactive = hypr.get("inactive") or "rgba(47464faa)"

# Follow the wallpaper hue so the gradient angle sweeps on every switch.
# hyprland.lua runs `borderangle` with style "once", which animates exactly
# this angle change (and only this change - "loop" would repaint every frame).
try:
    angle = round(float(data.get("hue"))) % 360
except (TypeError, ValueError):
    angle = 45

print(
    'hl.config({ general = { '
    '["col.active_border"] = { colors = { "%s", "%s" }, angle = %d }, '
    '["col.inactive_border"] = "%s" } })' % (active[0], active[1], angle, inactive)
)
PY
)" || exit 0

[ -n "$cmd" ] && hyprctl eval "$cmd" >/dev/null
