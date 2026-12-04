#!/usr/bin/env python3
"""Render candidate bar layouts side by side, 1:1, with the real palette.

Design iteration tool: no QML, no config reload. Every variant is drawn with the
same palette.json the shell uses, the same font and the same metrics as
Theme.qml, so what you see is what the layout would look like.

    python3 preview.py [out.png]
"""
import json
import os
import re
import subprocess
import sys

from PIL import Image, ImageDraw, ImageFilter, ImageFont

HOME = os.path.expanduser("~")
PAL = json.load(open(os.path.join(HOME, ".cache/quickshell/palette.json")))
FONT = "/usr/share/fonts/TTF/JetBrainsMonoNerdFont-Regular.ttf"
# Qt falls back to a system CJK font in the real shell; PIL does not, so CJK
# runs are drawn with an explicit fallback here.
CJK_FONT = "/usr/share/fonts/noto-cjk/NotoSansCJK-Regular.ttc"
CJK_RE = re.compile(r"[\u3000-\u9fff\uff00-\uffef]")
W = 1920

# ---- tokens (mirror Theme.qml) ----------------------------------------------
# Overridable so the same layout can be rendered at several heights:
#   BAR_H=40 FS=14 FS_CLOCK=17 RADIUS=14 python3 preview.py out.png
def _envi(name, default):
    return int(os.environ.get(name, default))


BAR_H = _envi("BAR_H", 34)
MARGIN = _envi("MARGIN", 4)
RADIUS = _envi("RADIUS", 12)
PAD_X = _envi("PAD_X", 12)
SPACING = _envi("SPACING", 11)
GROUP_GAP = 18
FS = _envi("FS", 13)
FS_SMALL = _envi("FS_SMALL", 11)
FS_TINY = _envi("FS_TINY", 10)
FS_CLOCK = _envi("FS_CLOCK", 15)

LOGO = "\uf303"
POWER = "\uf011"
WIFI = "\uf1eb"
VOL = "\uf028"
BULB = "\uf0eb"
BATT = "\uf0e7"
EYE = "\uf06e"
TRAY = ["\uf17c", "\uf09b", "\uf10b", "\uf1d3", "\uf232"]
TITLE = "π - dynamic-page-refac"
PLAYER = "\u25b6 伊藤由奈 - Pureeyes"
CLOCK_T = "16:43"
CLOCK_D = "周日"


def c(name, alpha=1.0):
    e = PAL["colors"][name]
    r, g, b = e["rgb"]
    return (r, g, b, int(255 * e["a"] * alpha))


class Item:
    """One capsule item: optional glyph + optional label."""

    def __init__(self, icon="", text="", icon_size=FS, text_size=FS_TINY,
                 color=None, text_color=None, gap=4):
        self.icon = icon
        self.text = text
        self.fi = ImageFont.truetype(FONT, icon_size) if icon else None
        base = CJK_FONT if (text and CJK_RE.search(text)) else FONT
        self.ft = ImageFont.truetype(base, text_size) if text else None
        self.iw = self.fi.getbbox(icon)[2] if icon else 0
        self.tw = self.ft.getbbox(text)[2] if text else 0
        self.color = color or c("foreground")
        self.text_color = text_color or c("subtext")
        self.gap = gap
        self.w = self.iw + (gap + self.tw if text else 0)


def dots(active=0, n=5):
    """Workspace dots drawn as items so widths match the real module."""
    out = []
    for i in range(n):
        d = Item()
        d.is_dot = True
        d.on = (i == active)
        d.w = 10 if d.on else 6
        out.append(d)
    return out


def row_width(items, spacing=SPACING):
    total = 0
    for i, it in enumerate(items):
        if i:
            total += spacing
        total += it.w
    return total


def draw_items(d, items, x, cy, spacing=SPACING):
    cx = x
    for i, it in enumerate(items):
        if i:
            cx += spacing
        if getattr(it, "is_dot", False):
            if it.on:
                d.ellipse([cx, cy - 5, cx + 10, cy + 5], fill=c("accent"))
            else:
                d.ellipse([cx, cy - 3, cx + 6, cy + 3], fill=c("subtext"))
        else:
            d.text((cx, cy), it.icon, font=it.fi, fill=it.color, anchor="lm")
            if it.text:
                d.text((cx + it.iw + it.gap, cy), it.text, font=it.ft,
                       fill=it.text_color, anchor="lm")
        cx += it.w


def capsule(d, x, y, items, w=None, h=BAR_H, fill=None, spacing=SPACING,
            pad=PAD_X, radius=RADIUS, shadow=True):
    w = w if w is not None else row_width(items, spacing) + pad * 2
    if shadow:
        d.rounded_rectangle([x + 1, y + 5, x + w + 1, y + h + 6], radius=radius,
                            fill=c("shadow"))
    d.rounded_rectangle([x, y, x + w, y + h], radius=radius,
                        fill=fill or c("barBackground"),
                        outline=c("barBorder"), width=1)
    d.rounded_rectangle([x + 1, y + 1, x + w - 1, y + 2], radius=radius - 1,
                        fill=c("borderStrong")[:3] + (26,))
    draw_items(d, items, x + pad, y + h / 2, spacing)
    return w


