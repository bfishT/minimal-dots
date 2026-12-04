#!/usr/bin/env python3
"""Render a 1:1 PNG preview of the proposed bar layout.

Not part of the shell; it exists so the layout can be judged (and tuned)
before/while the QML is written. Run:  python3 mockup.py [out.png]
"""
import json
import os
import subprocess
import sys

from PIL import Image, ImageDraw, ImageFilter, ImageFont

HOME = os.path.expanduser("~")
PAL = json.load(open(os.path.join(HOME, ".cache/quickshell/palette.json")))
FONT = "/usr/share/fonts/TTF/JetBrainsMonoNerdFont-Regular.ttf"
FONT_B = "/usr/share/fonts/TTF/JetBrainsMonoNerdFont-Bold.ttf"
W, H = 1920, 1080

# ---- design tokens (mirror of Theme.qml) -------------------------------------
BAR_H = 34
MARGIN = 8
GAP = 8
RADIUS = 12
PAD_X = 12
SPACING = 11
FS = 13
FS_SMALL = 11
FS_TINY = 10
FS_CLOCK = 15

LOGO = "\uf303"
POWER = "\uf011"
NET = "\uf1eb"
VOL = "\uf028"
BATT = "\uf57a"
CPU = "\uf2db"
MEM = "\uf0c9"
EYE = "\uf06e"
TRAY = ["\uf17c", "\uf09b", "\uf10b"]


def c(name, alpha=1.0):
    e = PAL["colors"][name]
    r, g, b = e["rgb"]
    return (r, g, b, int(255 * e["a"] * alpha))


def bg_image():
    wall = PAL["wallpaper"]
    tmp = "/tmp/_mock_bg.png"
    subprocess.run(
        ["magick", wall, "-resize", f"{W}x{H}^", "-gravity", "center",
         "-extent", f"{W}x{H}", "-modulate", "85,105,100", tmp],
        check=True,
    )
    return Image.open(tmp).convert("RGBA")


class Item:
    def __init__(self, icon="", text="", icon_size=FS, text_size=FS_SMALL,
                 icon_color=None, text_color=None, gap=4, weight=1.0):
        self.icon = icon
        self.text = text
        self.fi = ImageFont.truetype(FONT, icon_size) if icon else None
        self.ft = ImageFont.truetype(FONT, text_size) if text else None
        self.iw = self.fi.getbbox(icon)[2] if icon else 0
        self.tw = self.ft.getbbox(text)[2] if text else 0
        self.icon_color = icon_color or c("foreground")
        self.text_color = text_color or c("foreground")
        self.gap = gap
        self.weight = weight
        self.w = self.iw + (gap + self.tw if text else 0)


class Dot:
    """Workspace indicator: a small dot, larger and accent-coloured when active.

    Deliberately *not* a filled pill with a glyph inside: on a wallpaper whose
    accent lands on red, a solid accent blob reads as an error badge.
    """

    def __init__(self, active=False):
        self.active = active
        self.w = 10 if active else 6

    def draw(self, d, x, cy):
        if self.active:
            d.ellipse([x, cy - 5, x + 10, cy + 5], fill=c("accent"))
        else:
            d.ellipse([x, cy - 3, x + 6, cy + 3], fill=c("subtext"))


def row_width(items):
    total = 0
    for i, it in enumerate(items):
        total += it.w
        if i:
            total += SPACING
    return total + PAD_X * 2


def draw_items(d, items, x, y, height):
    cx = x + PAD_X
    cy = y + height / 2
    for i, it in enumerate(items):
        if i:
            cx += SPACING
        if isinstance(it, Dot):
            it.draw(d, cx, cy)
            cx += it.w
            continue
        d.text((cx, cy), it.icon, font=it.fi, fill=it.icon_color, anchor="lm")
        if it.text:
            d.text((cx + it.iw + it.gap, cy), it.text, font=it.ft,
                   fill=it.text_color, anchor="lm")
        cx += it.w


def capsule(d, x, y, items, w=None, h=BAR_H, fill=None):
    w = w or row_width(items)
    d.rounded_rectangle([x + 1, y + 5, x + w + 1, y + h + 6], radius=RADIUS,
                        fill=c("shadow"))
    d.rounded_rectangle([x, y, x + w, y + h], radius=RADIUS,
                        fill=fill or c("barBackground"),
                        outline=c("border"), width=1)
    # 1px inner top highlight
    d.rounded_rectangle([x + 1, y + 1, x + w - 1, y + 2], radius=RADIUS - 1,
                        fill=c("borderStrong")[:3] + (28,))
    draw_items(d, items, x, y, h)
    return w


