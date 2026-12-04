# Reconstruction SOP

The end-to-end loop. Fork at step 2 — most 申报书/academic figures are Track B.

## 0. Clarify the target

- Style reference: is there an image whose look must be copied (`Picture1.png`, another figure
  from the same document, the user's template)? If none and the figure is 申报书/academic,
  **ask before drawing**. Getting this wrong costs a full re-render cycle.
- Output format: `.pptx` only, or also `.typ` / vector `.pdf` / 300 dpi `.png` for Word/LaTeX?
- Canvas: keep the source aspect unless the user asks for 16:9. State the `W × H` mm you chose.
- Content: which institution lists / numbering are authoritative? Keep source anomalies visible.

## 1. Inspect and measure

```bash
$PY scripts/probe_image.py src.png --canvas-mm 220                       # size, palette, scale
$PY scripts/probe_image.py src.png --canvas-mm 220 --runs y=60           # column boundaries
$PY scripts/probe_image.py src.png --canvas-mm 220 --runs x=80           # row bands
$PY scripts/probe_image.py src.png --canvas-mm 220 --bbox 80 20 360 40 --chars 8
$PY scripts/probe_image.py src.png --crop 60 4 140 46 --zoom 6 --out corner.png
```

Record: row bands, column boundaries, palette (fill / border / accent / gradient ends),
per-block font size in pt, which shapes carry shadows, dash pattern, arrow type.

## 2. Choose the track

- **Artwork present** (logo, photo, screenshot, line art, texture) → Track A.
- **Pure vector / table / diagram** → Track B. Skip asset cropping and layout JSON entirely.

### Track A — bitmap slides

1. `page_###.assets.json` → `scripts/asset_cropper.py` → inspect `_contact_sheet.png`, iterate.
   Rules in `references/asset-manifest.md`.
2. `page_###.layout.json` (schema in `references/layout-json.md`) → `build_pptx_from_layout.py`.
3. Batch: one layout per page → `combine_layouts.py` → build the combined deck.

### Track B — vector diagrams

1. Fixed canvas in mm; one coordinate table (see `references/vector-diagram-track.md`).
2. Hand-written generator: python-pptx native shapes, plus a Typst mirror when vector output
   is wanted. Same numbers in both, no second layout.
3. Reusable helpers: `frame`, `dashed`, `card`, `uparrow`, `leftarrow`, `text`, `strip_style`.

Either track: ordinary text → text boxes; frames, dashes, circles, rules, block arrows →
native shapes; nothing flattened into a background image.

## 3. Build and compare

```bash
$PY build_pptx.py
scripts/render_pptx.sh out/deck.pptx scratch/render 150
$PY scripts/compare_png.py src.png scratch/render/deck-page-1.png --width 1200 --out scratch/cmp.png
```

Open `cmp.png`. Check, in this order:

1. text crossing or touching a border / clipped at a card edge
2. lines wrapped differently from the source
3. arrows landing on the wrong row / wrong box edge
4. outer margins uneven, silhouettes non-rectangular (L-shaped holes)
5. line weight and text density vs the reference (too thin and too small = "AI look")
6. colours / gradient direction / shadows

Fix geometry numbers, not font size, and re-render. Two or three rounds is normal.
If Typst and PPTX disagree, the shared coordinate table has a bug.

## 4. Package check

- `inspect_pptx.py` on the final deck: no empty media, no placeholder text.
- Every label editable; every shape movable; text inside card shapes where it belongs to them.
- Slide size and canvas size reported correctly.

## 5. Report

Final file paths, generator script, previews, canvas size, fonts (and the fallback name if the
font is not guaranteed on Windows), plus a short list of content decisions to confirm:
assumed 牵头单位, task↔unit mapping, source typos/duplicate numbering, labels you added or
dropped. Never invent consortium facts silently.
