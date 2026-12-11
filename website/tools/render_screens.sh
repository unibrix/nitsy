#!/usr/bin/env bash
# Render the app screenshots the site shows, light and dark, into images/ as WebP.
#
#   tools/render_screens.sh
#
# Builds the debug app and runs it with --render-website: the menu and Settings are drawn offscreen with
# sample monitors, so no display is touched. Lossless WebP keeps the text sharp. After a change, bump the
# ?v= on these images in index.html and re-render the social card (tools/render_og.sh).
set -euo pipefail
cd "$(dirname "$0")/.."
REPO="$(cd .. && pwd)"

command -v cwebp >/dev/null || { echo "cwebp not found (brew install webp)"; exit 1; }

"$REPO/scripts/build-app.sh" debug >/dev/null
TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT
"$REPO/build/debug/Nitsy.app/Contents/MacOS/Nitsy" --render-website "$TMP" >/dev/null

for png in "$TMP"/*.png; do
    name="$(basename "$png" .png)"
    cwebp -quiet -lossless -z 9 "$png" -o "images/$name.webp"
    size="$(sips -g pixelWidth -g pixelHeight "$png" | awk '/pixel/ { printf "%s ", $2 }')"
    echo "  images/$name.webp  ${size% }  $(( $(stat -f %z "images/$name.webp") / 1024 )) KB"
done
