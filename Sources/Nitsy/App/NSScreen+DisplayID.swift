import AppKit

extension NSScreen {
    /// The CoreGraphics display this screen shows.
    var displayID: CGDirectDisplayID? {
        (deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber)?.uint32Value
    }

    /// The screen of a CoreGraphics display, or the main screen when it is not found.
    static func screen(for displayID: CGDirectDisplayID) -> NSScreen? {
        screens.first { $0.displayID == displayID } ?? main
    }
}
