import Combine
import Foundation
import NitsyCore

/// App-wide settings; per-display settings live in BrightnessStore.
///
/// Published, so Settings and the menu bind to them directly and AppState reacts to the changes it cares about.
/// Each change is saved to UserDefaults at once; with no defaults (previews) the values live in memory only.
@MainActor
final class Preferences: ObservableObject {
    private enum Key {
        static let multiMode = "multiDisplayMode"
        static let keysEnabled = "brightnessKeysEnabled"
        static let keyTargetRule = "keyTargetRule"
        static let stepCount = "stepCount"
        static let restoreEnabled = "restoreEnabled"
        static let accessibilityPrompted = "accessibilityPrompted"
        static let ignoreConflicts = "ignoreConflictingApps"
        static let popupStyle = "bezelStyle"   // its name from before the rename
        static let popupShowsPercent = "popupShowsPercent"
        static let menuShowsPercent = "menuShowsPercent"
        static let standDownForAppleDisplays = "standDownForAppleDisplays"
        static let autoBrightness = "autoBrightness"
    }

    @Published var multiMode: MultiDisplayMode { didSet { save(multiMode.rawValue, Key.multiMode) } }
    @Published var keyTargetRule: KeyTargetRule { didSet { save(keyTargetRule.rawValue, Key.keyTargetRule) } }
    @Published var keysEnabled: Bool { didSet { save(keysEnabled, Key.keysEnabled) } }
    /// Key presses per full range; the default matches the system bezel's bars.
    @Published var stepCount: Int { didSet { save(stepCount, Key.stepCount) } }
    @Published var restoreEnabled: Bool { didSet { save(restoreEnabled, Key.restoreEnabled) } }
    /// Take over the brightness keys even when BetterDisplay, MonitorControl or Lunar is running.
    @Published var ignoreConflicts: Bool { didSet { save(ignoreConflicts, Key.ignoreConflicts) } }
    /// When every display online is an Apple one (the built-in panel, a Studio Display, a Pro Display XDR), macOS
    /// already controls brightness; Nitsy then says so and stays out of the way instead of reporting "no DDC display".
    @Published var standDownForAppleDisplays: Bool { didSet { save(standDownForAppleDisplays, Key.standDownForAppleDisplays) } }
    /// Monitors follow the built-in or an Apple display's brightness, or daylight (AutoBrightnessController).
    @Published var autoBrightness: Bool { didSet { save(autoBrightness, Key.autoBrightness) } }
    /// Which brightness popup to show: the system's own banner by default, or the Classic bezel.
    @Published var popupStyle: PopupStyle { didSet { save(popupStyle.rawValue, Key.popupStyle) } }
    /// The popup also shows the level as a number.
    @Published var popupShowsPercent: Bool { didSet { save(popupShowsPercent, Key.popupShowsPercent) } }
    /// The menu shows each level as a number next to its slider.
    @Published var menuShowsPercent: Bool { didSet { save(menuShowsPercent, Key.menuShowsPercent) } }
    /// The system's Accessibility prompt has been shown once (later requests open System Settings instead).
    var accessibilityPrompted: Bool { didSet { save(accessibilityPrompted, Key.accessibilityPrompted) } }

    private let defaults: UserDefaults?

    init(defaults: UserDefaults?) {
        self.defaults = defaults
        multiMode = defaults?.string(forKey: Key.multiMode).flatMap(MultiDisplayMode.init(rawValue:)) ?? .separate
        keyTargetRule = defaults?.string(forKey: Key.keyTargetRule).flatMap(KeyTargetRule.init(rawValue:)) ?? .underPointer
        keysEnabled = defaults?.object(forKey: Key.keysEnabled) as? Bool ?? true
        let steps = defaults?.integer(forKey: Key.stepCount) ?? 0
        stepCount = steps > 0 ? steps : Brightness.barCount
        restoreEnabled = defaults?.object(forKey: Key.restoreEnabled) as? Bool ?? true
        ignoreConflicts = defaults?.bool(forKey: Key.ignoreConflicts) ?? false
        standDownForAppleDisplays = defaults?.object(forKey: Key.standDownForAppleDisplays) as? Bool ?? true
        autoBrightness = defaults?.bool(forKey: Key.autoBrightness) ?? false
        popupStyle = defaults?.string(forKey: Key.popupStyle).flatMap(PopupStyle.init(rawValue:)) ?? .systemBanner
        popupShowsPercent = defaults?.bool(forKey: Key.popupShowsPercent) ?? false
        menuShowsPercent = defaults?.object(forKey: Key.menuShowsPercent) as? Bool ?? true
        accessibilityPrompted = defaults?.bool(forKey: Key.accessibilityPrompted) ?? false
    }

    private func save(_ value: Any, _ key: String) {
        defaults?.set(value, forKey: key)
    }
}
