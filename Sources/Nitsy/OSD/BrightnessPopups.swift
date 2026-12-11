import AppKit
import NitsyCore

/// Shows the brightness popup in the chosen style, and none while Nitsy's menu is open: its slider already shows the
/// change, the way the system skips its popup while Control Center's display slider is open.
@MainActor
final class BrightnessPopups {
    var style: PopupStyle = .systemBanner {
        didSet {
            guard style != oldValue else { return }
            current?.dismiss()
            current = nil
        }
    }

    /// The popup also shows the level as a number.
    var showsPercent = false {
        didSet {
            guard showsPercent != oldValue else { return }
            current?.dismiss()
            current = nil
        }
    }

    /// Called when the system banner's own slider is dragged: the display and its new level, 0…1.
    var onSlide: ((CGDirectDisplayID, Double) -> Void)?

    private var current: BrightnessPopup?
    private lazy var systemBezel: SystemBezel? = SystemBezel.make()

    func show(_ fraction: Double, on displayID: CGDirectDisplayID, fine: Bool = false) {
        guard !menuIsOpen else { return }
        let popup = current ?? makePopup()
        current = popup
        popup.show(fraction, on: displayID, fine: fine)
    }

    private func makePopup() -> BrightnessPopup {
        switch style {
        case .systemBanner:
            return SystemBannerPopup.make(showsPercent: showsPercent,
                                          onSlide: { [weak self] id, level in self?.onSlide?(id, level) }) ?? classic()
        case .classic: return classic()
        }
    }

    /// The system's Classic bezel. Nitsy's own stands in where this macOS does not provide it, and whenever the number
    /// is wanted: the system draws its bezel in another process, with no place for one.
    private func classic() -> BrightnessPopup {
        if showsPercent { return FallbackHUD(showsPercent: true) }
        return systemBezel ?? FallbackHUD()
    }

    /// Whether Nitsy's menu bar window is showing: a window of Nitsy's at the pop-up menu level or above, other than the
    /// popup's own (the system banner's window sits above that level; the other popups at the status bar level,
    /// Settings at the normal level).
    private var menuIsOpen: Bool {
        let popupWindow = current?.menuLevelWindow
        return NSApp.windows.contains {
            $0.isVisible && $0.level.rawValue >= NSWindow.Level.popUpMenu.rawValue && $0 !== popupWindow
        }
    }

    var diagnosticLines: [String] {
        ["popup: \(style.rawValue)\(showsPercent ? ", with the percentage" : "")",
         "popup: system banner \(SystemBannerPopup.unavailableReason.map { "unavailable (\($0)), Classic instead" } ?? "available")",
         "popup: Classic \(systemBezel == nil ? "unavailable, Nitsy's own bezel instead" : "available")",
         "popup: \(SystemBannerPopup.anchorDescription)"]
    }
}
