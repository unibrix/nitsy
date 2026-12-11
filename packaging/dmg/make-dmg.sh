#!/bin/bash
# Packs a Mac app into a DMG that opens to a styled window: background, the app, an arrow, an Applications link.
# The mounted volume and the .dmg file get the app's icon, and the DMG is signed if SIGN_IDENTITY is set.
# All settings are in dmg.conf next to this script.
#
#   ./make-dmg.sh path/to/App.app [path/to/Out.dmg]
#
# Needs Xcode or the command line tools (swift, SetFile, codesign), and dmgbuild: on PATH, or run through uvx or
# pipx when one of them is installed. DMG_CONF=path/to/other.conf uses another settings file.
set -euo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"
source "$HERE/tools/common.sh"

DMGBUILD_SPEC="dmgbuild==2.0.0"

dmgbuild_run() {
  if command -v dmgbuild >/dev/null 2>&1; then
    dmgbuild "$@"
  elif command -v uvx >/dev/null 2>&1; then
    uvx --quiet --from "$DMGBUILD_SPEC" dmgbuild "$@"
  elif command -v pipx >/dev/null 2>&1; then
    pipx run --spec "$DMGBUILD_SPEC" dmgbuild "$@"
  else
    fail "dmgbuild not found: install uv (brew install uv) or pipx, or run: python3 -m pip install dmgbuild (Python 3.11+)"
  fi
}

# "app", a path to an .icns, or "none" -> the .icns to use, or nothing.
icon_file() {
  case "$1" in
    "" | none) ;;
    app)
      [ -n "$APP_ICNS" ] || { echo "warning: $APP_PATH has no .icns in Contents/Resources; no $2 icon" >&2; return 0; }
      printf '%s' "$APP_ICNS"
      ;;
    *)
      local path; path="$(conf_path "$1")"
      [ -f "$path" ] || fail "$2 icon $path not found"
      printf '%s' "$path"
      ;;
  esac
}

[ $# -ge 1 ] && [ $# -le 2 ] || fail "usage: $0 path/to/App.app [path/to/Out.dmg]"
load_conf
read_app "$1"

DMG="${2:-$(dirname "$APP_PATH")/$(fill "$DMG_NAME")}"
mkdir -p "$(dirname "$DMG")"
DMG="$(cd "$(dirname "$DMG")" && pwd)/$(basename "$DMG")"
VOLUME="$(fill "$VOLUME_NAME")"
VOLUME_ICNS="$(icon_file "$VOLUME_ICON" volume)"
FILE_ICNS="$(icon_file "$FILE_ICON" file)"

WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT

if [ -n "$BACKGROUND" ]; then
  BG="$(conf_path "$BACKGROUND")"
  [ -f "$BG" ] || fail "BACKGROUND $BG not found"
  width="$(sips -g pixelWidth "$BG" | awk '/pixelWidth/ { print $2 }')"
  [ "$width" = "$WINDOW_WIDTH" ] ||
    echo "warning: $BG is $width pixels wide but WINDOW_WIDTH is $WINDOW_WIDTH; Finder will not scale it" >&2
else
  DMG_PREVIEW=0 draw_background "$WORK/background" >/dev/null
  BG="$WORK/background/background.png"
fi

echo "Building $DMG"
rm -f "$DMG"
dmgbuild_run -s "$HERE/tools/dmg_settings.py" \
  -D "app=$APP_PATH" -D "background=$BG" -D "icon=$VOLUME_ICNS" \
  -D "format=$FORMAT" -D "filesystem=$FILESYSTEM" \
  -D "window_x=$WINDOW_X" -D "window_y=$WINDOW_Y" -D "width=$WINDOW_WIDTH" -D "height=$WINDOW_HEIGHT" \
  -D "icon_size=$ICON_SIZE" -D "text_size=$TEXT_SIZE" \
  -D "app_x=$APP_X" -D "app_y=$APP_Y" -D "applications_x=$APPLICATIONS_X" -D "applications_y=$APPLICATIONS_Y" \
  "$VOLUME" "$DMG"

# The file icon goes on before signing, so the signature is made on the finished file.
if [ -n "$FILE_ICNS" ]; then
  swift "$HERE/tools/file-icon.swift" "$FILE_ICNS" "$DMG"
fi

if [ -n "$SIGN_IDENTITY" ]; then
  if [ "$SIGN_IDENTITY" = "-" ]; then
    codesign --force --sign - "$DMG"
  else
    codesign --force --timestamp --sign "$SIGN_IDENTITY" "$DMG"
  fi
  codesign --verify --verbose=1 "$DMG"
fi

echo "Done: $DMG ($(du -h "$DMG" | cut -f1))"
