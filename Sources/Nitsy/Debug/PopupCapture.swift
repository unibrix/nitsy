#if DEBUG
import AppKit
import NitsyCore
import QuartzCore

/// Debug-only: the brightness popups for nitsy.app. They are the system's own code (the macOS banner runs in Nitsy's
/// process, the Classic bezel in OSDUIHelper), so they cannot be drawn offscreen like the menu: each is shown for real
/// on the main display, over a backdrop window in the site's sunrise colours so nothing else on screen shows through
/// the glass, and the screen around it is captured with `screencapture`.
///
/// A capture of the popup's window alone would be cleaner, but it drops the backdrop the glass blurs and comes out flat
/// grey; so the window alone only finds where the popup is drawn, and the screen area around that is what is kept.
///
/// Visible on screen for about ten seconds, in the system's current appearance. The monitor's brightness does not
/// change. The terminal that starts it needs the Screen Recording permission.
@MainActor
enum PopupCapture {
    /// The backdrop kept around each popup, in points.
    private static let margin: CGFloat = 28

    /// `variants` adds what the site does not show: the banner with the percentage, and Nitsy's own bezel with and
    /// without it, at the same place as the system's so the two can be compared pixel by pixel. A few seconds more.
    static func run(to directory: URL, variants: Bool = false) {
        NSApplication.shared.setActivationPolicy(.accessory)
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        // The popups go to the main display, so the backdrop does too (NSScreen.main is where the keyboard is).
        let displayID = CGMainDisplayID()
        guard let screen = NSScreen.screen(for: displayID) else { return }
        let backdrop = makeBackdrop(on: screen)
        backdrop.orderFrontRegardless()
        wait(0.4)

        func captureBanner(_ name: String, percent: Bool = false) {
            guard let banner = SystemBannerPopup.make(showsPercent: percent, onSlide: { _, _ in }) else {
                print("macOS banner unavailable: \(SystemBannerPopup.unavailableReason ?? "unknown")")
                return
            }
            banner.show(0.62, on: displayID, fine: false)
            wait(1.0)
            if let window = banner.menuLevelWindow {
                // It hangs from the menu bar; the capture stops at the menu bar's lower edge, which is not ours to show.
                let menuBarBottom = (NSScreen.screens.first?.frame.maxY ?? screen.frame.maxY) - screen.visibleFrame.maxY
                capture(window: window.windowNumber, clipTop: menuBarBottom,
                        to: directory.appendingPathComponent("\(name).png"))
            }
            banner.dismiss()
            wait(0.5)
        }
        captureBanner("popup-banner")
        if variants {
            captureBanner("popup-banner-percent", percent: true)
        }

        if let bezel = SystemBezel.make() {
            // 38 quarters of 64, where two Option+Shift steps from nine chiclets land: nine and a half lit.
            var window: Int?
            for _ in 0 ..< 6 where window == nil {  // OSDUIHelper may need a moment to start
                bezel.show(38.0 / 64, on: displayID, fine: true)
                wait(0.35)
                window = osdWindow()
            }
            if let window { capture(window: window, to: directory.appendingPathComponent("popup-classic.png")) }
            wait(1.5)  // the bezel fades on its own
        } else {
            print("Classic bezel unavailable")
        }
        if variants {
            for (name, percent) in [("popup-bezel", false), ("popup-bezel-percent", true)] {
                let bezel = FallbackHUD(showsPercent: percent)
                bezel.show(38.0 / 64, on: displayID, fine: true)
                wait(0.5)
                if let window = bezel.debugWindow {
                    capture(window: window.windowNumber, to: directory.appendingPathComponent("\(name).png"))
                }
                bezel.dismiss()
                wait(0.2)
            }
        }
        backdrop.orderOut(nil)
    }

    private static func wait(_ seconds: TimeInterval) {
        RunLoop.main.run(until: Date().addingTimeInterval(seconds))
    }

    /// The site's stage gradient (`--stage` in website/themes/default.css), top to bottom, under the menu bar.
    private static func makeBackdrop(on screen: NSScreen) -> NSWindow {
        let window = NSWindow(contentRect: screen.frame, styleMask: [.borderless], backing: .buffered, defer: false)
        window.level = .floating
        window.ignoresMouseEvents = true
        window.isReleasedWhenClosed = false
        window.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        let view = NSView(frame: NSRect(origin: .zero, size: screen.frame.size))
        view.wantsLayer = true
        let gradient = CAGradientLayer()
        gradient.colors = [srgb(0x1C1F5C), srgb(0x2B2A78), srgb(0x7A4B86), srgb(0xE0733E), srgb(0xFFC24D)]
        gradient.locations = [0, 0.38, 0.62, 0.84, 1]
        gradient.startPoint = CGPoint(x: 0.5, y: 1)
        gradient.endPoint = CGPoint(x: 0.5, y: 0)
        view.layer = gradient
        window.contentView = view
        return window
    }

