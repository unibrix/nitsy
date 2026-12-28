import DDCKit
import NitsyCore
import SwiftUI

/// Settings › Displays: one section per monitor, to turn Nitsy off for it, set its restore floor and tune its timing.
struct DisplaySettings: View {
    @EnvironmentObject private var state: AppState

    var body: some View {
        Form {
            if state.displays.isEmpty {
                Note("No external display with DDC was found.")
            }
            ForEach(state.displays) { model in
                Section(model.name) {
                    Toggle("Control brightness", isOn: Binding(
                        get: { model.enabled },
                        set: { state.setEnabled($0, for: model.key) }
                    ))
                    // The rest is about DDC: an iPad's level is kept by OpenDisplay.
                    if model.isDDC { Group {
                        LabeledContent {
                            HStack {
                                Slider(value: Binding(get: { state.floor(for: model.key) },
                                                      set: { state.setFloor($0, for: model.key) }), in: 0 ... 0.5)
                                Text(Brightness.localizedPercent(state.floor(for: model.key)))
                                    .monospacedDigit()
                                    .foregroundStyle(.secondary)
                                    .frame(width: 36, alignment: .trailing)
                            }
                        } label: {
                            SettingLabel("Never restore below", info: "After sleep, unlock or reconnecting, Nitsy sets the monitor back to its last level, unless that level is below this one. Then the monitor keeps the level it came back with, so it never wakes up nearly black. The keys and the slider can still go lower.")
                        }
                        if state.preferences.autoBrightness {
                            ForgetLearnedRow(key: model.key)
                        }
                        DisclosureGroup {
                            TimingRows(key: model.key)
                        } label: {
                            SettingLabel("Timing", info: "How Nitsy paces its messages to this monitor. The defaults suit most monitors. If brightness changes are sometimes missed, send each message more often or lengthen the pause; if the level cannot be read, raise the reply delay.")
                        }
                    }
                    .disabled(!model.enabled) }
                }
            }
        }
        .formStyle(.grouped)
    }
}

/// Clears what automatic brightness learned for one monitor.
private struct ForgetLearnedRow: View {
    @EnvironmentObject private var state: AppState
    let key: String
    @State private var forgotten = false

    var body: some View {
        LabeledContent {
            Button {
                state.forgetLearnedBrightness(for: key)
                forgotten = true
            } label: {
                forgotten ? Text("Forgotten") : Text("Forget")
            }
        } label: {
            SettingLabel("Learned brightness", info: "With Adjust brightness automatically on, Nitsy learns how bright you like this monitor from your own changes: at each brightness of the display it follows, and at each time of day. Forget clears that, and Nitsy starts again from the monitor's current level.")
        }
    }
}

/// How Nitsy paces DDC messages to one monitor. The defaults suit most; slow or flaky monitors may need more.
private struct TimingRows: View {
    @EnvironmentObject private var state: AppState
    let key: String

    var body: some View {
        let profile = state.profile(for: key)
        StepperRow("Send each message", value: binding(\.writeCycles), in: 1 ... 4, step: 1, text: "\(profile.writeCycles)×")
        StepperRow("Pause between repeats", value: binding(\.writeSleepMs), in: 0 ... 100, step: 5,
                   text: "\(profile.writeSleepMs) ms")
        StepperRow("Reply delay", value: binding(\.readDelayMs), in: 20 ... 250, step: 10, text: "\(profile.readDelayMs) ms")
        Toggle("Accept replies with a bad checksum", isOn: binding(\.ignoreReplyChecksum))
        Button("Reset to Defaults") { state.setProfile(.default, for: key) }
            .disabled(profile == .default)
    }

    private func binding<Value>(_ path: WritableKeyPath<PacingProfile, Value>) -> Binding<Value> {
        Binding(
            get: { state.profile(for: key)[keyPath: path] },
            set: { var profile = state.profile(for: key); profile[keyPath: path] = $0; state.setProfile(profile, for: key) }
        )
    }
}
