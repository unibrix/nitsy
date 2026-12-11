#!/usr/bin/env bash
# Packs Nitsy.app into a DMG that opens to the app next to an Applications link, signed with the same identity.
#
#   scripts/make-dmg.sh [APP] [DMG]     defaults: build/release/Nitsy.app -> build/release/Nitsy.dmg
#
# Signing identity as in scripts/build-app.sh (NITSY_SIGN_IDENTITY or .signing-identity); an ad hoc app gets an
# unsigned DMG.
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
APP="${1:-$ROOT/build/release/Nitsy.app}"
DMG="${2:-$ROOT/build/release/Nitsy.dmg}"
[ -d "$APP" ] || { echo "error: $APP not found; run scripts/build-app.sh first" >&2; exit 1; }

STAGE="$(mktemp -d)"
trap 'rm -rf "$STAGE"' EXIT
ditto "$APP" "$STAGE/Nitsy.app"
ln -s /Applications "$STAGE/Applications"

mkdir -p "$(dirname "$DMG")"
rm -f "$DMG"
# ULFO: LZFSE-compressed, read-only; opens on every macOS Nitsy supports.
hdiutil create -volname Nitsy -srcfolder "$STAGE" -format ULFO -ov -quiet "$DMG"

IDENTITY="${NITSY_SIGN_IDENTITY:-}"
if [ -z "$IDENTITY" ] && [ -f "$ROOT/.signing-identity" ]; then IDENTITY="$(head -n 1 "$ROOT/.signing-identity")"; fi
if [ -n "$IDENTITY" ] && [ "$IDENTITY" != "-" ]; then
  codesign --force --timestamp --sign "$IDENTITY" "$DMG"
  codesign --verify --verbose=1 "$DMG"
fi
echo "Packed $DMG ($(du -h "$DMG" | cut -f1))"
