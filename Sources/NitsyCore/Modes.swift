import CoreGraphics
import Foundation

/// What the user chose for two or more DDC displays.
public enum MultiDisplayMode: String, CaseIterable, Identifiable, Codable, Sendable {
    case unified
    case separate
    public var id: String { rawValue }
    public var title: String { self == .unified ? String(localized: "Unified") : String(localized: "Separate") }
}

/// Which display the brightness keys drive in Separate mode.
public enum KeyTargetRule: String, CaseIterable, Identifiable, Codable, Sendable {
    case underPointer
    case mainDisplay
    public var id: String { rawValue }
    public var title: String {
        self == .underPointer ? String(localized: "Display under the pointer") : String(localized: "Main display")
    }
}

/// Which brightness popup Nitsy shows on a key press. A saved style that no longer exists (the earlier Liquid Glass
/// pills) reads as the default, the system banner.
public enum PopupStyle: String, CaseIterable, Identifiable, Codable, Sendable {
    /// The banner macOS 27 itself shows for brightness and volume, drawn by the system's own (private) code under
    /// Nitsy's menu bar icon. Falls back to Classic where that code is not available.
    case systemBanner
    /// The popup macOS itself draws for brightness (private OSD.framework), wherever the system puts it.
    case classic
    public var id: String { rawValue }
    public var title: String {
        switch self {
        case .systemBanner: return String(localized: "macOS banner")
        case .classic: return String(localized: "Classic")
        }
    }
}

/// The mode in effect right now, derived from how many DDC displays are online and the user's choice.
public enum EffectiveMode: Equatable, Sendable {
    case none
    case single
    case unified
    case separate

    public static func resolve(ddcDisplayCount: Int, choice: MultiDisplayMode) -> EffectiveMode {
        switch ddcDisplayCount {
        case 0: return .none
        case 1: return .single
        default: return choice == .unified ? .unified : .separate
        }
    }
}

/// Pure decision for a brightness key press: which DDC displays it drives, or none (pass the key to macOS).
public enum KeyRouting {
    /// - Parameters:
    ///   - pointerDisplay: the display under the pointer (any display, DDC or not).
    ///   - mainDisplay: CGMainDisplayID().
    ///   - ddcDisplays: online displays Nitsy controls over DDC.
    public static func targets(mode: EffectiveMode, rule: KeyTargetRule, pointerDisplay: CGDirectDisplayID?,
                               mainDisplay: CGDirectDisplayID, ddcDisplays: Set<CGDirectDisplayID>) -> [CGDirectDisplayID] {
        // A key pressed while the pointer is on a display Nitsy does not control (built-in, Apple display) stays macOS's.
        if let pointer = pointerDisplay, !ddcDisplays.contains(pointer) { return [] }
        switch mode {
        case .none:
            return []
        case .single:
            return Array(ddcDisplays)
        case .unified:
            return ddcDisplays.sorted()
        case .separate:
            let target = rule == .mainDisplay ? mainDisplay : (pointerDisplay ?? mainDisplay)
            return ddcDisplays.contains(target) ? [target] : []
        }
    }
}

/// Everything a brightness key source needs to decide, on its own thread, whether to take a key and for which displays.
public struct KeyRoutingSnapshot: Equatable, Sendable {
    /// Keys turned on, permission granted, no other brightness app in charge, and at least one DDC display.
    public var enabled: Bool
    public var mode: EffectiveMode
    public var rule: KeyTargetRule
    public var ddcDisplays: Set<CGDirectDisplayID>

    public init(enabled: Bool = false, mode: EffectiveMode = .none, rule: KeyTargetRule = .underPointer,
                ddcDisplays: Set<CGDirectDisplayID> = []) {
        self.enabled = enabled
        self.mode = mode
        self.rule = rule
        self.ddcDisplays = ddcDisplays
    }

    /// The displays a press drives, given the display under the pointer and the main display; empty means the key
    /// stays macOS's.
    public func targets(pointerDisplay: CGDirectDisplayID?, mainDisplay: CGDirectDisplayID) -> [CGDirectDisplayID] {
        guard enabled else { return [] }
        return KeyRouting.targets(mode: mode, rule: rule, pointerDisplay: pointerDisplay, mainDisplay: mainDisplay,
                                  ddcDisplays: ddcDisplays)
    }
}
