# Nitsy

[![CI](https://github.com/unibrix/nitsy/actions/workflows/ci.yml/badge.svg?branch=main)](https://github.com/unibrix/nitsy/actions/workflows/ci.yml)
[![Latest release](https://img.shields.io/github/v/release/unibrix/nitsy?label=release)](https://github.com/unibrix/nitsy/releases/latest)
[![License: MIT](https://img.shields.io/github/license/unibrix/nitsy)](LICENSE)
![macOS 13 or later, Apple Silicon](https://img.shields.io/badge/macOS-13%2B%20%C2%B7%20Apple%20Silicon-black?logo=apple)

Free, open-source brightness control for external monitors on Apple Silicon Macs. The keyboard's brightness keys
and a menu bar slider change the monitor's real backlight over DDC/CI, with macOS's own brightness popup, and
Nitsy puts the level back after sleep, unlock and dock reconnects. Built for a MacBook running closed in a dock.

<p align="center">
  <img src="website/images/menu-light.webp" width="320" alt="Nitsy's menu: brightness sliders for a DELL U2723QE at 55% and an LG 27UP850 at 40%, set to Separate">
</p>

## Install

- **Download** [Nitsy.dmg](https://github.com/unibrix/nitsy/releases/latest/download/Nitsy.dmg), open it and
  drag Nitsy to Applications.
- **Homebrew**: `brew install --cask unibrix/nitsy/nitsy`

Nitsy is signed and notarized by Apple. It updates itself: on its second launch it asks whether to check for updates
automatically, and **Check Now** in Settings › Advanced checks right away.

Needs an Apple Silicon Mac with macOS 13 Ventura or later, and a monitor with DDC/CI turned on in its own on-screen
menu (most have it on). The brightness keys also need the Accessibility permission, which Nitsy asks for.

## What it does

- Controls third-party monitors over DDC/CI (USB-C, Thunderbolt, DisplayPort, HDMI) on Apple Silicon Macs.
- The brightness keys show macOS's own popup: on macOS 27 the banner that drops from the menu bar, or the Classic
  bezel. Either can also show the level as a percentage.
- **Option+Shift** with a brightness key moves a quarter step, as on the built-in screen; the **Fine** step size
  halves every step.
- A slider per monitor in the menu bar, drawn like the system's brightness banner.
- One external monitor: the brightness keys drive it. Several: choose **Unified** (all move together) or
  **Separate** (keys drive the display under the pointer).
- Leaves the built-in panel and Apple displays to macOS: keys pressed over them pass through untouched.
- Remembers each monitor's level by its EDID identity and restores it after wake, unlock and reconnect, never below
  a per-display floor.
- Optional automatic brightness: monitors follow the built-in or an Apple display, which macOS adjusts to the room's
  light, or with the lid closed the time of day (sunrise and sunset for your time zone, no location access). Your
  own changes teach each monitor how bright you like it.
- In English, Ukrainian, Polish, French, Spanish, German, Japanese and Simplified Chinese, following the Mac's
  language.

Not supported: Intel Macs, Apple displays (macOS controls those), dimming below the monitor's minimum, contrast and
volume.

## The popup

<p align="center">
  <img src="website/images/popup-banner.webp" width="365" alt="The macOS brightness banner: a glass bar with a sun icon and ten of sixteen segments lit">
  &nbsp;
  <img src="website/images/popup-classic.webp" width="200" alt="The Classic brightness popup: a square bezel with a sun and nine and a half of sixteen chiclets lit">
</p>

On macOS 27, Nitsy shows the banner macOS itself drops from the menu bar for the built-in screen, under Nitsy's icon;
drag its slider to set a level. **Classic** is the square bezel the Mac has shown for years, and where macOS has no
banner Nitsy shows that one. Settings › Appearance chooses between them and adds the percentage.

## Settings

<p align="center">
  <img src="docs/previews/settings-general.png" width="400" alt="Nitsy's General settings: launch at login, brightness keys, several displays and automatic brightness">
  &nbsp;
  <img src="docs/previews/settings-appearance.png" width="400" alt="Nitsy's Appearance settings: the popup's style and percentage, and the menu's percentage">
</p>

- **General**: launch at login; the brightness keys and their step size; how several monitors behave; automatic
  brightness, restores and pausing while only Apple displays are connected.
- **Appearance**: the popup's style, and whether the popup and the menu show the percentage.
- **Displays**: per monitor, whether Nitsy controls it, the lowest level a restore may set, and DDC timing for
  monitors that need it.
- **Advanced**: updates, safe mode, rescanning, and diagnostics to paste into an issue.

## Private macOS APIs

macOS has no public API for DDC/CI or for the system's brightness popup, so Nitsy uses private ones, like every
other app in this space. A macOS update can change them; Nitsy checks for each one when it starts and falls back
instead of crashing:

| What | Used for | When it is missing |
| --- | --- | --- |
| `IOAVService` I2C functions (IOKit) | Talking to the monitor | No DDC: the menu says no display was found |
| `CoreDisplay` display info | Monitor names and identities | Names from the EDID only |
| `DisplayServices` brightness | Automatic brightness following the built-in display | Follows the time of day instead |
| `SystemBannerUI` (macOS 27) | The system's brightness banner | The Classic popup |
| `OSD.framework` | The Classic brightness popup | Nitsy's own copy of it |

For the same reason Nitsy cannot be in the Mac App Store.

## Privacy

No account, no analytics, no data leaves your Mac. The only network traffic is the update check, if you allow it:
Nitsy reads [nitsy.app/appcast.xml](https://nitsy.app/appcast.xml) about once a day, and downloads an update from
GitHub when you choose to install it. Monitor settings stay in `~/Library/Application Support/Nitsy`.

## Permissions and safety

- **Accessibility**: needed for the brightness keys. Without it the sliders and restores still work.
- **Safe mode**: hold **Shift** while Nitsy starts to skip every automatic brightness change for that session, the
  escape hatch if a saved value ever leaves a screen too dark. Unplugging and replugging the monitor also resets it.
- **Other brightness apps**: while BetterDisplay, MonitorControl or Lunar runs, Nitsy leaves the keys and automatic
  restores to it. "Use Nitsy for the keys" in the menu overrides this.

## When a monitor does not respond

Check that DDC/CI is on in the monitor's own menu. Some docks, KVM switches and HDMI adapters do not pass DDC
through; try another port or cable. If it still does not work, open an issue with the monitor's model and the
report from **Settings › Advanced › Diagnostics › Copy**.

## Build from source

```sh
swift build                      # everything, debug
scripts/build-app.sh             # build/release/Nitsy.app, ad hoc signed
open build/release/Nitsy.app
```

Needs Xcode 16 or later: the package builds in Swift 6 language mode, with strict concurrency checking. Ad hoc
builds get a new code identity on every build, so macOS asks for Accessibility again after a rebuild. Debug bundles
never check for updates. [ARCHITECTURE.md](ARCHITECTURE.md) explains how the code fits together,
[CONTRIBUTING.md](CONTRIBUTING.md) how to work on it, and [RELEASING.md](RELEASING.md) how releases are made.

### Developer harness

```sh
swift run nitsy-cli list         # displays and their I2C services
swift run nitsy-cli probe        # registry, EDIDs, pairing scores, test reads
swift run nitsy-cli get          # current brightness
swift run nitsy-cli set 40%      # write with read-back (refuses < 5% without --allow-dark)
swift run nitsy-cli stress       # 200 rapid coalesced writes, ends on the start value
```

Debug app builds also accept `--render-previews DIR` (draws the menu, the settings and Nitsy's own bezel to PNGs
offscreen, as in `docs/previews`), `--show-osd 0.5 [systemBanner|classic] [--percent]` (shows the brightness popup
once) and `--capture-popups DIR [--variants]` (shows each popup over a backdrop and captures it, for the website;
`--variants` adds the percentage and Nitsy's own bezel). Run the built app with `-AppleLanguages "(de)"` to see
another language.

### Translations

Each language is `Support/Localization/<lang>.lproj/Localizable.strings`, keyed by the English text, and
`scripts/build-app.sh` copies them into the app. After changing any text the app shows, run
`scripts/check-localizations.sh`: the compiler lists every string in the code, and the script reports any language
that misses one, keeps one the code no longer has, or changes a `%@` / `%lld` placeholder. Diagnostics stay English.

## Layout

| Path | What |
| --- | --- |
| `Sources/DDCKit` | Talks to monitors: display discovery and pairing, MCCS frames, I2C through the display pipe's private IOAVService functions, paced per-display control. No AppKit |
| `Sources/NitsyCore` | The app's pure logic: key steps, key routing, display modes, automatic-brightness curves, the sun's position. No AppKit, no hardware |
| `Sources/Nitsy` | The menu bar app (see [ARCHITECTURE.md](ARCHITECTURE.md)) |
| `Sources/nitsy-cli` | Developer harness for DDCKit |
| `Support/` | Info.plist, entitlements, icon, translations (one `.lproj` per language) |
| `Vendor/` | Link stubs for the private SystemBannerUI framework (see `Vendor/README.md`) |
| `Tests/` | DDCKit against a simulated DDC monitor; NitsyCore's logic |
| `scripts/` | Building, packaging, notarizing and releasing the app; the translation check |
| `packaging/homebrew/` | The Homebrew cask |
| `website/` | [nitsy.app](https://nitsy.app), including the update feed `appcast.xml` |
| `docs/` | Measured monitor behaviour (`hardware/`), UI renders (`previews/`) |

## License

MIT, see [LICENSE](LICENSE). Sparkle, the update framework, is MIT licensed too.
