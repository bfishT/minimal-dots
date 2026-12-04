#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""
Put the source image and the rebuilt render side by side (or overlaid) at equal width,
so structural drift is obvious at a glance.

  compare_png.py source.png render.png                 # stacked: source on top
  compare_png.py source.png render.png --overlay       # 50/50 blend, ghosting shows drift
  compare_png.py source.png render.png --width 1400 --out cmp.png
  compare_png.py a.png b.png --side                    # left/right instead of top/bottom
"""
import argparse
import sys

try:
    from PIL import Image, ImageChops
except ImportError:
    sys.exit("Pillow not available: use /home/zxf/.local/share/ppt-recon-venv/bin/python")


def main():
    p = argparse.ArgumentParser()
    p.add_argument("a")
    p.add_argument("b")
    p.add_argument("--width", type=int, default=1200)
    p.add_argument("--out", default="compare.png")
    p.add_argument("--side", action="store_true", help="left/right instead of stacked")
    p.add_argument("--overlay", action="store_true", help="50/50 blend on top of each other")
    p.add_argument("--gap", type=int, default=12)
    a = p.parse_args()

    ia, ib = Image.open(a.a).convert("RGB"), Image.open(a.b).convert("RGB")

    if a.overlay:
        w = a.width
        ia = ia.resize((w, round(w * ia.height / ia.width)), Image.LANCZOS)
        ib = ib.resize((w, round(w * ib.height / ib.width)), Image.LANCZOS)
        if ia.size != ib.size:
            h = max(ia.height, ib.height)
            canvas = (w, h)
            na = Image.new("RGB", canvas, "white"); na.paste(ia, (0, 0)); ia = na
            nb = Image.new("RGB", canvas, "white"); nb.paste(ib, (0, 0)); ib = nb
        Image.blend(ia, ib, 0.5).save(a.out)
        print("saved:", a.out)
        return

    ia = ia.resize((a.width, round(a.width * ia.height / ia.width)), Image.LANCZOS)
    ib = ib.resize((a.width, round(a.width * ib.height / ib.width)), Image.LANCZOS)
    if a.side:
        canvas = Image.new("RGB", (ia.width + a.gap + ib.width, max(ia.height, ib.height)), "#666666")
        canvas.paste(ia, (0, 0)); canvas.paste(ib, (ia.width + a.gap, 0))
    else:
        canvas = Image.new("RGB", (ia.width, ia.height + a.gap + ib.height), "#666666")
        canvas.paste(ia, (0, 0)); canvas.paste(ib, (0, ia.height + a.gap))
    canvas.save(a.out)
    print("saved:", a.out, canvas.size)


if __name__ == "__main__":
    main()
