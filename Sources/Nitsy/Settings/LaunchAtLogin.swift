import Foundation
import ServiceManagement

/// Launch at login through SMAppService (macOS 13+). Works for the installed app bundle.
enum LaunchAtLogin {
    static var isEnabled: Bool { SMAppService.mainApp.status == .enabled }

    static var needsApproval: Bool { SMAppService.mainApp.status == .requiresApproval }

    static func set(_ enabled: Bool) {
        do {
            if enabled {
                try SMAppService.mainApp.register()
            } else {
                try SMAppService.mainApp.unregister()
            }
            DiagnosticsLog.shared.add("launch at login \(enabled ? "on" : "off")")
        } catch {
            DiagnosticsLog.shared.add("launch at login change failed: \(error.localizedDescription)")
        }
    }
}
