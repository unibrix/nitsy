# Notes for AI agents

This folder turns `Nitsy.app` into a drag-to-install DMG. README.md is the guide for people. This file adds what an
agent needs to change it, run it and check the result without guessing. `scripts/make-dmg.sh` is the project's entry
point: it picks the signing identity and calls `make-dmg.sh` here.

## Map

| Path | Role | Edit it? |
| --- | --- | --- |
| `dmg.conf` | Every setting: window and icon layout, colours, arrow, hint line, icons, names, format, signing. | Yes. This is where projects differ. |
| `make-dmg.sh` | Entry point: `App.app` -> DMG. Draws the background, runs dmgbuild, sets the file icon, signs. | Rarely. |
| `make-background.sh` | Entry point: draws `background.png`, `background@2x.png` and `preview.png` into a folder. | Rarely. |
| `inspect-dmg.sh` | Entry point: mounts a DMG hidden and prints its files, background sizes, layout, icons, format, signature. | No. |
| `tools/background.swift` | Draws the background from `DMG_<KEY>` variables, prints the icon name contrast, draws the preview. | For a different look (shapes, text). |
| `tools/dmg_settings.py` | dmgbuild settings. Every value arrives as a `-D` define from `make-dmg.sh`. | Only to use another dmgbuild option. |
| `tools/common.sh` | Loads `dmg.conf`, reads the app bundle, fills `{app}`/`{version}`, calls the background drawer. | When adding a setting (see Rules). |
| `tools/file-icon.swift` | Gives a file a Finder icon through `NSWorkspace.setIcon`. | No. |

## How the pieces connect

`dmg.conf` is sourced by both entry scripts. From there the values take two routes that must agree:

- Picture: `draw_background` in `tools/common.sh` exports each setting as `DMG_<KEY>`, and `tools/background.swift`
  draws the arrow between the icon spots it reads from them.
- Finder layout: `make-dmg.sh` passes the same window and icon numbers to dmgbuild with `-D`, and
  `tools/dmg_settings.py` writes them into the image's `.DS_Store`.

dmgbuild (pinned in `make-dmg.sh`, run through `uvx` or `pipx run` when it is not on PATH) builds the image without
opening Finder. It merges `NAME.png` and `NAME@2x.png` into one Retina TIFF and copies the volume icon in.

## Changing the look

1. In `dmg.conf`, set the colours (`BG_TOP`, `BG_BOTTOM`, `ARROW_COLOR`, `HINT_COLOR`) and `HINT_TEXT`, and the window
   size and icon spots if needed. The scripts find `tools/` next to themselves, so keep the files together.
2. Run `./make-background.sh <scratch folder> path/to/Nitsy.app`. Look at `preview.png` (it is an image; view it) and
   read the printed contrast. Aim for 4.5:1 in both modes and accept nothing under 3:1. Repeat until it looks right.
3. Run `NITSY_SIGN_IDENTITY=- scripts/make-dmg.sh path/to/Nitsy.app <scratch folder>/Nitsy.dmg` for an unsigned test
   image, then `./inspect-dmg.sh` on it.
4. Mount the test image hidden (`hdiutil attach -nobrowse -mountpoint <scratch folder>/mnt`) and run
   `codesign --verify --deep --strict` on the app inside: packaging must not change the signed bundle.
5. `scripts/release.sh` calls `scripts/make-dmg.sh` after the app is signed and notarized, and notarizes the DMG.

## Rules

- Layout numbers (window size, icon size, icon spots) live only in `dmg.conf`. Never hard-code them elsewhere.
- Icon positions are icon centres, in points, from the window's top-left corner.
- A custom background must be exactly the window size in pixels, with a `@2x` file at twice that next to it. Finder
  does not scale it.
- Keep text 40 points or more above the window's bottom edge (`HINT_BOTTOM`).
- Order: file icon, sign, notarize, staple.
- `{app}` and `{version}` work in `VOLUME_NAME`, `DMG_NAME` and `HINT_TEXT`.
- To add a setting for the picture, add its name to the list in `draw_background` (`tools/common.sh`) and read
  `DMG_<NAME>` in `background.swift`. For the Finder layout, pass `-D name=...` in `make-dmg.sh` and read
  `defines["name"]` in `tools/dmg_settings.py`.
- The scripts run under macOS's `/bin/bash` 3.2 with `set -euo pipefail`: no associative arrays, `${var,,}` or
  `mapfile`, and add `|| true` to a pipeline that may fail harmlessly.

## Mistakes already made once

- `NSImage` + `lockFocus` draws at the screen's scale. On a Retina Mac the 1x PNG came out twice as big, and Finder
  showed the background doubled with the icons off their spots. `render()` draws into an exact-pixel sRGB `CGContext`.
- `NSGradient(starting:ending:)` interpolates in its own colour space. The gradients pass `colorSpace: .sRGB`.
- `NSBitmapImageRep.colorAt(x:y:)` followed by `usingColorSpace` returned shifted values. The contrast check reads raw
  bytes with `getPixel`.
- `find | head` under `pipefail` ended the script without a message when an app had no `Contents/Resources`.
- Setting the file icon with `DeRez`/`Rez` needs `sips -i` on the `.icns` first, which modifies that file.
  `file-icon.swift` only reads it.
- dmgbuild's `hide_extensions` wrote Finder information onto the app bundle, and `codesign --verify --strict` then
  rejected the notarized app inside the DMG ("resource fork, Finder information, or similar detritus not allowed").
  `tools/dmg_settings.py` no longer sets it.

## Checking work

- `inspect-dmg.sh` checks everything that can be checked without Finder.
- `preview.png` is these scripts' own drawing, not a screenshot. Finder's real window is the final word.
- Opening a DMG in Finder puts a window on the user's screen: ask first. Otherwise, give them the DMG's path and say
  what to look at: the icon names in their appearance, the bottom strip, and whether the arrow sits between the icons.
- Signing with a Developer ID uses the user's keychain, and notarizing uploads to Apple with their account. Run them
  only when asked.

## Not exercised yet

This was tested with an unsigned image, the `uvx` route, `ULFO` and `HFS+`. The `pipx` route, `UDZO`, `APFS` and the
file icon (`FILE_ICON`, off here) have not been run. Check them the first time they are used.
Developer ID signing and notarization of the DMG happen in `scripts/release.sh`, which checks the result with
`stapler validate`.
