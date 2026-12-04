# Track B — Pure Vector / Table Diagrams

For figures that are boxes + dashes + arrows + text: org charts, 课题/任务 trees, gantt charts,
architecture block diagrams, table-like 申报书 figures. No photos, no logos, no line art.
Skip `asset_cropper.py` and the layout-JSON pipeline entirely.

Goal: an editable deck that a human could have drawn in Word/Visio in ten minutes — same weight,
same density, same habits.

## 1. Measure the source

```bash
PY=/home/zxf/.local/share/ppt-recon-venv/bin/python
$PY scripts/probe_image.py source.png                 # size, aspect, palette
$PY scripts/probe_image.py source.png --runs y=60     # fill runs on one scanline (cell bounds)
$PY scripts/probe_image.py source.png --runs x=120    # row bands
$PY scripts/probe_image.py source.png --bbox 80 20 360 40 --chars 8   # text bbox -> font size
$PY scripts/probe_image.py source.png --crop 60 4 140 46 --zoom 6 --out corner.png
```

What to write down before drawing:

- image size and aspect → canvas size (keep the aspect; only force 16:9 if the user asks)
- 3–6 palette colours (cell fill, card fill/gradient ends, border, accent, label colour)
- every row band and column boundary in px
- per text block: `chars`, bbox width/height → `font_pt` via the formula in SKILL.md

Do this for one representative row; the rest is usually the same rhythm.

## 2. Build one mm table

Canvas `W × H` mm with `s = W_mm / img_width_px`. Keep every coordinate in mm in the generator,
grouped by row/column. Example skeleton:

```python
L, R   = 20.5, 121.0        # column origins
LW, RW = 97.0, 95.0         # column widths
rows   = [(3.5, 30.5), (39.5, 18.5), (63.5, 18.5), (88.0, 42.0)]   # (y, h)
```

If the user also wants Typst, write `build_pptx.py` and `diagram.typ` from these same numbers;
do not recompute a second layout.

## 3. python-pptx recipes

```python
from pptx.util import Mm, Pt
from pptx.dml.color import RGBColor
from pptx.enum.shapes import MSO_SHAPE
from pptx.enum.text import PP_ALIGN, MSO_ANCHOR
from pptx.enum.dml import MSO_LINE_DASH_STYLE
from pptx.oxml.ns import qn, nsdecls
from pptx.oxml import parse_xml

def strip_style(shp):                      # kill theme fill/line/shadow
    st = shp._element.find(qn("p:style"))
    if st is not None:
        shp._element.remove(st)

def set_font(run, name, size, bold=False, color=RGBColor(0, 0, 0)):
    f = run.font; f.size, f.bold, f.name = Pt(size), bold, name
    f.color.rgb = color
    rPr = run._r.get_or_add_rPr()           # CJK needs the east-asian typeface too
    for tag in ("a:ea", "a:cs"):
        el = rPr.find(qn(tag))
        if el is None:
            el = rPr.makeelement(qn(tag), {}); rPr.append(el)
        el.set("typeface", name)
```

Rounded frame + rounded-corner agreement (DrawingML `adj` = radius / shorter side):

```python
shp = slide.shapes.add_shape(MSO_SHAPE.ROUNDED_RECTANGLE, Mm(x), Mm(y), Mm(w), Mm(h))
shp.adjustments[0] = min(0.5, radius_mm / min(w, h))
shp.fill.solid(); shp.fill.fore_color.rgb = WHITE
shp.line.color.rgb = BLACK; shp.line.width = Pt(mm_to_pt(lw_mm))
shp.shadow.inherit = False; strip_style(shp)
```

Dashed card with Word-style gradient and shadow:

