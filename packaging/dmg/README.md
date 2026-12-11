# DMG

Packs `Nitsy.app` into the drag-to-install DMG people download. The DMG opens to a window with a background, the app,
an arrow and an Applications link, and the mounted volume gets the app's icon. `scripts/make-dmg.sh` calls
`make-dmg.sh` here, and `scripts/release.sh` calls that.

## Files

| File | What it does |
| --- | --- |
| `make-dmg.sh` | Builds the DMG. |
| `make-background.sh` | Draws only the background and a preview, for tuning the look. |
| `inspect-dmg.sh` | Shows what a built DMG holds (files, background, layout, icons, signature) without opening Finder. |
| `dmg.conf` | Every setting: window, icon spots, colours, arrow, hint line, icons, names, format, signing. |
| `tools/background.swift` | Draws the background (used by both scripts). |
| `tools/dmg_settings.py` | Settings for `dmgbuild`, filled in from `dmg.conf`. |
| `tools/file-icon.swift` | Puts an icon on the `.dmg` file (off for Nitsy: `FILE_ICON="none"`). |
| `tools/common.sh` | Shell helpers shared by the two scripts. |
| `AGENTS.md` | Notes for AI coding agents: what to edit, the rules, past mistakes, how to check work. |

## Needs

- Xcode or its command line tools (`xcode-select --install`), for `swift` and `codesign`.
- [dmgbuild](https://github.com/dmgbuild/dmgbuild) 2.x, which needs Python 3.11+. Nothing to install if `uv` or `pipx`
  is present: `make-dmg.sh` runs it through `uvx` or `pipx run`. Otherwise `brew install uv`.

## Use

```sh
# Tune the look: open /tmp/dmg-look/preview.png, edit dmg.conf, run again.
packaging/dmg/make-background.sh /tmp/dmg-look build/release/Nitsy.app

# Build (signed with the identity scripts/build-app.sh uses; an ad hoc app gets an unsigned DMG):
scripts/make-dmg.sh build/release/Nitsy.app /tmp/Nitsy.dmg

# Check what went in, without opening Finder:
packaging/dmg/inspect-dmg.sh /tmp/Nitsy.dmg
```

The scripts read the app's name, version (`CFBundleShortVersionString`) and icon (`CFBundleIconFile`) from the bundle.

## How it works

1. `background.swift` draws `background.png` at the window size and `background@2x.png` at twice that. It draws into
   sRGB bitmaps with exact pixel sizes. `NSImage` + `lockFocus` would draw at the screen's scale: on a Retina Mac the
   1x file would come out twice as big, and Finder would show it doubled with the icons in the wrong places.
2. `dmgbuild` builds the image without opening Finder. It copies the app in, adds the Applications link, merges the
   two backgrounds into one Retina TIFF and adds the volume icon (`.VolumeIcon.icns`). It also writes the `.DS_Store`
   that tells Finder the window size, icon size, positions and background.
3. `codesign` signs the DMG last, so the signature is made on the finished file. `scripts/release.sh` then notarizes
   and staples it.

## Worth knowing

- **One set of numbers.** Icon positions (centres, in points from the window's top-left corner) and the window size
  live only in `dmg.conf`. The background's arrow and Finder's layout both come from them, so they always match.
- **Icon names follow the system appearance.** Finder draws them in dark text in Light mode and light text in Dark
  mode, and a DMG cannot change that. The mid-tone background keeps both readable. `make-background.sh` prints the
  contrast for the colours in `dmg.conf`, and `preview.png` shows both modes. A white or near-black background will
  lose the names in one of them.
- **Keep text off the bottom edge.** Depending on how Finder sizes the window, the bottom ~30 points of the picture can
  end up under the window edge. `HINT_BOTTOM` defaults to 46.
- **The hint line is in one language**, since it is part of the picture. `HINT_TEXT=""` leaves it out.
- **The version is in the volume name** ("Nitsy 0.1.0"). A build mounted earlier under the same name can make the
  next build fail with "Operation not permitted"; `scripts/release.sh` checks for one before it starts.
- **Nothing may touch the app bundle.** The app in the DMG is already signed, notarized and stapled. A Finder flag on
  the bundle (dmgbuild's `hide_extensions`, a custom icon) makes a strict signature check fail, so none is set.
