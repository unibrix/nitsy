# Support files for Nitsy.app

- `Info.plist`: bundle metadata. `LSUIElement` keeps Nitsy out of the Dock; bundle id `app.nitsy.Nitsy`; minimum macOS 13.
  The version lives only here (`scripts/set-version.sh` changes it). `SUFeedURL` is the update feed and
  `SUPublicEDKey` the key Sparkle checks updates against (RELEASING.md); both are permanent once a release has
  shipped, because every installed copy reads them.
- `Nitsy.entitlements`: intentionally empty. Nitsy is not sandboxed (DDC needs IOKit access to the display pipe and the
  brightness-key tap needs Accessibility) and the hardened runtime needs no exceptions. Apple's entitlement parser
  rejects XML comments, so keep notes here, not in the plist.
