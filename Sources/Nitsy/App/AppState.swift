import AppKit
import Combine
import DDCKit
import NitsyCore
import SwiftUI

/// What the menu and Settings show, and the brightness changes they make.
///
/// Owns the parts that do the work: display control (DisplayController), the brightness keys (BrightnessKeys),
/// restores (RestoreCoordinator), automatic brightness (AutoBrightnessController) and the popups (BrightnessPopups);
/// answers their questions as their delegate, and keeps them in step with the preferences. Views read the published
/// state and the preferences, and change things only through the methods here.
@MainActor
final class AppState: ObservableObject {
    static let shared = AppState(preferences: Preferences(defaults: .standard),
                                 store: BrightnessStore(fileURL: BrightnessStore.defaultFileURL))

    @Published private(set) var displays: [DisplayModel] = []
    @Published private(set) var safeMode = false
    /// The Apple displays online (the built-in panel, a Studio Display…), by name; macOS controls their brightness.
    @Published private(set) var appleDisplayNames: [String] = []
    /// Every display online is an Apple one, so there is nothing for Nitsy to drive.
    @Published private(set) var onlyAppleDisplays = false

    let preferences: Preferences
    private let store: BrightnessStore
    private let controller: DisplayController
    private let keys: BrightnessKeys
    private let restore: RestoreCoordinator
    private let auto: AutoBrightnessController
    private let openDisplay = OpenDisplayClient()
    private let popups = BrightnessPopups()
    private var started = false
    /// Slider and key changes win over state updates arriving from in-flight writes for a moment.
    private var lastUserChanges: [String: Date] = [:]
    private var subscriptions: Set<AnyCancellable> = []

    static var version: String {
        (Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String) ?? DDCKit.version
    }

    init(preferences: Preferences, store: BrightnessStore) {
        self.preferences = preferences
        self.store = store
        controller = DisplayController(store: store)
        keys = BrightnessKeys(preferences: preferences)
        restore = RestoreCoordinator(controller: controller, store: store)
        auto = AutoBrightnessController(store: store)
        // Views observe this object: pass on changes of the preferences and the key state it also exposes.
        preferences.objectWillChange.sink { [weak self] _ in self?.objectWillChange.send() }.store(in: &subscriptions)
        keys.objectWillChange.sink { [weak self] _ in self?.objectWillChange.send() }.store(in: &subscriptions)
    }

    // MARK: - Derived state

    var activeDisplays: [DisplayModel] { displays.filter(\.enabled) }

    var effectiveMode: EffectiveMode {
        .resolve(ddcDisplayCount: activeDisplays.count, choice: preferences.multiMode)
    }

    /// The main display among the active ones, else the first; Unified mode follows its level.
    private var primaryDisplay: DisplayModel? { activeDisplays.first(where: \.isMain) ?? activeDisplays.first }

    var unifiedPercent: Double? { primaryDisplay?.percent }

    var menuGlyphState: MenuBarGlyph.State {
        if displays.isEmpty { return .off }
        let troubled = displays.contains { model in
            if case .error = model.status { return true }
            return model.status == .unresponsive
        }
        return troubled ? .troubled : .normal
    }

    var accessibilityTrusted: Bool { keys.accessibilityTrusted }
    /// What automatic brightness follows right now, for Settings and the menu.
    var autoStatus: AutoBrightnessController.Status { auto.status }

    /// Automatic brightness is driving the monitors now (the menu marks their levels "Auto").
    var autoIsFollowing: Bool {
        switch auto.status {
        case .followingBuiltIn, .followingDisplay, .followingSun: return true
        case .off, .paused, .noSource: return false
        }
    }
    var conflictingApp: String? { keys.conflictingApp }

    /// Where per-display settings are saved, for Settings › Advanced; nil in previews.
    var settingsFileURL: URL? { store.fileURL }

    // MARK: - Lifecycle

    func start(safeMode: Bool) {
        guard !started else { return }
        started = true
        self.safeMode = safeMode
        DiagnosticsLog.shared.add("Nitsy \(Self.version) starting" + (safeMode ? " in SAFE MODE (Shift held): no automatic writes" : ""))
        controller.delegate = self
        restore.delegate = self
        auto.delegate = self
        openDisplay.delegate = self
        popups.style = preferences.popupStyle
        popups.showsPercent = preferences.popupShowsPercent
        popups.onSlide = { [weak self] displayID, level in self?.slide(displayID, to: level) }
        keys.onPress = { [weak self] press in self?.handle(press) }
        keys.start(safeMode: safeMode)
        restore.start()
        auto.enabled = preferences.autoBrightness
        observePreferences()
        controller.rescan(reason: "launch")
        openDisplay.start()
    }

