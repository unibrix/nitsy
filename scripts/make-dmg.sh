#!/usr/bin/env bash
# Packs Nitsy.app into the DMG people download: a window with the app, an arrow and an Applications link, signed with
# the same identity as the app. The window's look and layout are in packaging/dmg/dmg.conf.
#
#   scripts/make-dmg.sh [APP] [DMG]     defaults: build/release/Nitsy.app -> build/release/Nitsy.dmg
#
# Signing identity as in scripts/build-app.sh (NITSY_SIGN_IDENTITY or .signing-identity); an ad hoc app gets an
# unsigned DMG. Needs dmgbuild, which packaging/dmg/make-dmg.sh runs through uvx or pipx (packaging/dmg/README.md).
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
APP="${1:-$ROOT/build/release/Nitsy.app}"
DMG="${2:-$ROOT/build/release/Nitsy.dmg}"
[ -d "$APP" ] || { echo "error: $APP not found; run scripts/build-app.sh first" >&2; exit 1; }

IDENTITY="${NITSY_SIGN_IDENTITY:-}"
if [ -z "$IDENTITY" ] && [ -f "$ROOT/.signing-identity" ]; then IDENTITY="$(head -n 1 "$ROOT/.signing-identity")"; fi
if [ "$IDENTITY" = "-" ]; then IDENTITY=""; fi

SIGN_IDENTITY="$IDENTITY" "$ROOT/packaging/dmg/make-dmg.sh" "$APP" "$DMG"
