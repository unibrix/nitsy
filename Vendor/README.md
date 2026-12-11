# Vendor

## SystemBannerUI.framework

Build-time stand-ins for macOS 27's private `SystemBannerUI` framework, which draws the system's brightness and volume
banners. Nitsy uses it to show the real system banner for external displays (`Sources/Nitsy/OSD/SystemBannerPopup.swift`).

- `Modules/.../arm64-apple-macos.swiftinterface`: a hand-written subset of the framework's Swift interface, with the
  names and signatures of the symbols the framework exports, so the compiler emits calls that resolve against it.
- `SystemBannerUI.tbd`: a link stub listing the exported symbols of the types declared in the interface.

Nothing from the framework itself is copied here. `Package.swift` links it weakly, so Nitsy still launches on a macOS
without it, and `SystemBannerPopup.unavailableReason` checks the symbols and the content type's layout at runtime; on any
mismatch Nitsy shows the Classic popup instead.

To refresh after a macOS update: compare the exports
(`dyld_info -exports /System/Library/PrivateFrameworks/SystemBannerUI.framework/SystemBannerUI`) with the symbols in
the stub, and the fields of `DisplayBrightnessSystemBannerContent` with `BrightnessBannerFields`.