    func shutdown() {
        keys.stop()
        restore.stop()
        openDisplay.stop()
        store.flush()
        DiagnosticsLog.shared.add("Nitsy quitting")
    }

    func rescan() {
        controller.rescan(reason: "requested from the menu")
    }

    func allowAccessibility() {
        keys.allowAccessibility()
    }

    /// Side effects of preference changes. Delivered on the main queue, after the new value is stored.
    private func observePreferences() {
        preferences.$multiMode.dropFirst().receive(on: DispatchQueue.main).sink { [weak self] mode in
            DiagnosticsLog.shared.add("mode: \(mode.rawValue)")
            self?.routeKeys()
        }.store(in: &subscriptions)
        preferences.$keyTargetRule.dropFirst().receive(on: DispatchQueue.main).sink { [weak self] _ in
            self?.routeKeys()
        }.store(in: &subscriptions)
        preferences.$autoBrightness.dropFirst().receive(on: DispatchQueue.main).sink { [weak self] enabled in
            DiagnosticsLog.shared.add("auto: \(enabled ? "on" : "off")")
            self?.auto.enabled = enabled
        }.store(in: &subscriptions)
        preferences.$keysEnabled.dropFirst().sink { enabled in
            DiagnosticsLog.shared.add("keys: \(enabled ? "on" : "off")")
        }.store(in: &subscriptions)
        preferences.$popupStyle.dropFirst().receive(on: DispatchQueue.main).sink { [weak self] style in
            self?.popupStyleChanged(style)
        }.store(in: &subscriptions)
        preferences.$popupShowsPercent.dropFirst().receive(on: DispatchQueue.main).sink { [weak self] shows in
            self?.popupPercentChanged(shows)
        }.store(in: &subscriptions)
    }

    private func popupStyleChanged(_ style: PopupStyle) {
        popups.style = style
        DiagnosticsLog.shared.add("osd: popup style \(style.rawValue)")
        showPopupOnce()
    }

    private func popupPercentChanged(_ shows: Bool) {
        popups.showsPercent = shows
        DiagnosticsLog.shared.add("osd: popup percentage \(shows ? "on" : "off")")
        showPopupOnce()
    }

    /// Shows the popup at the current brightness, so a change to how it looks is visible right away.
    private func showPopupOnce() {
        if let display = primaryDisplay, let fraction = display.percent {
            popups.show(fraction, on: display.displayID)
        }
    }

    // MARK: - Brightness changes (slider, keys)

    /// A change by the user (slider, keys, the banner's slider). Automatic brightness learns from it.
    func setPercent(_ fraction: Double, for key: String) {
        guard let level = write(fraction, for: key), let model = displays.first(where: { $0.key == key }) else { return }
        lastUserChanges[key] = Date()
        // An iPad has its own light sensor; automatic brightness is for the monitors.
        if model.isDDC { auto.learn(level, for: model) }
    }

    /// Sends a level to a display and remembers it; returns the level written, nil for an unknown display.
    private func write(_ fraction: Double, for key: String) -> Double? {
        guard let index = displays.firstIndex(where: { $0.key == key }) else { return nil }
        let clamped = Brightness.clamp(fraction)
        if case .openDisplay(let deviceID) = displays[index].kind {
            // OpenDisplay keeps the level for the device itself and sends it again on every connect: nothing to save.
            guard openDisplay.set(deviceID, level: clamped) else { return nil }
            displays[index].percent = clamped
            return clamped
        }
        guard let entry = controller.entries[key] else { return nil }
        let maximum = displays[index].maximum
        displays[index].percent = clamped
        entry.display.setValue(Brightness.raw(clamped, maximum: maximum))
        store.update(key, name: displays[index].name) {
            $0.lastPercent = clamped
            $0.maximum = maximum
        }
        return clamped
    }

