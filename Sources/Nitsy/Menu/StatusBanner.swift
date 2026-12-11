import Foundation

/// Short status lines at the top of the menu: safe mode, another brightness app, the Accessibility permission.
struct StatusBanner: Identifiable {
    let id: String
    let text: String
    let symbol: String
    var actionTitle: String?
    var action: (() -> Void)?

    @MainActor
    static func banners(for state: AppState) -> [StatusBanner] {
        var banners: [StatusBanner] = []
        if state.safeMode {
            banners.append(StatusBanner(id: "safe", text: String(localized: "Safe mode: no automatic brightness changes until Nitsy restarts."), symbol: "shield"))
        }
        let preferences = state.preferences
        guard preferences.keysEnabled, !state.activeDisplays.isEmpty else { return banners }
        if let app = state.conflictingApp {
            if preferences.ignoreConflicts {
                banners.append(StatusBanner(id: "conflict", text: String(localized: "\(app) is also running and may react to the brightness keys too."),
                                            symbol: "exclamationmark.triangle",
                                            actionTitle: String(localized: "Leave the keys to \(app)"),
                                            action: { preferences.ignoreConflicts = false }))
            } else {
                banners.append(StatusBanner(id: "conflict", text: String(localized: "\(app) is running, so Nitsy leaves the brightness keys to it. Sliders still work."),
                                            symbol: "info.circle", actionTitle: String(localized: "Use Nitsy for the keys"),
                                            action: { preferences.ignoreConflicts = true }))
                return banners
            }
        }
        if !state.accessibilityTrusted {
            banners.append(StatusBanner(id: "ax", text: String(localized: "The brightness keys need the Accessibility permission. If System Settings already shows Nitsy as on, remove it there with −, then click Allow… again."),
                                        symbol: "keyboard", actionTitle: String(localized: "Allow…"),
                                        action: { state.allowAccessibility() }))
        }
        return banners
    }
}
