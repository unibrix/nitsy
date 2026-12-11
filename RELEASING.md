# Releasing

A release is a signed, notarized `Nitsy.dmg` on GitHub Releases, an entry in the update feed
(`website/appcast.xml`, served at https://nitsy.app/appcast.xml) and a cask in the Homebrew tap. Releases are built
on the maintainer's Mac, so the signing certificate and keys never leave it.

## Every release

1. `scripts/set-version.sh 0.2.0` sets the version and raises the build number.
2. Add a `## 0.2.0` section to `CHANGELOG.md`: it becomes the release notes on GitHub and in the update window.
3. Commit both on a branch, open a pull request and merge it once CI passes. Then `git switch main && git pull`.
4. `scripts/release.sh` checks the setup below, builds, notarizes the app and the DMG (a few minutes each), signs
   the update for Sparkle, adds it to `website/appcast.xml` and writes the cask. Everything lands in
   `dist/0.2.0/`; nothing is published yet.
5. Open `dist/0.2.0/Nitsy.dmg`, install it over your copy and try it.
6. `scripts/publish.sh` tags the commit and pushes the tag, creates the GitHub release with the DMG and the debug
   symbols and pushes the cask to the tap. Then it opens a pull request with the feed, waits for its checks (a macOS
   runner can take 20 minutes to start) and merges it; GitHub Pages deploys the feed within a minute or two. If a
   check fails, everything else is already published, and the script prints the command that merges the feed once
   the check has been re-run.

To drop a release built with `release.sh` but not published: `git checkout website/appcast.xml && rm -rf dist/0.2.0`.

Installed copies find the update on their next daily check, or at once with **Check Now** in Settings › Advanced.
Never remove an entry from the feed or a DMG from a published release: installed copies and Homebrew point at them.

## One-time setup

1. **Signing certificate.** A "Developer ID Application" certificate of team 5VX9F84JX2 in the login keychain, and
   its name on the first line of `.signing-identity` (git-ignored):
   `Developer ID Application: UNIBRIXGLOBAL LIMITED (5VX9F84JX2)`. `release.sh` refuses any other team: an update
   signed by another team loses the Accessibility permission, and Sparkle accepts a team change only while the
   update key stays the same.
2. **Notarization.** Create an app-specific password at [account.apple.com](https://account.apple.com) (Sign-In
   and Security › App-Specific Passwords), then store it in the keychain:
   ```sh
   xcrun notarytool store-credentials nitsy-notary --apple-id YOUR_APPLE_ID --team-id 5VX9F84JX2
   ```
3. **Sparkle signing key.** Generate it once; the private key goes into the login keychain:
   ```sh
   swift package resolve
   .build/artifacts/sparkle/Sparkle/bin/generate_keys          # prints the public key
   /usr/libexec/PlistBuddy -c "Add :SUPublicEDKey string THE_PUBLIC_KEY" Support/Info.plist
   ```
   Commit `Support/Info.plist`. Then back the private key up in your password manager:
   `generate_keys -x sparkle-private-key.txt`, store the file's contents, delete the file. **If this key is lost,
   installed copies can never be updated again.**
4. **GitHub.** `gh auth login` with push rights to this repository and to
   [unibrix/homebrew-nitsy](https://github.com/unibrix/homebrew-nitsy), a public repository with a
   README and an empty `Casks/` folder (see `packaging/homebrew/README.md`).
5. **Website.** GitHub Pages for this repository with Source "GitHub Actions" and the custom domain nitsy.app, so
   the feed is live before the first release.
6. **DMG tool.** `brew install uv` (or pipx): `scripts/make-dmg.sh` runs
   [dmgbuild](https://github.com/dmgbuild/dmgbuild) through it to lay out the DMG's window. The window's look is in
   `packaging/dmg/dmg.conf`; see `packaging/dmg/README.md`.

## Testing the update path

The first release, 0.1.0, cannot be updated to anything, so the update path is first exercised by the second release.
Keep a 0.1.0 install, publish 0.1.1, and check that **Check Now** in Settings › Advanced offers it, installs it,
restarts Nitsy, and that the brightness keys still work without granting Accessibility again.