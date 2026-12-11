#!/usr/bin/env bash
# Sets the version in Support/Info.plist, the one place it lives, and raises the build number by one.
# Sparkle compares build numbers, so every release needs a higher one than the last.
#
#   scripts/set-version.sh 0.2.0
set -euo pipefail

VERSION="${1:?usage: $0 VERSION (like 0.2.0)}"
[[ "$VERSION" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]] || { echo "error: version must look like 1.2.3" >&2; exit 2; }

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
PLIST="$ROOT/Support/Info.plist"
BUILD="$(/usr/libexec/PlistBuddy -c "Print :CFBundleVersion" "$PLIST")"
NEXT=$((BUILD + 1))
/usr/libexec/PlistBuddy -c "Set :CFBundleShortVersionString $VERSION" -c "Set :CFBundleVersion $NEXT" "$PLIST"
echo "Nitsy $VERSION, build $NEXT"
grep -q "^## $VERSION\$" "$ROOT/CHANGELOG.md" || echo "Next: add a '## $VERSION' section to CHANGELOG.md"
