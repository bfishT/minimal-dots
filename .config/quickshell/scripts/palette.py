#!/usr/bin/env python3
"""Extract a tonal palette from the current wallpaper for the quickshell bar.

Usage:
    palette.py [wallpaper]     # no argument => ask swww, then fall back to
                               # ~/Pictures/current_wallpaper

Writes ~/.cache/quickshell/palette.json. The bar's Theme.qml watches that file
and re-derives every colour from it, so changing the wallpaper updates the bar
without restarting quickshell.

No Python dependencies: ImageMagick does the decoding, this file does the
colour maths (HSL only, no Material-You/HCT machinery).
"""

from __future__ import annotations

import colorsys
import json
import os
import re
import subprocess
import sys

OUT_DIR = os.path.expanduser("~/.cache/quickshell")
OUT = os.path.join(OUT_DIR, "palette.json")
FALLBACK = os.path.expanduser("~/Pictures/current_wallpaper")

# Hue used when the wallpaper is essentially grey (their old lavender accent).
NEUTRAL_HUE = 265.0

PIXEL_RE = re.compile(r"\((\d{1,3}),(\d{1,3}),(\d{1,3})")


def resolve_wallpaper(argv: list[str]) -> str | None:
    if len(argv) > 1 and os.path.isfile(argv[1]):
        return os.path.realpath(argv[1])

    # swww is what this machine uses to draw the wallpaper; ask it what is
    # actually on screen so `$mod+y` and manual `swww img` both stay in sync.
    try:
        query = subprocess.run(
            ["swww", "query"], capture_output=True, text=True, timeout=3
        ).stdout
        for line in query.splitlines():
            if "image:" not in line:
                continue
            candidate = line.split("image:", 1)[1].strip().split()[0]
            if os.path.isfile(candidate):
                return os.path.realpath(candidate)
    except (OSError, subprocess.SubprocessError, IndexError):
        pass

    if os.path.isfile(FALLBACK):
        return os.path.realpath(FALLBACK)
    return None


def read_pixels(wallpaper: str) -> list[tuple[float, float, float]]:
    """Downscale to 48px and return the pixels as HSL triples."""
    out = subprocess.run(
        ["magick", wallpaper, "-resize", "48x48", "-depth", "8", "txt:-"],
        capture_output=True,
        text=True,
        timeout=20,
        check=True,
    ).stdout

    pixels = []
    for match in PIXEL_RE.finditer(out):
        r, g, b = (int(v) / 255.0 for v in match.groups())
        pixels.append(colorsys.rgb_to_hls(r, g, b))
    return pixels


def pick_accent(pixels: list[tuple[float, float, float]]) -> tuple[float, float]:
    """Return (hue, vividness) of the most characterful colour in the image.

    Vivid, mid-lightness pixels win; mud and blown-out white lose. Hue is
    accumulated as a unit vector so two neighbouring hues reinforce instead of
    averaging into grey (that is what a naive RGB mean does).
    """
    best_score = 0.0
    best_hue = 0.0
    x = y = weight = 0.0

    for h, l, s in pixels:
        if s < 0.18 or l < 0.12 or l > 0.92:
            continue
        # Favour saturated pixels, punish anything near black or white.
        score = (s**1.7) * (1.0 - abs(l - 0.5) * 1.4)
        if score <= 0:
            continue
        if score > best_score:
            best_score = score
            best_hue = h
        angle = h * 2.0 * 3.141592653589793
        x += score * 0.35 * __import__("math").cos(angle)
        y += score * 0.35 * __import__("math").sin(angle)
        weight += score * 0.35

    if best_score < 0.06:
        return NEUTRAL_HUE, 0.0

    # Weighted circular mean, then pull 45% of the way toward the single most
    # vivid pixel's hue (the mean alone tends to drift toward the dominant
    # background wash).
    import math

    if weight > 0:
        mean_hue = (math.atan2(y, x) / (2.0 * math.pi)) % 1.0
    else:
        mean_hue = best_hue
    delta = ((best_hue - mean_hue + 0.5) % 1.0) - 0.5
    hue = (mean_hue + delta * 0.45) % 1.0
    return hue * 360.0, best_score


def rgba(entry: dict, alpha: float) -> str:
    """Hyprland wants "rgba(RRGGBBAA)" with 8 hex digits."""
    r, g, b = entry["rgb"]
    return f"rgba({r:02x}{g:02x}{b:02x}{round(alpha * 255):02x})"