    /// A drag on the system banner's own slider.
    private func slide(_ displayID: CGDirectDisplayID, to fraction: Double) {
        guard let model = displays.first(where: { $0.displayID == displayID && $0.enabled }) else { return }
        if effectiveMode == .unified { setUnifiedPercent(fraction) } else { setPercent(fraction, for: model.key) }
    }

    func setUnifiedPercent(_ fraction: Double) {
        for display in activeDisplays { setPercent(fraction, for: display.key) }
    }

    /// One key step on each display the press drives, shown in one popup. In Unified mode every display moves to the
    /// same stepped level, starting from the unified (main) value, and the popup shows it on the main display when
    /// that is one of them: there is one popup, and shown per display it would end on whichever came last.
    private func handle(_ press: BrightnessKeyPress) {
        let targets = press.targets.compactMap { id in displays.first { $0.displayID == id && $0.enabled } }
        let unifiedStart = effectiveMode == .unified ? unifiedPercent ?? 0.5 : nil
        var levels: [CGDirectDisplayID: Double] = [:]
        for model in targets {
            let next = Brightness.step(from: unifiedStart ?? model.percent ?? 0.5, up: press.up,
                                       steps: preferences.stepCount, fine: press.fine)
            setPercent(next, for: model.key)
            levels[model.displayID] = next
        }
        guard let shown = targets.first(where: \.isMain) ?? targets.first, let level = levels[shown.displayID] else { return }
        popups.show(level, on: shown.displayID, fine: press.fine)
    }

    // MARK: - Per-display settings

    func setEnabled(_ enabled: Bool, for key: String) {
        guard let model = displays.first(where: { $0.key == key }) else { return }
        store.update(key, name: model.name) { $0.enabled = enabled }
        rebuildModels()
    }

    func floor(for key: String) -> Double { store.floorPercent(for: key) }

    func setFloor(_ floor: Double, for key: String) {
        guard let model = displays.first(where: { $0.key == key }) else { return }
        store.update(key, name: model.name) { $0.floorPercent = min(max(floor, 0), 0.5) }
        objectWillChange.send()
    }

    /// Automatic brightness forgets what it learned for a display.
    func forgetLearnedBrightness(for key: String) {
        guard let model = displays.first(where: { $0.key == key }) else { return }
        auto.forget(model)
    }

    func profile(for key: String) -> PacingProfile { store.record(for: key)?.profile ?? .default }

    func setProfile(_ profile: PacingProfile, for key: String) {
        guard let model = displays.first(where: { $0.key == key }) else { return }
        store.update(key, name: model.name) { $0.profile = profile }
        controller.entries[key]?.display.updateProfile(profile)
        objectWillChange.send()
    }

    // MARK: - Models

    private func rebuildModels() {
        let now = Date()
        var models: [DisplayModel] = []
        for entry in controller.orderedEntries {
            let key = entry.display.key
            let state = entry.display.state
            let record = store.record(for: key)
            let maximum = state.maximum ?? record?.maximum ?? 100
            let recentlyChanged = lastUserChanges[key].map { now.timeIntervalSince($0) < 1.5 } ?? false
            var percent = displays.first(where: { $0.key == key })?.percent
            if !recentlyChanged, let current = state.current, let fraction = Brightness.fraction(current, maximum: maximum) {
                percent = fraction
            }
            let status: DisplayModel.Status
            if entry.display.isUnresponsive {
                status = .unresponsive
            } else if let error = state.lastError {
                status = .error(error.description)
            } else if state.current == nil {
                status = .reading
            } else {
                status = .ok
            }
            models.append(DisplayModel(
                key: key, name: entry.paired.name, displayID: entry.display.displayID, isMain: entry.paired.display.isMain,
                percent: percent, maximum: maximum, status: status, enabled: record?.enabled ?? true
            ))
        }

        // The devices OpenDisplay can set the backlight of, after the monitors. One with an older app is not listed:
        // Nitsy could do nothing with a key over it.
        for device in openDisplay.devices.sorted(by: { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }) {
            guard let level = device.brightness else { continue }
            let key = DisplayModel.openDisplayKey(device.id)
            let recentlyChanged = lastUserChanges[key].map { now.timeIntervalSince($0) < 1.5 } ?? false
            let shown = displays.first(where: { $0.key == key })?.percent
            let displayID = device.displayID ?? kCGNullDirectDisplay
            models.append(DisplayModel(
                key: key, name: device.name, displayID: displayID,
                isMain: displayID != kCGNullDirectDisplay && CGDisplayIsMain(displayID) != 0,
                percent: recentlyChanged ? shown ?? level : level, maximum: 100, status: .ok,
                enabled: store.record(for: key)?.enabled ?? true, kind: .openDisplay(deviceID: device.id)
            ))
        }

        let online = controller.lastResult?.displays ?? []
        let apple = online.filter(\.display.isApple)
        let names = apple.map { $0.display.isBuiltin ? String(localized: "the built-in display") : $0.name }
        if names != appleDisplayNames { appleDisplayNames = names }
        let only = !online.isEmpty && apple.count == online.count
        if only != onlyAppleDisplays { onlyAppleDisplays = only }

        if models != displays {
            displays = models
            routeKeys()
        }
    }

