import NitsyCore
import SwiftUI

/// Settings › Appearance: how the brightness popup and the menu look.
struct AppearanceSettings: View {
    @EnvironmentObject private var preferences: Preferences

    var body: some View {
        Form {
            // Not tied to the keys being on: a change here shows the popup once, so the choice is visible either way.
            Section("Popup") {
                Picker("Style", selection: $preferences.popupStyle) {
                    ForEach(PopupStyle.allCases) { Text($0.title).tag($0) }
                }
                Toggle("Show the percentage", isOn: $preferences.popupShowsPercent)
            }
            Section("Menu") {
                Toggle("Show the percentage", isOn: $preferences.menuShowsPercent)
            }
        }
        .formStyle(.grouped)
    }
}
