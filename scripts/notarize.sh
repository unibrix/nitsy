#!/usr/bin/env bash
# Sends a signed Nitsy.app or DMG to Apple's notary service, waits for the verdict and staples the ticket to it, so
# Gatekeeper accepts it even offline.
#
#   scripts/notarize.sh build/release/Nitsy.app
#   scripts/notarize.sh dist/0.1.0/Nitsy.dmg
#
# Needs (once) a notarytool keychain profile, by default named "nitsy-notary" (NOTARY_PROFILE overrides it):
#   xcrun notarytool store-credentials nitsy-notary --apple-id YOU@EXAMPLE.COM --team-id TEAMID
# with an app-specific password from account.apple.com. See RELEASING.md.
set -euo pipefail

TARGET="${1:?usage: $0 PATH_TO_APP_OR_DMG}"
PROFILE="${NOTARY_PROFILE:-nitsy-notary}"
[ -e "$TARGET" ] || { echo "error: $TARGET not found" >&2; exit 1; }

case "$TARGET" in
  *.app)
    # The service takes a zip of the app; the ticket is stapled to the app itself.
    WORK="$(mktemp -d)"
    trap 'rm -rf "$WORK"' EXIT
    UPLOAD="$WORK/$(basename "$TARGET" .app).zip"
    ditto -c -k --keepParent "$TARGET" "$UPLOAD"
    ;;
  *.dmg) UPLOAD="$TARGET" ;;
  *) echo "error: expected a .app or .dmg" >&2; exit 2 ;;
esac

# On a rejection, `xcrun notarytool log <submission id> --keychain-profile "$PROFILE"` says why.
xcrun notarytool submit "$UPLOAD" --keychain-profile "$PROFILE" --wait
xcrun stapler staple "$TARGET"
xcrun stapler validate "$TARGET"

if [ "${TARGET##*.}" = app ]; then
  spctl --assess --type execute --verbose "$TARGET"
else
  spctl --assess --type open --context context:primary-signature --verbose "$TARGET"
fi
echo "Notarized and stapled $TARGET"
