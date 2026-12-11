import SwiftUI

/// A setting with its value and, after it, the stepper arrows, as in System Settings.
struct StepperRow: View {
    let title: LocalizedStringKey
    @Binding var value: Int
    let range: ClosedRange<Int>
    let step: Int
    let text: LocalizedStringKey

    init(_ title: LocalizedStringKey, value: Binding<Int>, in range: ClosedRange<Int>, step: Int, text: LocalizedStringKey) {
        self.title = title
        _value = value
        self.range = range
        self.step = step
        self.text = text
    }

    var body: some View {
        LabeledContent(title) {
            HStack(spacing: 6) {
                Text(text).monospacedDigit()
                Stepper(title, value: $value, in: range, step: step).labelsHidden()
            }
        }
    }
}

/// A setting's title with an ⓘ button after it, for settings that are not clear from their title alone. A click
/// shows the explanation in a popover (a hover tooltip is slow to appear and easy to never find).
struct SettingLabel: View {
    let title: LocalizedStringKey
    let info: LocalizedStringKey
    @State private var showingInfo = false

    init(_ title: LocalizedStringKey, info: LocalizedStringKey) {
        self.title = title
        self.info = info
    }

    var body: some View {
        HStack(spacing: 5) {
            Text(title)
            Button { showingInfo.toggle() } label: {
                Image(systemName: "info.circle")
            }
            .buttonStyle(.borderless)
            .foregroundStyle(.secondary)
            .accessibilityLabel(Text("About this setting"))
            .popover(isPresented: $showingInfo, arrowEdge: .bottom) {
                Text(info)
                    .font(.callout)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(width: 280, alignment: .leading)
                    .padding(14)
            }
        }
    }
}

/// A short secondary line under a setting.
struct Note: View {
    let text: LocalizedStringKey
    init(_ text: LocalizedStringKey) { self.text = text }

    var body: some View {
        Text(text)
            .font(.caption)
            .foregroundStyle(.secondary)
            .multilineTextAlignment(.leading)
            .frame(maxWidth: .infinity, alignment: .leading)
            .fixedSize(horizontal: false, vertical: true)
    }
}
