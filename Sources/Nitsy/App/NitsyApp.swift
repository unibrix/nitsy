import SwiftUI

@main
struct NitsyApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @StateObject private var state = AppState.shared

    init() {
        #if DEBUG
        DeveloperCommands.runIfRequested()
        #endif
    }

    var body: some Scene {
        MenuBarExtra {
            MenuContentView()
                .environmentObject(state)
                .environmentObject(state.preferences)
                .environmentObject(Updater.shared)
        } label: {
            Image(nsImage: MenuBarGlyph.image(for: state.menuGlyphState))
                .accessibilityLabel("Nitsy brightness")
        }
        .menuBarExtraStyle(.window)
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        // macOS flags a windowless app as eligible for automatic termination (lsappinfo showed
        // LSApplicationWouldBeTerminatedByTALKey = true), so it could quit Nitsy while it looks idle.
        // A background utility that owns the brightness keys must keep running.
        ProcessInfo.processInfo.disableAutomaticTermination("Nitsy handles brightness keys and restores in the background")
        // Agent app: no Dock icon even when run unbundled with `swift run Nitsy`.
        NSApp.setActivationPolicy(.accessory)
        // Holding Shift while Nitsy starts disables every automatic write for this session.
        // `--safe-mode` carries it across Nitsy's own restart.
        let safeMode = NSEvent.modifierFlags.contains(.shift) || CommandLine.arguments.contains("--safe-mode")
        MainActor.assumeIsolated {
            MenuBarIcon.shared.start()
            AppState.shared.start(safeMode: safeMode)
            Updater.shared.start()
        }
        #if DEBUG
        // `--restart-test`: exercises AppRelauncher three seconds after launch (the new copy starts without the flag).
        if CommandLine.arguments.contains("--restart-test") {
            DispatchQueue.main.asyncAfter(deadline: .now() + 3) {
                MainActor.assumeIsolated { _ = AppRelauncher.relaunch(reason: "--restart-test", safeMode: safeMode) }
            }
        }
        #endif
    }

    func applicationWillTerminate(_ notification: Notification) {
        MainActor.assumeIsolated {
            AppState.shared.shutdown()
        }
    }
}
