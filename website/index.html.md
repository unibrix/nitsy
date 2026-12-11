<!-- AUTO-GENERATED from index.html. Do not edit by hand; edit the HTML and run python3 scripts/html_to_md.py. -->

> **Markdown version** of [https://nitsy.app/](https://nitsy.app/) — a clean, agent-friendly mirror of the HTML page.

# Brightness keys for your external monitor

Nitsy is a free, open-source menu bar app for Apple Silicon Macs. The keyboard's brightness keys and a menu bar slider change your monitor's real backlight over DDC/CI, with macOS's own brightness popup, and Nitsy puts the level back after sleep and reconnects.

[Download for Mac](https://github.com/unibrix/nitsy/releases/latest/download/Nitsy.dmg)
[Install with Homebrew](#install)

- Free and open source
- Signed and notarized by Apple
- Apple Silicon, macOS 13 or later
- No account, no tracking

![Nitsy's menu: brightness sliders for a DELL U2723QE at 55% and an LG 27UP850 at 40%, set to Separate](https://nitsy.app/images/menu-light.webp?v=2)

## What it does

macOS dims the built-in screen and Apple's own displays, and leaves every other monitor at whatever its buttons were last set to. Nitsy fills that gap, and was built for a MacBook running closed in a dock.

Brightness keys for the monitor
:   The keys change the monitor's own backlight, not a dimming layer over the picture, and show macOS's brightness popup.

A slider in the menu bar
:   One slider per monitor, for when the keyboard is out of reach or you want an exact level.

Several monitors
:   Unified moves them all together. Separate gives each its own slider, and the keys adjust the display under the pointer.

Brightness that stays put
:   Nitsy remembers each monitor's level and puts it back after sleep, unlock and dock reconnects, never below a floor you set.

Automatic brightness, if you want it
:   Monitors follow the built-in or an Apple display, which macOS adjusts to the room. With the lid closed they follow the time of day, from sunrise and sunset for your time zone, without location access. Your own changes teach each monitor how bright you like it.

Leaves macOS alone
:   The built-in screen and Apple displays stay with macOS: keys pressed over them pass straight through.

Safe mode
:   Hold Shift while Nitsy starts to skip every automatic brightness change for that session.

Keeps itself up to date
:   Signed and notarized by Apple, and installs its own updates in place when you allow it.

Private
:   No account and no analytics. The only network traffic is the update check, if you allow it.

Eight languages
:   English, Ukrainian, Polish, French, Spanish, German, Japanese and Simplified Chinese, following your Mac's language.

## Keys that work like the Mac's

On the monitor, the brightness keys behave as they do on the built-in screen, down to the popup macOS draws.

![The macOS brightness banner: a glass bar with a sun icon and ten of sixteen segments lit](https://nitsy.app/images/popup-banner.webp?v=1)

### The macOS banner

On macOS 27, the banner drops from the menu bar, the same one macOS shows for the built-in screen. Drag its slider to set a level.

![The Classic brightness popup: a square bezel with a sun and nine and a half of sixteen chiclets lit](https://nitsy.app/images/popup-classic.webp?v=1)

### Classic

The square popup the Mac has shown for years. Where macOS has no banner, Nitsy shows this one, and on macOS 27 you can choose it in Settings.

Option+Shift for quarter steps
:   Hold Option and Shift while pressing a brightness key to move a quarter step, as on the built-in screen. The Classic popup above shows nine and a half chiclets after two of them.

Choose the step size
:   Normal moves in 16 steps, like the Mac's own keys. Fine moves in 32, for every press.

## How it works

Three steps, about a minute.

![Nitsy's menu asking for the Accessibility permission, with an Allow link above the monitor's slider](https://nitsy.app/images/how-allow-light.webp?v=2)

### Allow the keys once

Open Nitsy and it sits in the menu bar. The brightness keys need the Accessibility permission, and the menu takes you there. The sliders work without it.

![Nitsy's menu with two monitors, each marked Auto](https://nitsy.app/images/how-auto-light.webp?v=2)

### Press a key, or drag

The monitor's backlight follows, with macOS's brightness popup. With automatic brightness on, each monitor shows Auto and follows the room or the time of day.

![Nitsy's General settings: launch at login, brightness keys, several displays, and automatic brightness following the time of day](https://nitsy.app/images/how-settings-light.webp?v=2)

### Set it up once

Settings chooses how several monitors behave, which popup you see, how big a step each key press takes, and whether brightness comes back after sleep.

## Install

Free, either way. Both install the same app, signed and notarized by Apple, and Nitsy keeps itself up to date.

### Download

Open Nitsy.dmg and drag Nitsy to Applications. Every release is also on [GitHub](https://github.com/unibrix/nitsy/releases).

[Download for Mac](https://github.com/unibrix/nitsy/releases/latest/download/Nitsy.dmg)

### Homebrew

One line in Terminal:

`brew install --cask unibrix/nitsy/nitsy`

- An Apple Silicon Mac (M1 or later) with macOS 13 Ventura or later.
- A monitor with DDC/CI turned on in its own menu. Most have it on.
- For the brightness keys, the Accessibility permission. Nitsy asks for it.

## Stated plainly

Nitsy changes one thing on your monitor: its brightness, through DDC/CI, the standard way a computer adjusts a monitor's settings, so the monitor's own menu shows the same value. It does not change contrast, volume or the input, and it cannot go below the monitor's minimum brightness.

It needs an Apple Silicon Mac and a monitor that answers DDC/CI. Most do, but some docks, KVM switches and HDMI adapters do not pass it through, and then another port or cable usually helps. Intel Macs are not supported.

macOS has no public interface for any of this, so Nitsy uses private ones, like every app of its kind, which is also why it is not on the Mac App Store. A macOS update can change them. Nitsy checks for each one when it starts and falls back instead of crashing.

## Nitsy at a glance

What it is
:   A free, open-source menu bar app that controls the brightness of external monitors on Apple Silicon Macs over DDC/CI.

Who it is for
:   Anyone with a third-party monitor on an Apple Silicon Mac, especially a MacBook running closed in a dock.

Works with
:   Monitors with DDC/CI over USB-C, Thunderbolt, DisplayPort or HDMI. Not the built-in screen or Apple displays, which macOS controls.

Brightness keys
:   The Mac's brightness keys, with macOS's own popup. Option+Shift moves a quarter step; Fine step size halves every step.

Requirements
:   An Apple Silicon Mac with macOS 13 Ventura or later. The brightness keys need the Accessibility permission.

Where to get it
:   A signed, notarized download from [GitHub](https://github.com/unibrix/nitsy/releases/latest), or Homebrew: `brew install --cask unibrix/nitsy/nitsy`.

Price
:   Free. No ads, no subscription, no in-app purchases.

Source code
:   On [GitHub](https://github.com/unibrix/nitsy), under the MIT license.

Account and data
:   No account and no analytics. Settings stay on your Mac; the only network traffic is the update check, if you allow it.

Languages
:   English, Ukrainian, Polish, French, Spanish, German, Japanese, Simplified Chinese.

## Frequently asked questions

### Does Nitsy work with my monitor?

Most likely, if it is a third-party monitor with DDC/CI turned on in its own on-screen menu, which most have on by default. It works over USB-C, Thunderbolt, DisplayPort and HDMI, but some docks, KVM switches and HDMI adapters do not pass DDC/CI through. If Nitsy's menu says no external display with DDC was found, try another port or cable. Still nothing? [Tell us about the monitor](https://github.com/unibrix/nitsy/issues/new/choose).

### Which Macs does Nitsy run on?

Apple Silicon Macs (M1 and later) with macOS 13 Ventura or later. Intel Macs are not supported. The built-in screen and Apple displays stay with macOS, which already controls them.

### Why does Nitsy need the Accessibility permission?

macOS lets an app see the brightness keys only with the Accessibility permission. Nitsy listens to the brightness and media keys, never to what you type, and the menu bar sliders work without the permission.

### Can I change the brightness in smaller steps?

Yes. Hold Option and Shift while pressing a brightness key to move a quarter step, as on the Mac's built-in screen. For smaller steps all the time, set Step size to Fine in Settings: 32 steps instead of 16.

### What if a monitor ends up too dark?

Hold Shift while Nitsy starts: safe mode skips every automatic brightness change for that session. Unplugging and replugging the monitor also resets it, and Nitsy never restores a level below the floor set for each monitor in Settings.

### Can Nitsy run alongside BetterDisplay, MonitorControl or Lunar?

Yes. While one of them runs, Nitsy leaves the brightness keys and automatic restores to it, so the two do not fight over the monitor. One click in Nitsy's menu takes them back.

### Why is Nitsy not on the Mac App Store?

macOS has no public interface for talking to monitors over DDC/CI, so Nitsy uses private ones, like every app of its kind, and the Mac App Store does not allow that. Nitsy is signed and notarized by Apple instead.

### What does Nitsy cost?

Nothing. Nitsy is free and open source under the MIT license, with no ads, no subscription and no in-app purchases.

### Does Nitsy collect any data?

No. Nitsy has no account and no analytics, and its settings stay on your Mac. The only network traffic is the update check, if you allow it: Nitsy reads [nitsy.app/appcast.xml](https://nitsy.app/appcast.xml) about once a day and downloads an update from GitHub when you install one. The [privacy policy](https://nitsy.app/privacy.html.md) has the details.

### How does Nitsy update?

Nitsy updates itself. On its second launch it asks whether to check for updates automatically, and Check Now in Settings › Advanced checks at once. Updates are signed, and Nitsy installs them in place and restarts.

### How do I uninstall Nitsy?

Quit Nitsy from its menu and move it from Applications to the Trash. Its settings are in `~/Library/Application Support/Nitsy`. If you installed it with Homebrew, `brew uninstall --zap --cask nitsy` removes the app and its settings.

## Questions people ask

### Why don't the brightness keys work on an external monitor on a Mac?

Because macOS only controls the brightness of the built-in screen and Apple's own displays. Other monitors take brightness commands over DDC/CI, which macOS does not send, so the keys do nothing for them until an app such as Nitsy sends those commands.

### How do I change an external monitor's brightness on a Mac?

Use the monitor's own buttons, or an app that speaks DDC/CI, such as Nitsy. Nitsy turns the Mac's brightness keys and a menu bar slider into DDC/CI commands, so the monitor's backlight changes the way the built-in screen's does.

### What is DDC/CI?

DDC/CI (Display Data Channel Command Interface) is a VESA standard that lets a computer read and change a monitor's settings, such as brightness, over the video cable. Most monitors support it; some ship with it switched off in their on-screen menu.

### Is lowering the backlight better than a software dimmer?

Usually, yes. Lowering the backlight makes the panel give off less light, exactly as the monitor's own buttons do. A software dimmer darkens the picture while the backlight stays fully on, which lowers contrast.

## Free and open source. Nothing to sign up for.

Download Nitsy, press a brightness key, and the monitor follows.

[Download for Mac](https://github.com/unibrix/nitsy/releases/latest/download/Nitsy.dmg)

Or with Homebrew: `brew install --cask unibrix/nitsy/nitsy`. The code is on [GitHub](https://github.com/unibrix/nitsy).
