import NitsyCore
import SwiftUI

/// The menu bar window: one slider per DDC display (or one unified slider), the mode switch and status lines.
struct MenuContentView: View {
    @EnvironmentObject private var state: AppState
    @EnvironmentObject private var preferences: Preferences
    @EnvironmentObject private var updater: Updater

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Text("Nitsy").font(.headline)
                Spacer()
                if state.activeDisplays.count > 1 {
                    Picker("Brightness", selection: $preferences.multiMode) {
                        ForEach(MultiDisplayMode.allCases) { Text($0.title).tag($0) }
                    }
                    .pickerStyle(.segmented)
                    .labelsHidden()
                    .frame(width: 150)
                    .help("Unified moves every display together; Separate gives each its own slider and keys follow the pointer.")
                }
            }

            ForEach(StatusBanner.banners(for: state)) { banner in
                VStack(alignment: .leading, spacing: 2) {
                    Label(banner.text, systemImage: banner.symbol)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                    if let title = banner.actionTitle, let action = banner.action {
                        Button(title, action: action)
                            .buttonStyle(.link)
                            .font(.caption)
                            .padding(.leading, 20)
                    }
                }
            }

            if state.activeDisplays.isEmpty && !state.displays.isEmpty {
                Text("Nitsy is turned off for every connected display. Turn them back on in Settings › Displays.")
                    .font(.callout)
                    .fixedSize(horizontal: false, vertical: true)
            } else if state.activeDisplays.isEmpty && state.onlyAppleDisplays && preferences.standDownForAppleDisplays {
                VStack(alignment: .leading, spacing: 6) {
                    Text("Only Apple displays are connected: \(state.appleDisplayNames.joined(separator: ", ")).")
                        .fixedSize(horizontal: false, vertical: true)
                    Text("macOS controls their brightness itself, so Nitsy stays out of the way. Connect an external monitor and Nitsy picks it up.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            } else if state.activeDisplays.isEmpty {
                VStack(alignment: .leading, spacing: 6) {
                    Text("No external display with DDC was found.")
                    Text("Built-in and Apple displays are not controlled by Nitsy. Check that DDC/CI is on in the monitor's own menu.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                    // Turning DDC/CI on in the monitor's menu does not tell macOS anything, so offer a manual look here.
                    Button("Rescan") { state.rescan() }
                        .buttonStyle(.link)
                        .font(.caption)
                }
            } else if state.effectiveMode == .unified {
                UnifiedRow()
            } else {
                ForEach(state.activeDisplays) { model in
                    DisplayRow(model: model)
                }
            }

            Divider()
                .padding(.horizontal, -8)
            VStack(spacing: 0) {
                if let version = updater.pendingVersion {
                    MenuRow(title: "Update to Nitsy \(version)…") { updater.checkForUpdates() }
                }
                MenuRow(title: "Settings…", shortcut: "⌘,") { SettingsWindowController.shared.show(state: state) }
                    .keyboardShortcut(",", modifiers: .command)
                MenuRow(title: "Quit Nitsy", shortcut: "⌘Q") { NSApp.terminate(nil) }
                    .keyboardShortcut("q", modifiers: .command)
            }
            // Rows reach a little past the content's edge, like menu items, while their text stays aligned with it.
            .padding(.horizontal, -8)
            .padding(.top, -6)
        }
        .padding(16)
        .frame(width: 320)
        .background(MenuWindowAdopter())
    }
}

/// A full-width row like the items at the bottom of the system's menu bar panels (Wi-Fi, Sound): plain text, a soft
/// rounded highlight under the pointer, the keyboard shortcut on the right.
private struct MenuRow: View {
    let title: LocalizedStringKey
    var shortcut: String?
    let action: () -> Void

    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            HStack {
                Text(title)
                    .lineLimit(1)
                Spacer()
                if let shortcut {
                    Text(shortcut).foregroundStyle(.secondary)
                }
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 4)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
                RoundedRectangle(cornerRadius: 6, style: .continuous)
                    .fill(hovering ? Color.primary.opacity(0.1) : Color.clear)
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
    }
}

/// Marks a level that automatic brightness sets.
private struct AutoBadge: View {
    var body: some View {
        Text("Auto")
            .font(.caption2.weight(.medium))
            .foregroundStyle(.secondary)
            .padding(.horizontal, 5)
            .padding(.vertical, 1)
            .background(Capsule().fill(Color.primary.opacity(0.08)))
            .help("Adjust brightness automatically is on in Settings.")
    }
}

private struct DisplayRow: View {
    @EnvironmentObject private var state: AppState
    @EnvironmentObject private var preferences: Preferences
    let model: DisplayModel

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text(model.name).font(.subheadline.weight(.medium))
                if model.isMain && state.activeDisplays.count > 1 {
                    Text("main").font(.caption2).foregroundStyle(.secondary)
                }
                Spacer()
                if state.autoIsFollowing && model.enabled && model.isDDC { AutoBadge() }
                if preferences.menuShowsPercent {
                    Text(Brightness.localizedPercent(model.percent)).font(.subheadline.monospacedDigit()).foregroundStyle(.secondary)
                }
            }
            BrightnessSlider(value: model.percent) { state.setPercent($0, for: model.key) }
            switch model.status {
            case .reading:
                Text("Reading brightness…").font(.caption).foregroundStyle(.secondary)
            case .error(let message):
                Text(message).font(.caption).foregroundStyle(.orange).lineLimit(2)
            case .unresponsive:
                VStack(alignment: .leading, spacing: 2) {
                    Text("Not answering over DDC. Check that DDC/CI is on in the monitor's menu.")
                        .font(.caption)
                        .foregroundStyle(.orange)
                    Button("Rescan") { state.rescan() }
                        .buttonStyle(.link)
                        .font(.caption)
                }
            case .ok:
                EmptyView()
            }
        }
    }
}

private struct UnifiedRow: View {
    @EnvironmentObject private var state: AppState
    @EnvironmentObject private var preferences: Preferences

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("All displays").font(.subheadline.weight(.medium))
                Spacer()
                if state.autoIsFollowing { AutoBadge() }
                if preferences.menuShowsPercent {
                    Text(Brightness.localizedPercent(state.unifiedPercent))
                        .font(.subheadline.monospacedDigit())
                        .foregroundStyle(.secondary)
                }
            }
            BrightnessSlider(value: state.unifiedPercent) { state.setUnifiedPercent($0) }
            Text(state.activeDisplays.map(\.name).joined(separator: ", "))
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }
}
