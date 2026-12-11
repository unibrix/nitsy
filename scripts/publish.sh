#!/usr/bin/env bash
# Publishes what scripts/release.sh built, in the order that never points anyone at a missing file:
#   1. tags the release commit, which must already be on main (merged through a pull request), and pushes the tag
#   2. creates the GitHub release with the DMG and the debug symbols (the download button now gets it)
#   3. pushes the cask to the Homebrew tap
#   4. opens a pull request with website/appcast.xml, waits for its checks and merges it (Pages then deploys the feed
#      and installed copies see the update); main accepts changes only through pull requests
#
#   scripts/publish.sh
set -euo pipefail

REPO="unibrix/nitsy"
TAP="unibrix/homebrew-nitsy"

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT"
fail() { echo "error: $*" >&2; exit 1; }

VERSION="$(/usr/libexec/PlistBuddy -c "Print :CFBundleShortVersionString" Support/Info.plist)"
DIST="$ROOT/dist/$VERSION"
for file in Nitsy.dmg "Nitsy-$VERSION.dSYM.zip" notes.md nitsy.rb commit; do
  [ -f "$DIST/$file" ] || fail "$DIST/$file is missing; run scripts/release.sh"
done
COMMIT="$(cat "$DIST/commit")"
[ "$(git rev-parse HEAD)" = "$COMMIT" ] || fail "HEAD moved since scripts/release.sh built $COMMIT"
[ "$(git status --porcelain)" = " M website/appcast.xml" ] || fail "expected website/appcast.xml as the only change"
git rev-parse -q --verify "refs/tags/v$VERSION" >/dev/null && fail "tag v$VERSION already exists"
xcrun stapler validate -q "$DIST/Nitsy.dmg" || fail "the DMG has no notarization ticket"

git fetch -q origin main
git merge-base --is-ancestor "$COMMIT" origin/main || fail "$COMMIT is not on origin/main; merge its pull request, then release from main"

echo "== Publishing Nitsy $VERSION"
git tag -a "v$VERSION" -m "Nitsy $VERSION" "$COMMIT"
git push origin "v$VERSION"

gh release create "v$VERSION" "$DIST/Nitsy.dmg" "$DIST/Nitsy-$VERSION.dSYM.zip" \
  --repo "$REPO" --verify-tag --title "Nitsy $VERSION" --notes-file "$DIST/notes.md"

WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT
gh repo clone "$TAP" "$WORK/tap" -- -q
mkdir -p "$WORK/tap/Casks"
cp "$DIST/nitsy.rb" "$WORK/tap/Casks/nitsy.rb"
git -C "$WORK/tap" add Casks/nitsy.rb
# The tap clone would take the global git identity; commit as this repository's author instead.
git -C "$WORK/tap" -c user.name="$(git config user.name)" -c user.email="$(git config user.email)" commit -q -m "nitsy $VERSION"
git -C "$WORK/tap" push -q

BRANCH="release/v$VERSION-feed"
git switch -q -c "$BRANCH"
git add website/appcast.xml
git commit -q -m "Publish Nitsy $VERSION in the update feed"
git push -q -u origin "$BRANCH"
git switch -q main
gh pr create --repo "$REPO" --base main --head "$BRANCH" --title "Publish Nitsy $VERSION in the update feed" \
  --body "Adds $VERSION to website/appcast.xml. The release is live: https://github.com/$REPO/releases/tag/v$VERSION"

# Merged here once the checks pass, not by GitHub's auto-merge: auto-merge writes the commit with the email from the
# account's settings, and it refuses a no-reply address. This way the commit carries this repository's git identity.
MERGE="gh pr merge $BRANCH --repo $REPO --squash --delete-branch --author-email $(git config user.email)"
# pass, fail or pending, for the pull request's required checks. Nothing reported yet counts as pending.
checks_state() {
  local buckets
  buckets="$(gh pr checks "$BRANCH" --repo "$REPO" --required --json bucket --jq '[.[].bucket] | join(" ")' 2>/dev/null || true)"
  case " $buckets " in
    *" fail "* | *" cancel "*) echo fail ;;
    "  " | *" pending "*) echo pending ;;
    *) echo pass ;;
  esac
}
echo "Waiting for the feed pull request's checks (a macOS runner can take 20 minutes to start)"
STATE=pending
for _ in $(seq 1 180); do
  STATE="$(checks_state)"
  [ "$STATE" = pending ] || break
  sleep 20
done
[ "$STATE" = pass ] || fail "the feed pull request's checks did not pass ($STATE). Everything else is published; re-run the failed check on GitHub, then: $MERGE && git pull"
$MERGE
git pull -q --ff-only
git branch -D "$BRANCH" >/dev/null 2>&1 || true

echo
echo "Published Nitsy $VERSION:"
echo "  https://github.com/$REPO/releases/tag/v$VERSION"
echo "  feed: https://nitsy.app/appcast.xml (live once Pages deploys it, a minute or two)"
echo "  brew install --cask ${TAP%/homebrew-*}/${TAP#*/homebrew-}/nitsy"
