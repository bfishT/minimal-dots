#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""
Measure a slide/diagram image before rebuilding it as native PPTX shapes.

"Measure, don't guess": this prints the numbers you actually need — canvas aspect,
palette, fill-run boundaries (cell/row geometry) and text bounding boxes with an
estimated font size in pt.

Examples
--------
  probe_image.py src.png                          # size + dominant colours
  probe_image.py src.png --runs y=60              # horizontal fill runs on scanline y=60
  probe_image.py src.png --runs x=120 --canvas-mm 220
  probe_image.py src.png --bbox 80 20 360 40 --chars 8     # text bbox -> font pt
  probe_image.py src.png --crop 60 4 140 46 --zoom 6 --out corner.png
  probe_image.py src.png --palette-box 20 20 200 120       # palette of a region only

Requires Pillow (+ numpy for --runs / --bbox). Runs in the ppt-recon venv.
"""
import argparse
import sys
try:
    from PIL import Image
except ImportError:
    sys.exit("Pillow not available: use /home/zxf/.local/share/ppt-recon-venv/bin/python")

MM_PER_PT = 0.3528


def hexc(c):
    return "#%02X%02X%02X" % c[:3]


def dominant(im, box, n=6, min_share=0.005):
    reg = im.crop(box).convert("RGB")
    total = reg.width * reg.height
    # getcolors is the non-deprecated replacement for Counter(getdata())
    pairs = reg.getcolors(maxcolors=1 << 22) or []
    out = []
    for k, color in sorted(pairs, reverse=True)[:40]:
        if k / total < min_share:
            break
        if any(sum(abs(a - b) for a, b in zip(color, c)) < 24 for c, _ in out):
            continue
        out.append((color, k))
        if len(out) >= n:
            break
    return [(hexc(c), round(k / total * 100, 1)) for c, k in out]


def runs(mask_row, min_len=6, gap_tol=2):
    """Contiguous True runs, tolerating tiny holes (text inside fills)."""
    out, start, holes = [], None, 0
    for i, v in enumerate(list(mask_row) + [False]):
        if v:
            if start is None:
                start = i
            holes = 0
        elif start is not None:
            holes += 1
            if holes > gap_tol:
                if i - holes - start + 1 >= min_len:
                    out.append((start, i - holes))
                start, holes = None, 0
    return out


def color_runs(im, axis, index, tol=12, min_len=6):
    """Report runs of 'flat colour' along a scanline: (x0, x1, colour)."""
    import numpy as np
    a = np.asarray(im.convert("RGB")).astype(int)
    line = a[index, :, :] if axis == "y" else a[:, index, :]
    res = []
    i = 0
    while i < len(line):
        base = line[i]
        j = i + 1
        while j < len(line) and np.abs(line[j] - base).max() <= tol:
            j += 1
        if j - i >= min_len and base.min() > 30:  # skip near-black text rows
            res.append((i, j - 1, hexc(tuple(base))))
        i = j
    return res


def text_bbox(im, box, thresh=120):
    import numpy as np
    a = np.asarray(im.crop(box).convert("L")).astype(int)
    ys, xs = np.nonzero(a < thresh)
    if len(xs) == 0:
        return None
    return (box[0] + int(xs.min()), box[0] + int(xs.max()),
            box[1] + int(ys.min()), box[1] + int(ys.max()))


def main():
    p = argparse.ArgumentParser()
    p.add_argument("image")
    p.add_argument("--runs", help="y=NN or x=NN : fill runs along that scanline")
    p.add_argument("--bbox", nargs=4, type=int, metavar=("X0", "Y0", "X1", "Y1"))
    p.add_argument("--chars", type=int, help="glyph count inside --bbox, to estimate font size")
    p.add_argument("--crop", nargs=4, type=int, metavar=("X0", "Y0", "X1", "Y1"))
    p.add_argument("--zoom", type=int, default=4)
    p.add_argument("--out", default="probe_crop.png")
    p.add_argument("--palette-box", nargs=4, type=int)
    p.add_argument("--canvas-mm", type=float, help="target canvas width in mm (for pt estimates)")
    a = p.parse_args()

    im = Image.open(a.image)
    W, H = im.size
    print(f"image: {a.image}")
    print(f"size:  {W} x {H} px   aspect {W / H:.4f}")
    if a.canvas_mm:
        print(f"scale: {a.canvas_mm / W:.5f} mm/px   (canvas {a.canvas_mm:.1f} x "
              f"{H * a.canvas_mm / W:.1f} mm)")

    box = tuple(a.palette_box) if a.palette_box else (0, 0, W, H)
    print("palette (share of region):")
    for c, pct in dominant(im, box):
        print(f"  {c}  {pct:5.1f}%")

    if a.runs:
        axis, idx = a.runs.split("=")
        axis, idx = axis.strip(), int(idx)
        if axis not in ("x", "y"):
            sys.exit("--runs expects y=NN or x=NN")
        print(f"flat-colour runs along {'row y' if axis == 'y' else 'column x'}={idx}:")
        for s, e, c in color_runs(im, axis, idx):
            mm = f"  ({s * a.canvas_mm / W:.1f}..{e * a.canvas_mm / W:.1f} mm)" if a.canvas_mm else ""
            print(f"  {s:4d}..{e:<4d} {c}{mm}")

    if a.bbox:
        bb = text_bbox(im, tuple(a.bbox))
        if not bb:
            print("bbox: no dark pixels found")
        else:
            x0, x1, y0, y1 = bb
            wpx, hpx = x1 - x0 + 1, y1 - y0 + 1
            print(f"text bbox: x {x0}..{x1}, y {y0}..{y1}  ({wpx}x{hpx} px)")
            if a.canvas_mm:
                mm_px = a.canvas_mm / W
                print(f"  size: {wpx * mm_px:.2f} x {hpx * mm_px:.2f} mm")
                if a.chars:
                    adv = wpx / a.chars * mm_px
                    print(f"  char advance: {adv:.3f} mm  ->  ~{adv / MM_PER_PT:.1f} pt (CJK)")
                cap = hpx * mm_px
                print(f"  cap height  {cap:.2f} mm  ->  ~{cap / 0.86 / MM_PER_PT:.1f} pt (CJK)")

    if a.crop:
        x0, y0, x1, y1 = a.crop
        reg = im.crop((x0, y0, x1, y1)).convert("RGB")
        reg = reg.resize((reg.width * a.zoom, reg.height * a.zoom), Image.LANCZOS)
        reg.save(a.out)
        print(f"crop saved: {a.out}  ({x1 - x0}x{y1 - y0} px at {a.zoom}x)")


if __name__ == "__main__":
    main()
