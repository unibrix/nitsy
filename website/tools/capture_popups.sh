#!/usr/bin/env bash
# Capture the brightness popups the site shows (the macOS banner and the Classic bezel) into images/ as WebP.
#
#   tools/capture_popups.sh
#
# Unlike the menu and Settings (tools/render_screens.sh), the popups are the system's own code and cannot be drawn
# offscreen, so the debug app shows each one for real on the main display, over a backdrop in the site's sunrise
# colours, and captures the screen around it (`--capture-popups`, see Sources/Nitsy/Debug/PopupCapture.swift).
#
# What to know before running it:
# - It takes over the main screen for about six seconds. The monitor's brightness does not change.
# - The terminal needs the Screen Recording permission (System Settings > Privacy & Security).
# - The popups follow the system's appearance (light or dark) and are captured once; both themes show the same image.
# - The banner needs macOS 27; on older macOS only the Classic bezel is captured.
# After a change, bump the ?v= on these images in index.html.
set -euo pipefail
cd "$(dirname "$0")/.."
REPO="$(cd .. && pwd)"

command -v cwebp >/dev/null || { echo "cwebp not found (brew install webp)"; exit 1; }

"$REPO/scripts/build-app.sh" debug >/dev/null
TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT
echo "Showing the brightness popups on the main screen for a few seconds..."
"$REPO/build/debug/Nitsy.app/Contents/MacOS/Nitsy" --capture-popups "$TMP"

for png in "$TMP"/*.png; do
    name="$(basename "$png" .png)"
    # Glass and gradients, no small text: lossy WebP is a fifth of lossless and looks the same.
    cwebp -quiet -q 92 -m 6 -sharp_yuv "$png" -o "images/$name.webp"
    size="$(sips -g pixelWidth -g pixelHeight "$png" | awk '/pixel/ { printf "%s ", $2 }')"
    echo "  images/$name.webp  ${size% }  $(( $(stat -f %z "images/$name.webp") / 1024 )) KB"
done
