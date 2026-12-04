---
name: ppt-image-to-editable-ppt
description: Convert PPT slide screenshots, exported slide images, or AI-generated slide/diagram images into editable PowerPoint decks (and optionally mirror the same geometry to Typst). Use when asked for 图片转PPT, 截图转PPT, 生图转可编辑PPT, image-to-editable-PPTX, or reconstructing a flat slide/diagram image into a .pptx / .typ.
---

# PPT Image To Editable PPT

Turn a flat slide/diagram image into a deck of **native PowerPoint objects** (text boxes, shapes,
lines, arrows, picture objects). The source image is a reference, never a full-slide background.

## Environment

```bash
PY=/home/zxf/.local/share/ppt-recon-venv/bin/python   # python-pptx, Pillow, numpy
```

`soffice` and `pdftoppm` are installed. Render and compare:

```bash
scripts/render_pptx.sh out/deck.pptx scratch/render 150   # PPTX -> PNG pages
$PY scripts/compare_png.py src.png scratch/render/deck-page-1.png   # side-by-side at equal width
```

## Three Rules That Decide Success

1. **Style is a requirement, not your taste.**
   A Chinese grant-application / academic figure must look like it was drawn in Word. Do **not**
   apply "clean modern minimal" styling on your own. If the user does not give a reference
   image, ask for one ("有类似的参考截图吗？哪张图的风格可以照抄？"), or search the repo for
   a figure from the same document. Match: line weight, fill style, dashes, arrows, font family,
   font size relative to the boxes, and whether shapes have shadows.
   Feedback like "太 AI 了" almost always means: hairlines too fine, too much whitespace,
   gradient/glassy fills, text too small relative to the boxes, rounded-everything,
   decorative colors. Fix by copying the reference's weight and density, not by "improving" it.

2. **Measure, don't guess.**
   Before drawing anything, run `scripts/probe_image.py` and read real numbers: image size,
   palette, cell/fill run boundaries, text bounding boxes. Convert text to points instead of
   eyeballing it:

   ```
   char_advance_mm = text_bbox_width_px / n_chars * (canvas_width_mm / image_width_px)
   font_pt         ~= char_advance_mm / 0.3528      (CJK glyphs are ~1 em wide)
   cap_height_mm   = text_bbox_height_px * (canvas_mm_px) ; font_pt ~= cap_height_mm / 0.86 / 0.3528
   ```

   This is the single highest-value step; it prevents "text looks too small / too big" rework.

3. **One coordinate system, mirrored renderers.**
   Author the figure in **millimetres on a fixed canvas** (`W × H` mm, aspect copied from the
   source). Write the generator so every element is `(x, y, w, h, text, size)` in mm. Then:
   PPTX and (if requested) Typst are two thin renderers over the same numbers — they cannot
   drift, and you get vector PDF/PNG for Word/LaTeX for free.
   If the user only needs one format, still keep the mm table separate from the drawing calls.

## Pick The Track First

| Source looks like | Track |
|---|---|
| Real artwork: logo, photo, screenshot, hand-drawn line art, textured background, 3D | **A — extract assets** (`references/asset-manifest.md`, `references/layout-json.md`) |
| Pure vector/table/diagram: boxes, dashes, arrows, labels, organization charts, gantt charts, 课题/任务 trees | **B — measure + native shapes** (`references/vector-diagram-track.md`) |

Most 申报书 figures are Track B. Track B needs **no** asset cropping and **no** layout JSON —
skip them. Do not run the whole pipeline just because it exists.

For Track A, follow `references/asset-manifest.md` → `asset_cropper.py` → `layout-json.md` →
`build_pptx_from_layout.py`. Only extract what cannot be rebuilt natively.

## Reconstruction Posture

- Text is always editable text, except logos/seals/wordmarks/decoration.
- Simple geometry (cards, frames, rules, circles, block arrows, dashed boxes) is native shapes.
- Element order: background → large fills → borders → shapes → text.
- Text boxes generous: wider boxes + explicit line breaks beat tight boxes with autofit. Any
  renderer will re-wrap slightly differently; explicit `\n` makes PPTX and Typst agree.
- Keep the source's own line breaks and even its typos/odd numbering. Do not silently
  "improve" content; list the anomalies for the user instead.
- Chinese text: set **both** latin and east-asian typefaces (`a:latin` + `a:ea`), otherwise
  PowerPoint substitutes a random CJK font.

## Word-Native Look (Track B defaults)

python-pptx specifics that make a deck read as "hand-made in Office" instead of "generated":

- Remove theme style: `shape._element.find(qn("p:style"))` → delete, then set fill/line/shadow
  explicitly. LibreOffice otherwise paints an unrequested shadow/outline.
- Border weight follows the reference, in mm converted to pt (`pt = mm / 0.3528`). Typical
  Word figure: outer 0.5–0.9 mm, inner 0.35–0.55 mm, dashed cards 0.4–0.6 mm.
- Dashed cells: `line.dash_style = MSO_LINE_DASH_STYLE.DASH`.
- Gradient fills: `fill.gradient()`, `fill.gradient_angle = 90`, then set both
  `gradient_stops` colours — this reproduces Word's 浅色渐变 cards.
- Word-like card shadow: append an `a:effectLst/a:outerShdw` (blur ≈ 3 pt, dist ≈ 2 pt,
  dir 2700000, grey 45% alpha). Do it only if the reference has shadows.
- Block arrows (支撑关系): freeform polygon, not `LINE` with arrowhead — Word arrows are chunky
  trapezoid+triangle, and a stroked line reads as "designed", not "drawn".
- Vertical CJK labels (示范应用 in a narrow column): plain horizontal textbox with explicit
  2-char line breaks (`"示范\n应用"`), not rotation — that is exactly what Word does when the
  column is narrow.
- Sizes: titles usually 14–16 pt, card text 10–12 pt on a 220 mm canvas. Verify with the
  measurement formula above rather than taste.

## QA Loop (mandatory)

1. Build → `render_pptx.sh` → `compare_png.py` against the source at equal width.
2. Look for: text touching or crossing a border, text clipped at the bottom of a dashed card,
   wrapped lines the source did not have, arrows landing on the wrong row, uneven outer margins.
3. Fix numbers (not font-shrink) and re-render. Two or three rounds is normal.
4. Also render the Typst/mirror output and compare — if the two renders disagree, the shared
   coordinate table has a bug.

Done means: every label is editable text, every frame/arrow is a native shape, no bitmap
background, the preview matches the source's structure and weight, and known deviations are
listed in the reply.

## Delivery

Report: final `.pptx` (and `.typ`/`.pdf` if produced), generator script path, preview paths,
canvas size, fonts used, and a short list of content decisions the user should confirm
(assumed 牵头单位, task↔unit mapping, duplicated numbers in the source, added labels).

## References

- `references/vector-diagram-track.md` — Track B playbook: measurement, mm table, python-pptx
  recipes, Typst mirror, worked example.
- `references/asset-manifest.md` — Track A crop manifest format.
- `references/layout-json.md` — Track A layout JSON schema.
- `references/reconstruction-sop.md` — the end-to-end checklist for both tracks and batches.
