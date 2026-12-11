# Architecture

Nitsy is three Swift modules and a developer tool, built with Swift Package Manager, no Xcode project:

```
 brightness keys   menu sliders   wake / unlock / reconnect   automatic brightness
        │               │                   │                          │
        └───────────────┴─────────┬─────────┴──────────────────────────┘
                                  ▼
                     AppState (Sources/Nitsy/App)        what the UI shows, every change goes through it
                                  │
                     DisplayController                   one DDCDisplay per connected monitor
                                  │
 ─────────────────────────────── DDCKit ───────────────────────────────
                                  │
                     DDCDisplay   (Control)              own serial queue: coalesce, write, verify, retry
                     DDCChannel   (Control)              paced, synchronous MCCS requests
                     MCCS         (MCCS)                 Set/Get VCP frames, checksums, reply parsing
                     I2CTransport (Transport)            AVServiceTransport → private IOAVService I2C functions
                                  │
                              the monitor
```

None of the inputs touch I2C. They change state in `AppState`, which sends levels to the monitor's `DDCDisplay`, so
every write to one monitor is serialized, paced and verified in one place, and a slow monitor never blocks the UI.

## DDCKit: talking to monitors

No AppKit, so `nitsy-cli` and the tests drive it without the app.

- **Discovery.** `IORegistryScanner` walks the IOService plane once for the display pipes' framebuffers and their
  `DCPAVServiceProxy` nodes (the I2C endpoints).
  `DisplayDiscovery` pairs each online external display with a proxy and scores the match: framebuffer path,
  vendor and product, serial, name. `DisplayIdentity` (EDID vendor, product, serial, name) is the key everything
  is saved under, so a monitor keeps its settings across ports and docks.
- **MCCS.** Builds Set and Get VCP frames for `IOAVServiceWriteI2C` (address 0x37, sub-address 0x51), with both
  request checksum styles monitors accept, and parses replies (bad checksum, all zero, short).
- **Transport.** `IOAVService` looks the private functions up by name at runtime. On a macOS without them it is nil
  and DDC is off, instead of the app failing to launch. `I2CTransport` is the seam the tests replace.
- **Control.** `DDCDisplay` runs every request for one monitor on its own queue, coalesces bursts (the latest level
  wins), reads back after a burst, retries with backoff and marks a monitor unresponsive after repeated failures.
  `PacingProfile` holds the timings. Many monitors doze and drop the first message after idle, so writes are sent
  twice by default; see [docs/hardware](docs/hardware) for measurements.

## NitsyCore: the logic

Pure Swift, no hardware, unit-tested: brightness steps like the Mac's own keys (`Brightness`), which display a key
press drives in each mode (`Modes`), and automatic brightness (`AutoBrightness`: per-monitor curves learned from
manual changes, and `SunPosition` for following the time of day without location access).

## The app (Sources/Nitsy)

| Folder | What |
| --- | --- |
| `App/` | Entry point; `AppState`; `DisplayController`; the diagnostics report |
| `Keys/` | The brightness keys, below |
| `Menu/` | The menu bar icon and its window |
| `OSD/` | The brightness popup: the system banner, the Classic bezel, Nitsy's own fallback |
| `Auto/` | Automatic brightness: follows the built-in or an Apple display, else the time of day |
| `Lifecycle/` | Restores after wake, unlock and reconnect; restarting Nitsy |
| `Settings/` | The Settings window, one file per tab |
| `Storage/` | Preferences (`UserDefaults`) and per-monitor records (`~/Library/Application Support/Nitsy/displays.json`) |
| `Updates/` | Sparkle |
| `Debug/` | Debug-build commands: offscreen previews, showing the popup |

**Brightness keys.** Two sources feed one router. A session event tap catches the media-key events most keyboards
send. With a MacBook closed in a dock and an Apple keyboard, though, the brightness keys arrive as plain F1/F2 that
macOS hands to the (closed) built-in panel below every event tap, so an `IOHIDManager` also watches the keyboards'
HID stream, observing only. Presses over the built-in panel or an Apple display pass through to macOS.
Accessibility is required, and macOS only checks it when an app connects to the window server, so after the user
grants it Nitsy restarts itself (`AppRelauncher`).

**Popup.** In order of preference: the banner macOS 27 itself shows (private `SystemBannerUI`, linked weakly through
the stubs in `Vendor/` and checked at runtime), the Classic bezel (private `OSD.framework`), and Nitsy's own copy of
that bezel (`FallbackHUD`), drawn to the system's measurements on the same material. The optional percentage is
Nitsy's own drawing either way: a label over the banner's pill, in the banner's window, and for Classic Nitsy's
bezel in place of the system's, which is drawn in another process and has no place for a number.

**Restores.** Reconnect, wake and unlock events are debounced. A restore waits until the monitor answers a read,
skips levels below the monitor's floor, does nothing in safe mode, while another brightness app is in charge, or
right after the user changed the level, and never writes to a display that is not online.

**Updates.** `Updater` wraps Sparkle's standard updater. A background check that finds an update near launch shows
Sparkle's window; later ones only add a row to the menu, since Nitsy has no Dock icon to badge. Updates must carry
an EdDSA signature matching `SUPublicEDKey` and the same Developer ID as the installed app. Releases are described
in [RELEASING.md](RELEASING.md).

## Private APIs

| API | Where | Without it |
| --- | --- | --- |
| `IOAVServiceCreateWithService`, `IOAVServiceReadI2C`, `IOAVServiceWriteI2C` | `DDCKit/Transport/IOAVService.swift` | No DDC |
| `CoreDisplay_DisplayCreateInfoDictionary` | `DDCKit/Discovery/DisplayDiscovery.swift` | Names from the EDID |
| `DisplayServicesGetBrightness` | `Nitsy/Auto/AutoBrightnessController.swift` | Automatic brightness follows the time of day |
| `SystemBannerUI` | `Nitsy/OSD/SystemBannerPopup.swift`, `Vendor/` | Classic popup |
| `OSDManager` (`OSD.framework`) | `Nitsy/OSD/SystemBezel.swift` | Nitsy's own popup |

Each is looked up or linked weakly, so a missing one turns a feature off rather than stopping the app. After a
macOS update, check them with `nitsy-cli probe`, `--show-osd` and the steps in `Vendor/README.md`.

## Tests

`swift test` runs DDCKit against `SimulatedMonitor` (a scripted DDC monitor that also dozes like real ones) and
NitsyCore's logic. Anything that needs a real monitor is checked by hand with `nitsy-cli`; CI builds the app and
runs the tests on every pull request.
