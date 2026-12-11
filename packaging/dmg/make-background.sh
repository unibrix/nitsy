#!/bin/bash
# Draws the DMG background from dmg.conf, plus a preview of the window with both icons and their names in Light and
# Dark mode, so the look can be tuned without building a DMG each time.
#
#   ./make-background.sh OUT_DIR [path/to/App.app]
#
# Writes OUT_DIR/background.png, background@2x.png and preview.png. Without an app the names read "MyApp".
# DMG_CONF=path/to/other.conf uses another settings file.
set -euo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"
source "$HERE/tools/common.sh"

[ $# -ge 1 ] && [ $# -le 2 ] || fail "usage: $0 OUT_DIR [path/to/App.app]"
load_conf
if [ $# -eq 2 ]; then read_app "$2"; fi
DMG_PREVIEW=1 draw_background "$1"
