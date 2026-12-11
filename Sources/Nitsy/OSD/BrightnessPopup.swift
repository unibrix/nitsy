import AppKit

/// A brightness popup: shows a level on a display for a moment.
@MainActor
protocol BrightnessPopup: AnyObject {
    /// `fraction` is 0…1; `fine` means the change was a quarter step (Option+Shift).
    func show(_ fraction: Double, on displayID: CGDirectDisplayID, fine: Bool)
    /// Hides at once, when another popup style takes over.
    func dismiss()
    /// The popup's own window, when it sits at the menu level or above (the system banner does), so the check for an
    /// open Nitsy menu can tell the two apart. Nil for popups below that level.
    var menuLevelWindow: NSWindow? { get }
}

extension BrightnessPopup {
    var menuLevelWindow: NSWindow? { nil }
}