    /// A colour from 0xRRGGBB. (Kept out of the gradient's array literal: inline, it took the CI compiler too long to
    /// type-check.)
    private static func srgb(_ hex: Int) -> CGColor {
        let red = CGFloat((hex >> 16) & 0xFF) / 255
        let green = CGFloat((hex >> 8) & 0xFF) / 255
        let blue = CGFloat(hex & 0xFF) / 255
        return CGColor(srgbRed: red, green: green, blue: blue, alpha: 1)
    }

    /// OSDUIHelper's on-screen window: the Classic bezel.
    private static func osdWindow() -> Int? {
        let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly], kCGNullWindowID) as? [[String: Any]] ?? []
        return list.first { ($0[kCGWindowOwnerName as String] as? String) == "OSDUIHelper" }?[kCGWindowNumber as String] as? Int
    }

    /// A window's frame in global screen points, top-left origin (what `screencapture -R` takes).
    private static func bounds(of window: Int) -> CGRect? {
        let list = CGWindowListCopyWindowInfo([.optionIncludingWindow], CGWindowID(window)) as? [[String: Any]] ?? []
        guard let dictionary = list.first?[kCGWindowBounds as String] as? NSDictionary else { return nil }
        return CGRect(dictionaryRepresentation: dictionary as CFDictionary)
    }

    /// Finds where the popup is drawn from its window alone, then captures the screen there plus the margin.
    private static func capture(window: Int, clipTop: CGFloat = 0, to url: URL) {
        guard let frame = bounds(of: window) else { print("window \(window) is not on screen"); return }
        let alone = url.deletingPathExtension().appendingPathExtension("window.png")
        defer { try? FileManager.default.removeItem(at: alone) }
        guard screencapture(["-o", "-l", String(window), alone.path]), let (drawn, width) = drawnRect(in: alone) else {
            print("\(url.lastPathComponent): the window could not be captured")
            return
        }
        let scale = CGFloat(width) / frame.width
        var region = CGRect(x: frame.minX + drawn.minX / scale, y: frame.minY + drawn.minY / scale,
                            width: drawn.width / scale, height: drawn.height / scale)
            .insetBy(dx: -margin, dy: -margin).integral
        if region.minY < clipTop {
            region = CGRect(x: region.minX, y: clipTop.rounded(.up), width: region.width,
                            height: region.maxY - clipTop.rounded(.up))
        }
        let rect = "\(Int(region.minX)),\(Int(region.minY)),\(Int(region.width)),\(Int(region.height))"
        guard screencapture(["-R", rect, url.path]) else { print("\(url.lastPathComponent): not captured"); return }
        print("\(url.lastPathComponent): \(Int(region.width))x\(Int(region.height)) pt at \(Int(region.minX)),\(Int(region.minY)), window \(frame)")
    }

    private static func screencapture(_ arguments: [String]) -> Bool {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/sbin/screencapture")
        process.arguments = ["-x"] + arguments
        do { try process.run() } catch { return false }
        process.waitUntilExit()
        return process.terminationStatus == 0
    }

    /// The bounding box of the non-transparent pixels, top-left origin, and the image's width, both in pixels.
    private static func drawnRect(in url: URL) -> (CGRect, Int)? {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil),
              let image = CGImageSourceCreateImageAtIndex(source, 0, nil) else { return nil }
        let width = image.width, height = image.height
        var pixels = [UInt8](repeating: 0, count: width * height * 4)
        guard let context = CGContext(data: &pixels, width: width, height: height, bitsPerComponent: 8,
                                      bytesPerRow: width * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
        var minX = width, minY = height, maxX = -1, maxY = -1
        for y in 0 ..< height {
            for x in 0 ..< width where pixels[(y * width + x) * 4 + 3] > 2 {
                minX = min(minX, x); maxX = max(maxX, x); minY = min(minY, y); maxY = max(maxY, y)
            }
        }
        guard maxX >= minX else { return nil }
        return (CGRect(x: minX, y: minY, width: maxX - minX + 1, height: maxY - minY + 1), width)
    }
}
#endif