```python
shp.line.dash_style = MSO_LINE_DASH_STYLE.DASH
f = shp.fill; f.gradient(); f.gradient_angle = 90
f.gradient_stops[0].color.rgb = top; f.gradient_stops[0].position = 0.0
f.gradient_stops[1].color.rgb = bottom; f.gradient_stops[1].position = 1.0

spPr = shp._element.spPr
spPr.append(parse_xml(
    '<a:effectLst %s><a:outerShdw blurRad="40640" dist="25400" dir="2700000" '
    'rotWithShape="0"><a:srgbClr val="808080"><a:alpha val="45000"/></a:srgbClr>'
    '</a:outerShdw></a:effectLst>' % nsdecls("a")))
```

Block arrow (chunky trapezoid, the Word look):

```python
pts = [(cx-2, y1), (cx-2, y0+3.2), (cx-3.8, y0+3.2), (cx, y0),
       (cx+3.8, y0+3.2), (cx+2, y0+3.2), (cx+2, y1)]
b = slide.shapes.build_freeform(pts[0][0], pts[0][1], scale=36000)  # 36000 EMU per mm
b.add_line_segments(pts[1:], close=True)
shp = b.convert_to_shape(); shp.fill.solid(); shp.fill.fore_color.rgb = GREY
shp.line.fill.background(); shp.shadow.inherit = False; strip_style(shp)
```

Text box conventions: margins 0, `MSO_ANCHOR.MIDDLE`, `word_wrap=True`, one paragraph per
explicit line, `line_spacing` 1.0–1.15. For two-tone runs use a `**bold**` mini-parser.

Vertical CJK labels: horizontal textbox, width ≈ 2 characters, explicit breaks
(`"示范\n应用"`, `"芯片\n与服\n务器"`). Rotation looks wrong; Word does exactly this.

## 4. Typst mirror

Absolute placement inside one fixed-size block; `dx/dy` stay relative to the page origin, so all
coordinates are page-absolute:

```typst
#set page(width: 220mm, height: 124mm, margin: 0mm)
#let t(x, y, w, h, body, size: 9pt) = place(dx: x*1mm, dy: y*1mm,
  block(width: w*1mm, height: h*1mm, align(center + horizon, text(size: size, weight: "bold", body))))

#block(width: 220mm, height: 124mm, inset: 0pt)[
  #place(rect(width: 152mm, height: 54mm, fill: white, stroke: 0.55mm + black, radius: 2.5mm))
  #place(rect(width: 64mm, height: 12mm, fill: rgb("#cbe6ef"),
    stroke: (paint: black, thickness: 0.4mm, dash: (3pt, 2pt)), radius: 2mm))
  #t(10, 16, 64, 12, [任务2：航天领域示范应用], size: 9.6pt)
]
```

Mirror the same helper set (`frame`, `dashed`, `card`, `uparrow`, `leftarrow`) and the same
numbers; then `typst compile --ppi 300` gives the 300 dpi PNG for Word and a vector PDF.

## 5. Pitfalls found in practice

- **Text squeezed between a dashed card and the frame bottom.** If `unit line` sits between
  card bottom and frame bottom, give the row ≥ 4 mm of clear space or the glyphs touch the
  dashed border in one renderer and not the other. Fix by growing the row, not shrinking text.
- **Long 承担单位 lists.** Explicit `\n` at a sensible split (、「」-aware), never autowrap:
  29-char lists at 8 pt need 2 lines in a 96 mm box.
- **Labels in narrow gaps** (e.g. 隐私泄露风险评估 between two columns). Stack 4+4 chars in two
  lines inside the gap; do not let the label overlap a box.
- **Arrows into a box edge**: aim at the outer box border, not into an inner dashed card, or it
  reads as "supports that specific task".
- **Row alignment**: outer silhouettes should be rectangular. If the last row is narrower than
  the rest, stretch it to the full width instead of leaving an L-shaped hole.
- **Duplicate numbers / placeholders in the source** (两个"任务2", `xxx`): keep and report, or
  ask. Never invent consortium facts — assumptions about 牵头单位 / task↔unit mapping go in the
  reply, not silently in the figure.
