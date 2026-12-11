import NitsyCore
import SwiftUI

/// Settings › General: what Nitsy does. Login, the brightness keys, several displays, and what happens by itself
/// (automatic brightness, restores, standing down for Apple displays). How things look is in Appearance.
struct GeneralSettings: View {
    @EnvironmentObject private var state: AppState
    @EnvironmentObject private var preferences: Preferences
    @State private var launchAtLogin = LaunchAtLogin.isEnabled

    var body: some View {
        Form {
            Section {
                Toggle("Launch at login", isOn: $launchAtLogin)
                    .onChange(of: launchAtLogin) { LaunchAtLogin.set($0) }
                if LaunchAtLogin.needsApproval {
                    Note("Approve Nitsy in System Settings › General › Login Items.")
                }
            }
            Section("Brightness keys") {
                Toggle("Control external displays", isOn: $preferences.keysEnabled)
                if preferences.keysEnabled && !state.accessibilityTrusted {
                    LabeledContent {
                        Button("Allow…") { state.allowAccessibility() }
                    } label: {
                        SettingLabel("Accessibility permission", info: "macOS asks for this permission before an app may react to the brightness keys. Nitsy uses it for nothing else. If System Settings already shows Nitsy turned on, remove Nitsy there with −, then click Allow… again.")
                    }
                }
                if preferences.keysEnabled, let app = state.conflictingApp {
                    Toggle(isOn: $preferences.ignoreConflicts) {
                        SettingLabel("Use them while \(app) is running", info: "\(app) also reacts to the brightness keys, so Nitsy leaves the keys to it. Turn this on to have Nitsy handle them anyway. The menu's sliders work either way.")
                    }
                }
                Picker(selection: $preferences.stepCount) {
                    Text("Normal").tag(Brightness.barCount)
                    Text("Fine").tag(Brightness.barCount * 2)
                } label: {
                    SettingLabel("Step size", info: "Normal moves in \(Brightness.barCount) steps, like the Mac's own brightness keys. Fine moves in \(Brightness.barCount * 2). Hold Option and Shift while pressing a key for a quarter step.")
                }
                .disabled(!preferences.keysEnabled)
            }
            Section("Several displays") {
                Picker(selection: $preferences.multiMode) {
                    ForEach(MultiDisplayMode.allCases) { Text($0.title).tag($0) }
                } label: {
                    SettingLabel("Brightness", info: "Unified moves all displays together, starting from the main display's level. Separate gives each display its own level, with its own slider in the menu.")
                }
                if preferences.multiMode == .separate {
                    Picker(selection: $preferences.keyTargetRule) {
                        ForEach(KeyTargetRule.allCases) { Text($0.title).tag($0) }
                    } label: {
                        SettingLabel("Keys adjust", info: "Which display the brightness keys change: the one under the pointer, or always the main display.")
                    }
                }
            }
            Section("Automatic") {
                Toggle(isOn: $preferences.autoBrightness) {
                    VStack(alignment: .leading, spacing: 2) {
                        SettingLabel("Adjust brightness automatically", info: "While the built-in display or an Apple display is on, your monitors follow its brightness, which macOS adjusts to the light in the room. Otherwise they follow the time of day: dimmer after sunset, brighter after sunrise, for your time zone, without asking for your location. Change a monitor's brightness yourself and Nitsy remembers how bright you like it at that moment. To start over, use Forget in Displays.")
                        // What it follows right now, as a subtitle, the way System Settings shows a toggle's state.
                        if preferences.autoBrightness { AutoStatusNote(status: state.autoStatus) }
                    }
                }
                Toggle("Restore brightness after sleep and reconnect", isOn: $preferences.restoreEnabled)
                Toggle(isOn: $preferences.standDownForAppleDisplays) {
                    SettingLabel("Pause while only Apple displays are connected", info: "The built-in display and Apple monitors already have brightness control in macOS. With this on, Nitsy does nothing while only they are connected, and starts again when another monitor appears.")
                }
            }
        }
        .formStyle(.grouped)
    }
}

/// What automatic brightness is following right now.
private struct AutoStatusNote: View {
    let status: AutoBrightnessController.Status

    var body: some View {
        switch status {
        case .off: EmptyView()
        case .followingBuiltIn: Note("Following the built-in display.")
        case .followingDisplay(let name): Note("Following \(name).")
        case .followingSun: Note("Following the time of day.")
        case .paused(.safeMode): Note("Paused in safe mode.")
        case .paused(.otherApp(let app)): Note("Paused while \(app) is running.")
        case .noSource: Note("Nothing to follow: no built-in display is on, and your time zone has no known location.")
        }
    }
}
