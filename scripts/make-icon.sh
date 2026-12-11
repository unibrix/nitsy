#!/usr/bin/env bash
# Renders Support/AppIcon.svg (the master artwork) into Support/AppIcon.icns with every macOS icon size, 16–1024 px.
# Uses Quick Look's WebKit renderer, so SVG gradients and shadows come out as in a browser. Run it after changing the
# SVG; scripts/build-app.sh copies the .icns into the app.
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
SVG="$ROOT/Support/AppIcon.svg"
WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT
SET="$WORK/AppIcon.iconset"
mkdir -p "$SET"

# Render once at full size, then scale down: Quick Look's own small thumbnails are unreliable (a 32 px render came out
# with a stray strip along the bottom), while downscaling the 1024 px master is clean at every size.
qlmanage -t -s 1024 -o "$WORK" "$SVG" >/dev/null 2>&1
MASTER="$WORK/AppIcon.svg.png"
if [ "$(sips -g pixelWidth "$MASTER" 2>/dev/null | awk '/pixelWidth/ { print $2 }')" != "1024" ]; then
    echo "Rendering $SVG failed" >&2
    exit 1
fi
for size in 16 32 128 256 512; do
    sips -z "$size" "$size" "$MASTER" --out "$SET/icon_${size}x${size}.png" >/dev/null
    sips -z "$((size * 2))" "$((size * 2))" "$MASTER" --out "$SET/icon_${size}x${size}@2x.png" >/dev/null
done

# Packed with PNG for every size; see pack-icns.py for why not iconutil.
python3 -I "$ROOT/scripts/pack-icns.py" "$SET" "$ROOT/Support/AppIcon.icns"
echo "Wrote $ROOT/Support/AppIcon.icns ($(du -h "$ROOT/Support/AppIcon.icns" | cut -f1))"
