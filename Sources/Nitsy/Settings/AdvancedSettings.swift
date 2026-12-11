import AppKit
import SwiftUI

/// Settings › Advanced: the app itself (version, updates), then troubleshooting (safe mode, rescanning, diagnostics
/// and the saved display settings).
struct AdvancedSettings: View {
    @EnvironmentObject private var state: AppState
    @EnvironmentObject private var updater: Updater
    @State private var copied = false

    var body: some View {
        Form {
            Section {
                LabeledContent("Version", value: AppState.version)
                if updater.isAvailable {
                    Toggle("Check for updates automatically", isOn: $updater.checksAutomatically)
                    LabeledContent("Updates") {
                        Button("Check Now") { updater.checkForUpdates() }
                    }
                }
            }
            Section {
                if state.safeMode {
                    LabeledContent("Safe mode") { Text("On until Nitsy restarts") }
                }
                LabeledContent("Displays") {
                    Button("Rescan") { state.rescan() }
                }
                LabeledContent("Diagnostics") {
                    Button {
                        NSPasteboard.general.clearContents()
                        NSPasteboard.general.setString(state.diagnosticsReport, forType: .string)
                        copied = true
                    } label: {
                        copied ? Text("Copied") : Text("Copy")
                    }
                }
                LabeledContent("Saved display settings") {
                    Button("Show in Finder") {
                        if let url = state.settingsFileURL { NSWorkspace.shared.activateFileViewerSelecting([url]) }
                    }
                    .disabled(state.settingsFileURL == nil)
                }
            } footer: {
                // In line with the rows' text above it.
                Note("Hold Shift while Nitsy starts for safe mode: no automatic brightness changes for that session.")
                    .padding(.horizontal, 10)
            }
            Section {
            } footer: {
                poweredBy
            }
        }
        .formStyle(.grouped)
        .onAppear { updater.refresh() }
    }

    /// The credit line at the bottom of the pane; "Unibrix" opens the company's site.
    private var poweredBy: some View {
        var unibrix = AttributedString("Unibrix")
        unibrix.link = URL(string: "https://www.unibrix.com")
        return Text("Powered by \(unibrix)")
            .font(.caption)
            .foregroundStyle(.secondary)
            .frame(maxWidth: .infinity)
    }
}
