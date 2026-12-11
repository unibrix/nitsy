import AppKit
@preconcurrency import ApplicationServices   // kAXTrustedCheckOptionPrompt is an unannotated C global
import Combine
import NitsyCore

/// A brightness key press, already routed to the displays it drives.
struct BrightnessKeyPress {
    let up: Bool
    let targets: [CGDirectDisplayID]
    /// Option and Shift were held: a quarter step, as with the Mac's own brightness and volume keys.
    var fine = false
}

/// Everything about the brightness keys: the two sources that hear them, the Accessibility permission they need,
/// other brightness apps that may own them, and routing each press to the displays it drives.
///
/// The event tap (MediaKeyTap) hears media-key events; the raw HID stream (HIDBrightnessKeys) hears a Mac keyboard's
/// F1/F2, which macOS routes to the built-in display below every event tap. A press can reach both a few
/// milliseconds apart, so echoes are dropped here. Claimed presses go to `onPress` on the main thread.
@MainActor
final class BrightnessKeys: ObservableObject {
    /// Apps that also take the brightness keys or drive DDC. While one runs, Nitsy leaves the keys alone unless told otherwise.
    static let conflictingApps: [String: String] = [
        "pro.betterdisplay.BetterDisplay": "BetterDisplay",
        "me.guillaumeb.MonitorControl": "MonitorControl",
        "fyi.lunar.Lunar": "Lunar",
    ]
    /// The same physical press arriving from both sources is this close together.
    private static let echoWindow: TimeInterval = 0.05

    @Published private(set) var accessibilityTrusted = false
    @Published private(set) var conflictingApp: String?

    var onPress: ((BrightnessKeyPress) -> Void)?

    private let preferences: Preferences
    private let tap = MediaKeyTap()
    private let keyboard = HIDBrightnessKeys()
    /// Mode, rule and displays as AppState last sent them; `enabled` is decided here.
    private var routing = KeyRoutingSnapshot()
    private var started = false
    private var safeMode = false
    private var trustPoll: Timer?
    private var lastPressAt: TimeInterval = 0
    private var lastPressUp = false
    private var loggedFirstPress = false
    private var subscriptions: Set<AnyCancellable> = []

    init(preferences: Preferences) {
        self.preferences = preferences
    }

    /// Another brightness app is running and the user has not asked Nitsy to take the keys anyway.
    var blockedByConflict: Bool { conflictingApp != nil && !preferences.ignoreConflicts }

    // MARK: - Lifecycle

