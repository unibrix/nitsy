# Changelog

Each release's section is its release notes: scripts/release.sh copies it into the GitHub release and the in-app
update window. Newest first.

## 0.1.0

The first public release.

- The brightness keys and a menu bar slider change your monitor's real backlight over DDC/CI, with macOS's own
  brightness popup. The popup can show the level as a percentage.
- One monitor, or several: **Unified** moves them all together, **Separate** gives each its own slider and the keys
  follow the pointer.
- Puts each monitor's brightness back after sleep, unlock and dock reconnects, never below a floor you set.
- Optional automatic brightness: monitors follow the built-in or an Apple display, or the time of day.
- Leaves the built-in panel and Apple displays to macOS.
- Hold Shift while Nitsy starts for safe mode, which skips every automatic change for that session.
- Checks for updates, if you allow it, and installs them in place.
- In English, Ukrainian, Polish, French, Spanish, German, Japanese and Simplified Chinese.
