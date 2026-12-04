#!/usr/bin/env bash
# Render a PPTX to PNG pages with LibreOffice + Poppler.
# Usage: render_pptx.sh deck.pptx [out_dir] [dpi]
set -euo pipefail
if [ $# -lt 1 ]; then
  echo "usage: render_pptx.sh deck.pptx [out_dir] [dpi]" >&2
  exit 2
fi
PPTX="$1"
OUT="${2:-$(dirname "$PPTX")/render}"
DPI="${3:-120}"
mkdir -p "$OUT"
soffice --headless --convert-to pdf --outdir "$OUT" "$PPTX" >/dev/null
BASE="$(basename "${PPTX%.*}")"
pdftoppm -png -r "$DPI" "$OUT/$BASE.pdf" "$OUT/$BASE-page"
echo "$OUT"
