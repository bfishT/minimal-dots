# EditableImage2PPTSkill

Codex skill for reconstructing slide screenshots or exported slide images into editable PowerPoint decks.

This skill is designed for cases where the source material is an image of a slide rather than a native `.pptx` file. It helps Codex extract reusable visual assets, rebuild text and geometry as editable PowerPoint objects, and package the result as a clean `.pptx`.

## What It Does

- Converts one or more slide images into editable PowerPoint slides.
- Keeps ordinary text as editable PowerPoint text boxes.
- Rebuilds simple frames, cards, circles, separators, and rules as native shapes.
- Extracts logos, icons, photos, decorative bands, and complex visual elements as independent PNG assets.
- Supports batch reconstruction by creating one layout JSON file per page and combining them into a final deck.
- Measures the source before drawing (`probe_image.py`) and diffs the render against it (`compare_png.py`).
- Can mirror the same mm-coordinate layout to Typst for vector PDF output.

## Two Tracks

| Source | Track | Path |
|---|---|---|
| Contains real artwork (logo, photo, screenshot, line art) | **A — extract assets** | `asset_cropper.py` → `layout.json` → `build_pptx_from_layout.py` |
| Pure vector/table/diagram (org charts, 课题 trees, gantt, block diagrams) | **B — measure + native shapes** | `probe_image.py` → hand-written python-pptx generator (optional Typst mirror) |

Track B needs no asset cropping and no layout JSON. Most Chinese grant-application figures are
Track B.

## Repository Layout

```text
.
├── SKILL.md
├── agents/
│   └── openai.yaml
├── references/
│   ├── vector-diagram-track.md    # Track B playbook (measure → mm table → recipes)
│   ├── asset-manifest.md
│   ├── layout-json.md
│   └── reconstruction-sop.md
└── scripts/
    ├── probe_image.py             # size, palette, fill runs, text bbox -> font pt
    ├── compare_png.py             # source vs render, side-by-side / overlay
    ├── asset_cropper.py
    ├── build_pptx_from_layout.py
    ├── combine_layouts.py
    ├── inspect_pptx.py
    └── render_pptx.sh
```

## Installation

Copy this repository into your Codex skills directory:

```powershell
git clone https://github.com/soulmujoco/EditableImage2PPTSkill.git "$env:USERPROFILE\.codex\skills\EditableImage2PPTSkill"
```

The skill will be available to Codex after it reloads skills.

## Requirements

Use an active Python environment with:

- `python-pptx`
- `Pillow`
- `numpy`

If needed:

```bash
python -m pip install python-pptx pillow numpy
```

## Typical Workflow

0. Agree on a **style reference image** and the output format (`pptx`, also `typ`/`pdf`/300 dpi png?).
1. Place source slide images in a working folder and measure them with `scripts/probe_image.py`.
2. Pick the track (A: artwork, B: vector diagram).
3. Track A: create an asset crop manifest for each page.
4. Track A: run `scripts/asset_cropper.py` to extract PNG assets and generate a contact sheet.
5. Track A: create layout JSON files using source-image pixel coordinates.
6. Track A: run `scripts/build_pptx_from_layout.py`; `scripts/combine_layouts.py` for multi-page decks.
7. Track B: write one generator in mm coordinates (see `references/vector-diagram-track.md`).
8. Render with `scripts/render_pptx.sh`, diff with `scripts/compare_png.py`, fix geometry, repeat.
9. Run `scripts/inspect_pptx.py` to check the final PPTX package.

## Example Commands

Measure the source and diff the render:

```bash
PY=/home/zxf/.local/share/ppt-recon-venv/bin/python
$PY scripts/probe_image.py src.png --canvas-mm 220 --runs y=60
$PY scripts/probe_image.py src.png --canvas-mm 220 --bbox 80 20 360 40 --chars 8
$PY scripts/compare_png.py src.png render/page-1.png --width 1200 --out scratch/cmp.png
```

Extract visual assets:

```bash
python scripts/asset_cropper.py \
  --manifest page_002.assets.json \
  --out-dir assets/page_002 \
  --contact-sheet
```

Build a PPTX from a layout:

```bash
python scripts/build_pptx_from_layout.py \
  --layout layouts/page_002.layout.json \
  --assets-root . \
  --out output/page_002_editable.pptx
```

Combine layouts:

```bash
python scripts/combine_layouts.py \
  --layouts layouts \
  --out layouts/combined.layout.json
```

Inspect a generated deck:

```bash
python scripts/inspect_pptx.py \
  --pptx output/deck_editable.pptx \
  --report scratch/quality_report.json
```

## Reconstruction Standard

A reconstruction is considered complete when:

- The style reference has been matched in weight, density, palette, and font size — not "improved".
- Meaningful visual assets are either extracted as PNGs or rebuilt as native PowerPoint shapes.
- Ordinary text remains editable; CJK text sets both latin and east-asian typefaces.
- Extracted assets are separate picture objects.
- The final PPTX passes package inspection and the render has been compared side by side with the
  source, or the remaining fidelity limits are explicitly documented.

## Notes

This skill is for image-to-PPT reconstruction. If the original native `.pptx` file is available, edit that deck directly instead of reconstructing it from screenshots.

## License

MIT License. See [LICENSE](LICENSE) for details.