def strip(w=W):
    """Wallpaper strip to draw the variants on."""
    tmp = "/tmp/_preview_bg.png"
    subprocess.run(["magick", PAL["wallpaper"], "-resize", f"{w}x400^",
                    "-gravity", "center", "-extent", f"{w}x400",
                    "-modulate", "85,105,100", tmp], check=True)
    return Image.open(tmp).convert("RGBA")


# ---- the four candidates -----------------------------------------------------
LEFT_ITEMS = [Item(LOGO, icon_size=15, color=c("accent"))] + dots() + [
    Item(text=TITLE, text_size=FS_SMALL, text_color=c("subtext")),
    Item(text=PLAYER, text_size=FS_SMALL, text_color=c("foreground")),
]

CLOCK_ITEMS = [Item(text=CLOCK_T, text_size=FS_CLOCK, text_color=c("foreground")),
               Item(text=CLOCK_D, text_size=FS_SMALL, text_color=c("subtext"))]

RIGHT_ITEMS = [Item(g, icon_size=13) for g in TRAY] + [
    Item(WIFI, icon_size=13, color=c("subtext")),
    Item(VOL, "24", icon_size=13),
    Item(BULB, "100", icon_size=13),
    Item(BATT, "100", icon_size=13),
    Item(EYE, icon_size=13, color=c("accent")),
    Item(POWER, icon_size=14),
]


def variant_a(d, y):
    """Three spread capsules — today's layout."""
    capsule(d, MARGIN, y, LEFT_ITEMS)
    cw = row_width(CLOCK_ITEMS) + PAD_X * 2
    capsule(d, (W - cw) // 2, y, CLOCK_ITEMS)
    rw = row_width(RIGHT_ITEMS) + PAD_X * 2
    capsule(d, W - MARGIN - rw, y, RIGHT_ITEMS)


def variant_b(d, y):
    """Two capsules: clock becomes the first item of the right one."""
    capsule(d, MARGIN, y, LEFT_ITEMS)
    items = CLOCK_ITEMS + RIGHT_ITEMS
    # a full group gap after the clock so it still reads as its own thing
    widths = row_width(items)
    rw = widths + PAD_X * 2 + (GROUP_GAP - SPACING)
    x = W - MARGIN - rw
    capsule(d, x, y, items, w=rw)
    # divider between clock and the rest
    dx = x + PAD_X + row_width(CLOCK_ITEMS) + (GROUP_GAP - SPACING) / 2
    d.rectangle([dx, y + 10, dx + 1, y + BAR_H - 10], fill=c("barBorder"))


def variant_c(d, y):
    """Left capsule stretches and ends in the clock; right one is status only.

    Filling the stretched capsule from end to end is the point: a widened
    capsule with a short run of content at its left edge just looks empty.
    """
    lw = int(W * 0.56)
    spacer = Item()
    spacer.w = lw - (row_width(LEFT_ITEMS + CLOCK_ITEMS) + PAD_X * 2
                     + SPACING * 2)
    capsule(d, MARGIN, y, LEFT_ITEMS + [spacer] + CLOCK_ITEMS, w=lw)
    rw = row_width(RIGHT_ITEMS) + PAD_X * 2
    capsule(d, W - MARGIN - rw, y, RIGHT_ITEMS)


def variant_d(d, y):
    """No background at all: content sits on the wallpaper (end-4 style)."""
    cy = y + BAR_H / 2
    draw_items(d, LEFT_ITEMS, MARGIN + 6, cy, spacing=SPACING + 4)
    cw = row_width(CLOCK_ITEMS)
    draw_items(d, CLOCK_ITEMS, (W - cw) // 2, cy, spacing=7)
    rw = row_width(RIGHT_ITEMS)
    draw_items(d, RIGHT_ITEMS, W - MARGIN - 10 - rw, cy)


VARIANTS = [
    ("A  三胶囊（现状）", variant_a),
    ("B  两胶囊，时钟并入右侧", variant_b),
    ("C  两胶囊，两侧拉宽", variant_c),
    ("D  无背景，密排（end-4 风）", variant_d),
]

if os.environ.get("ONLY_A"):
    VARIANTS = [("A", variant_a)]


def main(out):
    base = strip()
    cell_h = BAR_H + 24
    sheet = Image.new("RGBA", (W, cell_h * len(VARIANTS)), (0, 0, 0, 255))
    fl = ImageFont.truetype(CJK_FONT, 12)

    for i, (label, fn) in enumerate(VARIANTS):
        top = i * cell_h
        bg = base.crop((0, 0, W, BAR_H)).copy()
        layer = Image.new("RGBA", (W, BAR_H), (0, 0, 0, 0))
        d = ImageDraw.Draw(layer)
        fn(d, 0)
        img = Image.alpha_composite(bg, layer)
        sheet.paste(img, (0, top))
        ImageDraw.Draw(sheet).text((MARGIN + 4, top + BAR_H + 5), label, font=fl,
                                   fill=(220, 220, 225, 255))

    sheet.convert("RGB").save(out)
    print("wrote", out, f"{W}x{cell_h * len(VARIANTS)}")


if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else "/tmp/previews.png")
