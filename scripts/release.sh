#!/usr/bin/env bash
# Builds a release of the current commit and publishes nothing. Afterwards dist/<version>/ holds:
#   Nitsy.dmg                  signed, notarized and stapled, the download and the update
#   Nitsy-<version>.dSYM.zip   debug symbols, for reading crash reports
#   notes.md                   the version's CHANGELOG.md section
#   nitsy.rb                   the Homebrew cask for this version
#   commit                     the commit it was built from
# and website/appcast.xml has the new entry (uncommitted). Install the DMG, try it, then run scripts/publish.sh.
#
#   scripts/release.sh
#
# Before: scripts/set-version.sh X.Y.Z, a '## X.Y.Z' section in CHANGELOG.md, both committed.
# One-time setup (signing certificate, notary profile, Sparkle key): RELEASING.md.
set -euo pipefail

# Releases are signed by this team only. An update from another team loses the Accessibility permission, and Sparkle
# accepts a team change only while the update key stays the same, so a release from the wrong identity can strand
# installed copies.
TEAM_ID="5VX9F84JX2"
REPO="unibrix/nitsy"
NOTARY_PROFILE="${NOTARY_PROFILE:-nitsy-notary}"

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT"
fail() { echo "error: $*" >&2; exit 1; }
plist() { /usr/libexec/PlistBuddy -c "Print :$1" Support/Info.plist 2>/dev/null || true; }

VERSION="$(plist CFBundleShortVersionString)"
BUILD="$(plist CFBundleVersion)"
DIST="$ROOT/dist/$VERSION"
SPARKLE_BIN="$ROOT/.build/artifacts/sparkle/Sparkle/bin"

# Everything that can be wrong is checked before anything slow starts.
[ -z "$(git status --porcelain)" ] || fail "the working tree has changes; commit or stash them first"
git rev-parse -q --verify "refs/tags/v$VERSION" >/dev/null && fail "tag v$VERSION exists; run scripts/set-version.sh"
[ -n "$(plist SUPublicEDKey)" ] || fail "Support/Info.plist has no SUPublicEDKey (RELEASING.md, one-time setup)"
LATEST="$(python3 -I scripts/appcast.py latest-build website/appcast.xml)"
[ "$BUILD" -gt "$LATEST" ] || fail "build $BUILD is not higher than $LATEST in the feed; run scripts/set-version.sh"
python3 -I scripts/appcast.py notes CHANGELOG.md "$VERSION" >/dev/null
IDENTITY="${NITSY_SIGN_IDENTITY:-}"
if [ -z "$IDENTITY" ] && [ -f .signing-identity ]; then IDENTITY="$(head -n 1 .signing-identity)"; fi
[[ "$IDENTITY" == "Developer ID Application:"*"($TEAM_ID)" ]] || fail "signing identity must be 'Developer ID Application: … ($TEAM_ID)', got '$IDENTITY'"
xcrun notarytool history --keychain-profile "$NOTARY_PROFILE" >/dev/null 2>&1 || fail "notarytool profile '$NOTARY_PROFILE' missing or invalid (RELEASING.md)"
[ -x "$SPARKLE_BIN/sign_update" ] || swift package resolve
"$SPARKLE_BIN/generate_keys" -p >/dev/null 2>&1 || fail "no Sparkle signing key in the keychain (RELEASING.md)"
[ "$("$SPARKLE_BIN/generate_keys" -p)" = "$(plist SUPublicEDKey)" ] || fail "the keychain's Sparkle key does not match SUPublicEDKey"
command -v dmgbuild >/dev/null 2>&1 || command -v uvx >/dev/null 2>&1 || command -v pipx >/dev/null 2>&1 ||
  fail "dmgbuild not found: brew install uv (packaging/dmg/README.md)"
# The DMG's volume is named "Nitsy <version>" (VOLUME_NAME in packaging/dmg/dmg.conf); a mounted one blocks the build.
[ ! -e "/Volumes/Nitsy $VERSION" ] || fail "a volume named 'Nitsy $VERSION' is mounted; eject it first"
export NITSY_SIGN_IDENTITY="$IDENTITY" NITSY_TEAM_ID="$TEAM_ID"

echo "== Nitsy $VERSION ($BUILD) from $(git rev-parse --short HEAD)"
rm -rf "$DIST" && mkdir -p "$DIST"
git rev-parse HEAD > "$DIST/commit"

# The app is notarized on its own first, so a copy taken out of the DMG passes Gatekeeper even offline; then the DMG.
scripts/build-app.sh release
scripts/notarize.sh build/release/Nitsy.app
scripts/make-dmg.sh build/release/Nitsy.app "$DIST/Nitsy.dmg"
scripts/notarize.sh "$DIST/Nitsy.dmg"
ditto -c -k --keepParent build/release/Nitsy.app.dSYM "$DIST/Nitsy-$VERSION.dSYM.zip"

python3 -I scripts/appcast.py notes CHANGELOG.md "$VERSION" > "$DIST/notes.md"
URL="https://github.com/$REPO/releases/download/v$VERSION/Nitsy.dmg"
SIGNATURE="$("$SPARKLE_BIN/sign_update" -p "$DIST/Nitsy.dmg")"
LENGTH="$(stat -f %z "$DIST/Nitsy.dmg")"
python3 -I scripts/appcast.py add website/appcast.xml --version "$VERSION" --build "$BUILD" --url "$URL" \
  --length "$LENGTH" --signature "$SIGNATURE" --notes-file "$DIST/notes.md" \
  --minimum-system "$(plist LSMinimumSystemVersion)"

SHA256="$(shasum -a 256 "$DIST/Nitsy.dmg" | cut -d' ' -f1)"
sed -e "s/{{VERSION}}/$VERSION/" -e "s/{{SHA256}}/$SHA256/" packaging/homebrew/nitsy.rb.template > "$DIST/nitsy.rb"

echo
echo "Ready in $DIST:"
ls -1 "$DIST"
echo
echo "Next: open $DIST/Nitsy.dmg, install, try it. Then scripts/publish.sh publishes $VERSION."
echo "To abandon: git checkout website/appcast.xml && rm -rf $DIST"