    func start(safeMode: Bool) {
        guard !started else { return }
        started = true
        self.safeMode = safeMode
        tap.onPress = { [weak self] press in
            MainActor.assumeIsolated { self?.accept(press, from: "media key") }
        }
        keyboard.onPress = { [weak self] up in
            MainActor.assumeIsolated { self?.keyboardPress(up: up) }
        }
        let workspace = NSWorkspace.shared.notificationCenter
        for name in [NSWorkspace.didLaunchApplicationNotification, NSWorkspace.didTerminateApplicationNotification] {
            workspace.publisher(for: name)
                .receive(on: DispatchQueue.main)
                .sink { [weak self] _ in self?.refreshConflicts() }
                .store(in: &subscriptions)
        }
        preferences.$keysEnabled.dropFirst().merge(with: preferences.$ignoreConflicts.dropFirst())
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in self?.apply() }
            .store(in: &subscriptions)
        refreshConflicts()
        accessibilityTrusted = AXIsProcessTrusted()
        // Prompt once, and only when Nitsy would actually use the keys (not while another app owns them).
        if preferences.keysEnabled && !accessibilityTrusted && !blockedByConflict {
            if preferences.accessibilityPrompted { startTrustPolling() } else { requestAccessibility() }
        }
        apply()
    }

    func stop() {
        tap.stop()
        keyboard.stop()
    }

    /// The displays and choices a press is routed by; AppState sends them whenever they change.
    func route(mode: EffectiveMode, rule: KeyTargetRule, ddcDisplays: Set<CGDirectDisplayID>) {
        routing.mode = mode
        routing.rule = rule
        routing.ddcDisplays = ddcDisplays
        apply()
    }

    /// Starts or stops both sources and hands the tap the current routing.
    private func apply() {
        guard started else { return }
        let allowed = preferences.keysEnabled && accessibilityTrusted && !blockedByConflict
        routing.enabled = allowed && !routing.ddcDisplays.isEmpty
        tap.update(routing)
        if routing.enabled {
            if !tap.isRunning, !tap.start() {
                accessibilityTrusted = Self.accessibilityGrantedNow()
                startTrustPolling()
            }
        } else if tap.isRunning {
            tap.stop()
        }
        // The keyboard source stays open while no monitor answers (its presses then go nowhere): a monitor switched
        // off and on drops out for a few seconds, and reopening every keyboard each time is slow and can be refused.
        if allowed {
            if !keyboard.isRunning { keyboard.start() }
        } else if keyboard.isRunning {
            keyboard.stop()
        }
    }

    // MARK: - Presses

    /// A press from the keyboard's raw HID stream, routed here with the pointer where it is now.
    private func keyboardPress(up: Bool) {
        let targets = routing.targets(pointer: CGEvent(source: nil)?.location)
        guard !targets.isEmpty else {
            if routing.enabled {
                DiagnosticsLog.shared.add("keys: brightness key left to macOS (pointer not on a display Nitsy drives)")
            }
            return
        }
        // Option+Shift held means a quarter step. Read at the moment of the press: macOS keeps Option and Shift
        // current (fn is the one it leaves stale, which HIDBrightnessKeys tracks itself).
        let fine = NSEvent.modifierFlags.isSuperset(of: [.option, .shift])
        accept(BrightnessKeyPress(up: up, targets: targets, fine: fine), from: "keyboard")
    }

    private func accept(_ press: BrightnessKeyPress, from source: String) {
        let now = ProcessInfo.processInfo.systemUptime
        if press.up == lastPressUp, now - lastPressAt < Self.echoWindow { return }
        lastPressAt = now
        lastPressUp = press.up
        if !loggedFirstPress {
            loggedFirstPress = true
            DiagnosticsLog.shared.add("keys: first brightness key received (\(source)), driving display \(press.targets)")
        }
        onPress?(press)
    }

    // MARK: - Accessibility

    /// "Allow…" in the menu and in Settings. The prompt call also puts Nitsy back in the Accessibility list, with its
    /// current signature, after its entry was removed there. The pane opens as well, since macOS may not prompt again.
    func allowAccessibility() {
        DiagnosticsLog.shared.add("keys: asking for Accessibility")
        requestAccessibility()
        if !accessibilityTrusted { openAccessibilitySettings() }
    }

    /// Shows the system's Accessibility prompt and waits for the grant.
    private func requestAccessibility() {
        preferences.accessibilityPrompted = true
        let options = [kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true] as CFDictionary
        accessibilityTrusted = AXIsProcessTrustedWithOptions(options)
        startTrustPolling()
    }

    private func openAccessibilitySettings() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility") {
            NSWorkspace.shared.open(url)
        }
        startTrustPolling()
    }

    /// Whether Accessibility is granted. Inside an app both calls answer from a cache (measured: repeated calls reach
    /// tccd once) that its own framework refreshes when permissions change, so the poll asks both. macOS answers
    /// CGPreflightPostEventAccess() from the Accessibility setting.
    private static func accessibilityGrantedNow() -> Bool {
        CGPreflightPostEventAccess() || AXIsProcessTrusted()
    }

    private func startTrustPolling() {
        guard trustPoll == nil, !accessibilityTrusted else { return }
        // The timer fires on the main run loop; its block is nonisolated, so the poll itself runs on the main actor
        // and only reports back whether the timer is done.
        trustPoll = Timer.scheduledTimer(withTimeInterval: 2, repeats: true) { [weak self] timer in
            let done = MainActor.assumeIsolated { self?.pollTrust() ?? true }
            if done { timer.invalidate() }
        }
        trustPoll?.tolerance = 0.5
    }

    /// One poll: true once Accessibility is granted, so the timer stops.
    private func pollTrust() -> Bool {
        guard Self.accessibilityGrantedNow() else { return false }
        trustPoll = nil
        accessibilityTrusted = true
        DiagnosticsLog.shared.add("keys: Accessibility granted")
        // A tap created now would get no keys until Nitsy starts again (see AppRelauncher).
        if !AppRelauncher.relaunch(reason: "Accessibility was granted while Nitsy was running", safeMode: safeMode) {
            apply()
        }
        return true
    }

    // MARK: - Other brightness apps

    private func refreshConflicts() {
        let running = NSWorkspace.shared.runningApplications.compactMap(\.bundleIdentifier)
        let name = running.lazy.compactMap { Self.conflictingApps[$0] }.first
        guard name != conflictingApp else { return }
        conflictingApp = name
        DiagnosticsLog.shared.add(name.map { "conflict: \($0) is running" } ?? "conflict: none running")
        apply()
    }

    // MARK: - Diagnostics

    var diagnosticLines: [String] {
        ["keys: enabled \(preferences.keysEnabled), accessibility \(accessibilityTrusted), conflict \(conflictingApp ?? "none") (ignored \(preferences.ignoreConflicts)), tap running \(tap.isRunning), keyboard source running \(keyboard.isRunning)",
         "keys: WindowServer reports \(tap.systemReport)"]
    }

    #if DEBUG
    /// Sample state for offscreen previews, which never start the key sources.
    func setPreviewState(accessibilityTrusted: Bool, conflictingApp: String?) {
        self.accessibilityTrusted = accessibilityTrusted
        self.conflictingApp = conflictingApp
    }
    #endif
}