def hsl(h: float, s: float, l: float, a: float = 1.0) -> dict:
    r, g, b = colorsys.hls_to_rgb((h % 360.0) / 360.0, l, s)
    return {
        "rgb": [round(r * 255), round(g * 255), round(b * 255)],
        "a": round(a, 3),
    }


def build(wallpaper: str | None) -> dict:
    if wallpaper is None:
        hue, vivid = NEUTRAL_HUE, 0.0
        pixels = []
    else:
        pixels = read_pixels(wallpaper)
        hue, vivid = pick_accent(pixels)

    # How colourful the wallpaper is, 0 = grey, 1 = as vivid as we allow.
    mood = min(1.0, vivid / 0.35)

    # Surfaces stay almost neutral. This is the important lesson from the
    # vivid-wallpaper preview: tinting the *background* with the wallpaper hue
    # makes the bar melt into a saturated wallpaper and turns the whole strip
    # brown/red. Only the accent carries the hue; the surfaces just need to be
    # reliably darker than whatever is behind them.
    surf_sat = 0.035 + 0.055 * mood

    return {
        "wallpaper": wallpaper,
        "hue": round(hue, 1),
        "mood": round(mood, 3),
        "colors": {
            # Surfaces: dark, barely tinted, mostly opaque. Opacity is what
            # buys contrast on a busy wallpaper.
            "barBackground": hsl(hue, surf_sat, 0.055, 0.88),
            "barBorder": hsl(hue, surf_sat * 1.4, 0.72, 0.16),
            "shadow": hsl(hue, 0.10, 0.02, 0.55),
            "surface0": hsl(hue, surf_sat * 1.2, 0.115, 0.97),
            "surface1": hsl(hue, surf_sat * 1.5, 0.185, 0.97),
            "surface2": hsl(hue, surf_sat * 1.7, 0.265, 0.97),
            # Text: near-neutral so the accent is the only saturated thing.
            "foreground": hsl(hue, 0.030 + 0.030 * mood, 0.945),
            "subtext": hsl(hue, 0.030 + 0.030 * mood, 0.660),
            "faint": hsl(hue, 0.030 + 0.030 * mood, 0.470),
            # Accent: the only place the wallpaper hue shows up at full strength.
            "accent": hsl(hue, 0.52 + 0.18 * mood, 0.700),
            "accentDim": hsl(hue, 0.40 + 0.16 * mood, 0.520),
            "activeBg": hsl(hue, 0.46 + 0.16 * mood, 0.540, 0.98),
            "activeFg": hsl(hue, 0.10, 0.975),
            # Hairline outline + 1px inner top highlight: what keeps a
            # translucent capsule from looking like a smudge.
            "border": hsl(hue, 0.10, 0.800, 0.13),
            "borderStrong": hsl(hue, 0.14, 0.900, 0.24),
            # Semantic colours stay recognisable, so these keep their own hue
            # regardless of the wallpaper. If the accent happens to be red too,
            # the surrounding context (a battery glyph vs. an active pill) is
            # what disambiguates; recolouring "critical" green would be worse.
            "warning": hsl(40.0, 0.66, 0.630),
            "critical": hsl(2.0, 0.78, 0.660),
        },
        # Window borders, pre-formatted for Hyprland (rgba(RRGGBBAA)).
        # Kept as strings because that is the only shape hyprctl accepts and
        # doing the formatting here avoids a second parsing step in shell.
        "hypr": {
            "active": [
                rgba(hsl(hue, 0.55 + 0.20 * mood, 0.700), 0xEE / 255),
                rgba(hsl(hue, 0.42 + 0.16 * mood, 0.560), 0xAA / 255),
            ],
            "inactive": rgba(hsl(hue, surf_sat * 1.5, 0.215, 0.92), 0xAA / 255),
        },
    }


def main(argv: list[str]) -> int:
    wallpaper = resolve_wallpaper(argv)
    try:
        palette = build(wallpaper)
    except (subprocess.SubprocessError, FileNotFoundError) as exc:
        print(f"palette: could not read wallpaper: {exc}", file=sys.stderr)
        return 1

    os.makedirs(OUT_DIR, exist_ok=True)
    # Written in place, NOT via a tmp file + os.replace().
    #
    # The shell watches this file (Quickshell FileView / inotify) and an atomic
    # rename swaps the inode, which silently kills the watch: the first wallpaper
    # change was picked up and every later one was ignored. Truncating and
    # rewriting keeps the same inode, so the watch survives. A reader can in
    # principle catch a half-written file; Theme.reload() keeps the last good
    # palette when JSON.parse fails, so that is harmless.
    with open(OUT, "w", encoding="utf-8") as handle:
        json.dump(palette, handle, indent=2)
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv))
