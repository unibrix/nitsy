#!/usr/bin/env bash
# Builds Nitsy.app from the SwiftPM "Nitsy" executable target.
#
#   scripts/build-app.sh            release build -> build/release/Nitsy.app and build/release/Nitsy.app.dSYM
#   scripts/build-app.sh debug      debug build   -> build/debug/Nitsy.app
#
# Signing: ad hoc ("-") unless an identity is given, either as
#   NITSY_SIGN_IDENTITY="Developer ID Application: Your Name (TEAMID)"
# or as that name on the first line of a git-ignored `.signing-identity` file at the repo root.
# Ad hoc builds change identity on every build, so macOS asks for Accessibility again after a rebuild;
# a real identity keeps the grant.
# NITSY_TEAM_ID=TEAMID fails the build unless it ends up signed by that team (scripts/release.sh sets it).
#
# The version comes from Support/Info.plist (scripts/set-version.sh changes it). Debug bundles get no update feed,
# so they never offer to replace themselves with a release.
set -euo pipefail

CONFIG="${1:-release}"
case "$CONFIG" in debug|release) ;; *) echo "usage: $0 [debug|release]" >&2; exit 2;; esac

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT"
fail() { echo "error: $*" >&2; exit 1; }

swift build -c "$CONFIG" --product Nitsy
BIN_DIR="$(swift build -c "$CONFIG" --show-bin-path)"

APP="$ROOT/build/$CONFIG/Nitsy.app"
CONTENTS="$APP/Contents"
rm -rf "$APP" "$APP.dSYM"
mkdir -p "$CONTENTS/MacOS" "$CONTENTS/Resources" "$CONTENTS/Frameworks"
ditto "$BIN_DIR/Nitsy" "$CONTENTS/MacOS/Nitsy"

# Debug symbols for reading crash reports, taken before the binary is changed below. scripts/release.sh attaches
# them to the GitHub release; they are not shipped in the app.
if [ "$CONFIG" = release ]; then
  dsymutil "$BIN_DIR/Nitsy" -o "$APP.dSYM"
fi

# SwiftPM's default build system writes the deployment target into the binary's SDK field (`vtool -show-build` says
# "sdk 13.0"). AppKit and SwiftUI read that field to pick the app's look, so Nitsy got the pre-macOS 26 one: on
# macOS 27 the menu bar window drew a square old-style panel inside the new rounded window, leaving bands above and
# below it. Record the SDK the app was really built with.
MINOS="$(vtool -show-build "$CONTENTS/MacOS/Nitsy" | awk '$1 == "minos" { print $2; exit }')"
SDK_VERSION="$(xcrun --sdk macosx --show-sdk-version)"
vtool -set-build-version macos "$MINOS" "$SDK_VERSION" -replace -output "$CONTENTS/MacOS/Nitsy" "$CONTENTS/MacOS/Nitsy"
STAMPED="$(vtool -show-build "$CONTENTS/MacOS/Nitsy" | awk '$1 == "sdk" { print $2; exit }')"
[ "$STAMPED" = "$SDK_VERSION" ] || fail "the binary records SDK $STAMPED, expected $SDK_VERSION"

ditto "$ROOT/Support/Info.plist" "$CONTENTS/Info.plist"
if [ "$CONFIG" = debug ]; then
  /usr/libexec/PlistBuddy -c "Delete :SUFeedURL" "$CONTENTS/Info.plist" 2>/dev/null || true
fi
# App icon, rendered from Support/AppIcon.svg by scripts/make-icon.sh.
ditto "$ROOT/Support/AppIcon.icns" "$CONTENTS/Resources/AppIcon.icns"
# Translations, one <lang>.lproj each; scripts/check-localizations.sh checks them against the code.
for lproj in "$ROOT/Support/Localization/"*.lproj; do
  ditto "$lproj" "$CONTENTS/Resources/$(basename "$lproj")"
done

# Sparkle, for in-app updates. `ditto` keeps the framework's symlinks. Its XPC services exist for sandboxed apps;
# Nitsy is not sandboxed, so they are left out.
SPARKLE="$BIN_DIR/Sparkle.framework"
[ -d "$SPARKLE" ] || fail "$SPARKLE is missing; run 'swift package resolve'"
ditto "$SPARKLE" "$CONTENTS/Frameworks/Sparkle.framework"
rm -rf "$CONTENTS/Frameworks/Sparkle.framework/XPCServices" "$CONTENTS/Frameworks/Sparkle.framework/Versions/B/XPCServices"

IDENTITY="${NITSY_SIGN_IDENTITY:-}"
if [ -z "$IDENTITY" ] && [ -f "$ROOT/.signing-identity" ]; then IDENTITY="$(head -n 1 "$ROOT/.signing-identity")"; fi
IDENTITY="${IDENTITY:--}"
if [ "$IDENTITY" = "-" ]; then TIMESTAMP="--timestamp=none"; else TIMESTAMP="--timestamp"; fi
sign() { codesign --force --options runtime "$TIMESTAMP" --sign "$IDENTITY" "$@"; }

# Inside out, never --deep: Sparkle's helpers, the framework, then the app with its entitlements.
FRAMEWORK="$CONTENTS/Frameworks/Sparkle.framework"
sign "$FRAMEWORK/Versions/B/Autoupdate"
sign "$FRAMEWORK/Versions/B/Updater.app"
sign "$FRAMEWORK"
sign --entitlements "$ROOT/Support/Nitsy.entitlements" "$APP"

codesign --verify --deep --strict --verbose=1 "$APP"
[ "$(lipo -archs "$CONTENTS/MacOS/Nitsy")" = arm64 ] || fail "expected an arm64-only binary"
TEAM="$(codesign -dv "$APP" 2>&1 | awk -F= '$1 == "TeamIdentifier" { print $2 }')"
if [ -n "${NITSY_TEAM_ID:-}" ] && [ "$TEAM" != "$NITSY_TEAM_ID" ]; then
  fail "signed by team '$TEAM', expected $NITSY_TEAM_ID"
fi

VERSION="$(/usr/libexec/PlistBuddy -c "Print :CFBundleShortVersionString" "$CONTENTS/Info.plist")"
BUILD="$(/usr/libexec/PlistBuddy -c "Print :CFBundleVersion" "$CONTENTS/Info.plist")"
SIZE="$(du -sh "$APP" | cut -f1)"
echo "Built $APP $VERSION ($BUILD), $SIZE, SDK $SDK_VERSION, signed: $IDENTITY"