def main(out):
    base = bg_image()
    layer = Image.new("RGBA", (W, H), (0, 0, 0, 0))
    d = ImageDraw.Draw(layer)

    # left: logo | workspaces | net
    left_items = [
        Item(LOGO, icon_size=15, icon_color=c("accent")),
        Dot(True), Dot(), Dot(), Dot(), Dot(),
        Item(NET, icon_size=13, icon_color=c("subtext")),
    ]
    # center: 12:34 周六
    center_items = [
        Item("12:34", icon_size=FS_CLOCK),
        Item("", "周六", text_size=FS_SMALL, text_color=c("subtext")),
    ]
    # right: tray | idle | vol | batt | power
    right_items = [Item(g, icon_size=13) for g in TRAY]
    right_items += [
        Item(EYE, icon_size=12, icon_color=c("faint")),
        Item(VOL, icon_size=13),
        Item(BATT, "86", icon_size=13, text_size=FS_TINY, gap=3,
             text_color=c("subtext")),
        Item(POWER, icon_size=14),
    ]

    lw, cw, rw = row_width(left_items), row_width(center_items), row_width(right_items)
    y = MARGIN
    xl = MARGIN
    xc = (W - cw) // 2
    xr = W - MARGIN - rw

    capsule(d, xl, y, left_items, lw)
    capsule(d, xc, y, center_items, cw)
    capsule(d, xr, y, right_items, rw)

    # ---- stats popup under the left capsule --------------------------------
    px, py = xl + 34, y + BAR_H + GAP + 6
    pw, ph = 244, 132
    d.rounded_rectangle([px + 1, py + 6, px + pw + 1, py + ph + 6], radius=RADIUS,
                        fill=c("shadow"))
    d.rounded_rectangle([px, py, px + pw, py + ph], radius=RADIUS,
                        fill=c("surface0"), outline=c("border"), width=1)
    f = ImageFont.truetype(FONT, FS)
    rows = [(CPU, "CPU", "12%", 0.12), (MEM, "MEM", "6.4 / 15.3 GB", 0.42),
            (NET, "wifi", "5 GHz", 0.86)]
    ry = py + 10
    for icon, label, value, frac in rows:
        cy = ry + 11
        d.text((px + 14, cy), icon, font=f, fill=c("accent"), anchor="lm")
        d.text((px + 36, cy), label, font=f, fill=c("subtext"), anchor="lm")
        d.text((px + pw - 14, cy), value, font=f, fill=c("foreground"), anchor="rm")
        d.rounded_rectangle([px + 14, cy + 8, px + pw - 14, cy + 11], radius=1.5,
                            fill=c("surface2"))
        d.rounded_rectangle([px + 14, cy + 8, px + 14 + (pw - 28) * frac, cy + 11],
                            radius=1.5, fill=c("accent"))
        ry += 36
    # footer hint
    d.text((px + 14, py + ph - 14), "click logo again to close",
           font=ImageFont.truetype(FONT, FS_TINY), fill=c("faint"))

    out_im = Image.alpha_composite(base, layer)

    # ---- legend -------------------------------------------------------------
    leg = Image.new("RGBA", (W, 92), (0, 0, 0, 0))
    dl = ImageDraw.Draw(leg)
    dl.rectangle([0, 0, W, 92], fill=(0, 0, 0, 150))
    fl = ImageFont.truetype(FONT, 12)
    fb = ImageFont.truetype(FONT_B, 12)
    lines = [
        (f"L  launcher(accent) | workspace dots (active = accent pill) | network icon"
         f"      width {lw}px", c("foreground")),
        (f"C  clock 15px + weekday 11px subtext                                             width {cw}px",
         c("foreground")),
        (f"R  tray | idle-inhibitor | volume | battery% | power                             width {rw}px",
         c("foreground")),
        (f"h={BAR_H}  r={RADIUS}  margin={MARGIN}  gap={GAP}  pad={PAD_X}  spacing={SPACING}"
         f"   hue={PAL['hue']:.0f}  mood={PAL['mood']:.2f}", c("subtext")),
    ]
    yy = 12
    for text, col in lines:
        dl.text((24, yy), text, font=fl, fill=col)
        yy += 20
    canvas = Image.new("RGBA", (W, H), (0, 0, 0, 0))
    canvas.paste(leg, (0, H - 92))
    out_im = Image.alpha_composite(out_im, canvas)
    out_im.convert("RGB").save(out)
    print("wrote", out, f"left={lw} center={cw} right={rw}")


if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else "/tmp/mockup.png")