    private func routeKeys() {
        let driven = activeDisplays.map(\.displayID).filter { $0 != kCGNullDirectDisplay }
        keys.route(mode: effectiveMode, rule: preferences.keyTargetRule, ddcDisplays: Set(driven))
    }

    #if DEBUG
    /// A detached state for offscreen previews: preferences and store in memory, nothing started.
    static func preview(displays: [DisplayModel], mode: MultiDisplayMode, safeMode: Bool = false,
                        accessibility: Bool = true, conflict: String? = nil,
                        auto: AutoBrightnessController.Status = .off) -> AppState {
        let state = AppState(preferences: Preferences(defaults: nil), store: BrightnessStore(fileURL: nil))
        state.displays = displays
        state.safeMode = safeMode
        state.preferences.multiMode = mode
        state.preferences.keysEnabled = true
        state.preferences.autoBrightness = auto != .off
        state.auto.setPreviewStatus(auto)
        state.keys.setPreviewState(accessibilityTrusted: accessibility, conflictingApp: conflict)
        return state
    }
    #endif

    // MARK: - Diagnostics

    var diagnosticsReport: String {
        var lines: [String] = []
        lines.append("Nitsy \(Self.version), DDCKit \(DDCKit.version), macOS \(ProcessInfo.processInfo.operatingSystemVersionString)")
        lines.append("safe mode: \(safeMode)  mode: \(preferences.multiMode.rawValue) (effective \(effectiveMode))  step: 1/\(preferences.stepCount)")
        lines.append("restore: \(restoreBlocker.map { "blocked (\($0))" } ?? "active")")
        lines += keys.diagnosticLines
        lines += auto.diagnosticLines
        lines += popups.diagnosticLines
        lines += controller.diagnosticLines
        lines += openDisplay.diagnosticLines
        lines += Updater.shared.diagnosticLines
        lines.append("store: \(store.fileURL?.path ?? "in memory")")
        lines.append("")
        lines.append(DiagnosticsLog.shared.text)
        return lines.joined(separator: "\n")
    }
}

// MARK: - Delegate of the parts

extension AppState: DisplayControllerDelegate {
    func displaysDidChange() { rebuildModels() }
    func displayDidAppear(_ key: String) { restore.displayDidAppear(key) }
}

extension AppState: OpenDisplayClientDelegate {
    func openDisplayDevicesDidChange() { rebuildModels() }
}

extension AppState: RestoreCoordinatorDelegate {
    /// Why an automatic restore would be skipped right now, or nil when it may run.
    var restoreBlocker: String? {
        if !preferences.restoreEnabled { return "restore is turned off" }
        if safeMode { return "safe mode" }
        if keys.blockedByConflict, let app = keys.conflictingApp { return "\(app) is in charge of brightness" }
        return nil
    }

    func lastUserChange(for key: String) -> Date? { lastUserChanges[key] }
    func automaticTarget(for key: String) -> Double? { auto.target(for: key) }
    func restoreDidFinish() { rebuildModels() }
}

extension AppState: AutoBrightnessDelegate {
    /// Why automatic brightness leaves the monitors alone right now, or nil when it may drive them.
    var autoPause: AutoBrightnessController.Pause? {
        if safeMode { return .safeMode }
        if keys.blockedByConflict, let app = keys.conflictingApp { return .otherApp(app) }
        return nil
    }

    func applyAutomaticLevel(_ level: Double, for key: String) { _ = write(level, for: key) }
    func autoBrightnessStatusDidChange() { objectWillChange.send() }
}
