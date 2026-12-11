#!/bin/bash
# Shows what a DMG holds without opening Finder: the files, both background sizes, the window and icon layout, the
# volume and file icons, the format and the signature. The image is mounted hidden and read-only, then ejected.
#
#   ./inspect-dmg.sh path/to/Out.dmg
#
# The layout part needs the ds_store Python package, run through uv when it is installed; without it, that part is
# skipped.
set -euo pipefail

DMG="${1:?usage: $0 path/to/Out.dmg}"
[ -f "$DMG" ] || { echo "error: $DMG not found" >&2; exit 1; }

MP="$(mktemp -d)"
trap 'hdiutil detach -quiet "$MP" 2>/dev/null || true; rmdir "$MP" 2>/dev/null || true' EXIT
hdiutil attach -nobrowse -readonly -noautoopen -mountpoint "$MP" "$DMG" >/dev/null 2>&1 ||
  { echo "error: could not mount $DMG" >&2; exit 1; }

echo "== Files"
ls -lA "$MP" | tail -n +2

echo "== Background (expect two sizes: the window size and twice it)"
if [ -f "$MP/.background.tiff" ]; then
  tiffutil -info "$MP/.background.tiff" 2>&1 | grep -E "Image Width" || true
else
  ls "$MP"/.background.* 2>/dev/null || echo "no background"
fi

echo "== Window and icon layout"
if command -v uv >/dev/null 2>&1; then
  uv run --quiet --no-project --with ds_store python - "$MP/.DS_Store" <<'PY'
import sys
from ds_store import DSStore

with DSStore.open(sys.argv[1], "r") as store:
    for entry in store:
        if entry.code == b"bwsp":
            print("window bounds", entry.value.get("WindowBounds"))
        elif entry.code == b"icvp":
            print("icon size", entry.value.get("iconSize"), "text size", entry.value.get("textSize"))
        elif entry.code == b"Iloc":
            print("icon centre", repr(entry.filename), entry.value)
PY
else
  echo "skipped: install uv to read the layout"
fi

echo "== Icons (C among the attributes means a custom icon)"
echo "volume:   $([ -f "$MP/.VolumeIcon.icns" ] && echo ".VolumeIcon.icns present" || echo "none"), attributes $(GetFileInfo -a "$MP")"
echo "dmg file: attributes $(GetFileInfo -a "$DMG"), extended attributes: $(xattr "$DMG" | tr '\n' ' ')"

echo "== Format"
hdiutil imageinfo "$DMG" 2>/dev/null | grep -E "^Format( Description)?:" || true

echo "== Signature"
codesign --verify --verbose=1 "$DMG" 2>&1 || echo "not signed"
codesign -dv "$DMG" 2>&1 | grep -E "^(Authority|Signature|TeamIdentifier)" || true
