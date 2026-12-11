# CLAUDE.md

Guidance for Claude Code in this repository. Read README.md and ARCHITECTURE.md for what Nitsy is and how it fits
together; this file only adds what an agent needs on top.

## Build and check

```sh
swift build                                   # compiles everything; zero warnings expected (Swift 6, strict concurrency)
scripts/build-app.sh debug                    # build/debug/Nitsy.app (no update feed)
build/debug/Nitsy.app/Contents/MacOS/Nitsy --render-previews DIR   # menu + Settings to PNGs, offscreen, no hardware
scripts/check-localizations.sh                # after any change to text the app shows
```

- Look at UI changes through `--render-previews`, not by launching the app: an installed Nitsy is usually running and
  driving the maintainer's monitor. Refresh `docs/previews` when the UI changes, and the site's screenshots with
  `website/tools/render_screens.sh` (same renderer, `--render-website`). The brightness popups on the site come from
  `website/tools/capture_popups.sh` (`--capture-popups`), which shows them on the real screen.
- Never run `nitsy-cli set`/`stress`, `--show-osd` or `--capture-popups` without saying so first: they visibly change
  the real monitor or take over its screen.
- New user-facing strings go into all eight `Support/Localization/*.lproj/Localizable.strings`.

## Releases

`scripts/release.sh` and `scripts/publish.sh` sign with the maintainer's Developer ID, talk to Apple's notary
service, push to GitHub and update the Homebrew tap. Only run them when asked. See RELEASING.md.

## Layout notes

- `website/` is nitsy.app (static HTML, deployed by `.github/workflows/pages.yml`). It has its own `CLAUDE.md` and
  `TODO.md`, git-ignored on purpose.
- `website/appcast.xml` is the update feed every installed copy reads. Only `scripts/release.sh` edits it.
- `Vendor/SystemBannerUI.framework` holds hand-written stubs, not Apple code; see `Vendor/README.md`.
- DMG packaging lives in `packaging/dmg/`. Read `packaging/dmg/AGENTS.md` before changing or running it.
