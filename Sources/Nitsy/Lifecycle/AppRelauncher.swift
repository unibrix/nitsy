import AppKit

/// Starts a fresh copy of Nitsy once this one has quit.
///
/// macOS decides when an app starts whether WindowServer may deliver key events to it. When Accessibility is
/// granted while Nitsy runs, the brightness key tap can still be created but never receives a key, so Nitsy
/// restarts itself (BetterDisplay asks its users to restart by hand for the same reason).
enum AppRelauncher {
    /// Only a bundled app can be reopened by path; `swift run` builds cannot.
    static var canRelaunch: Bool { Bundle.main.bundleURL.pathExtension == "app" }

    /// Spawns a shell that waits for this process to exit, then opens the bundle again; then quits.
    /// Returns false (and keeps running) when the helper could not be started.
    @MainActor
    @discardableResult
    static func relaunch(reason: String, safeMode: Bool) -> Bool {
        guard canRelaunch else {
            DiagnosticsLog.shared.add("restart Nitsy by hand: \(reason)")
            return false
        }
        let pid = ProcessInfo.processInfo.processIdentifier
        // $0 is the bundle path and "$@" the extra `open` arguments, so no path ever needs shell quoting.
        let script = "while /bin/kill -0 \(pid) 2>/dev/null; do /bin/sleep 0.1; done; exec /usr/bin/open \"$0\" \"$@\""
        var arguments = ["-c", script, Bundle.main.bundlePath]
        if safeMode { arguments += ["--args", "--safe-mode"] }
        let helper = Process()
        helper.executableURL = URL(fileURLWithPath: "/bin/sh")
        helper.arguments = arguments
        do {
            try helper.run()
        } catch {
            DiagnosticsLog.shared.add("restart failed (\(error.localizedDescription)); restart Nitsy by hand: \(reason)")
            return false
        }
        DiagnosticsLog.shared.add("restarting: \(reason)")
        NSApp.terminate(nil)
        return true
    }
}
