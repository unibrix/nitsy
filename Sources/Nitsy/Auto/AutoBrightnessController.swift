import AppKit
import CoreGraphics
import DDCKit
import NitsyCore

/// Automatic brightness. While the built-in display or an Apple display is on, each external monitor follows that
/// display's brightness, which macOS adjusts to the room's light (its light sensor). With none on (a closed lid, say),
/// each follows daylight instead: sunrise and sunset at the time zone's location, so no location access is needed.
///
/// Each monitor maps its input through its own curve (`DisplayRecord.syncCurve` / `sunCurve`), since the same
/// percentage is a different brightness on different panels. A new curve passes through the monitor's current level,
/// so turning this on changes nothing at first; every manual change (slider, keys, the banner's slider) adds a point
/// to it, the way macOS's own automatic brightness learns. `forget` starts a monitor over.
@MainActor
protocol AutoBrightnessDelegate: AnyObject {
    /// The displays Nitsy drives.
    var activeDisplays: [DisplayModel] { get }
    /// Why automatic brightness should leave the monitors alone right now, or nil when it may drive them.
    var autoPause: AutoBrightnessController.Pause? { get }
    /// When the user last changed a display's brightness.
    func lastUserChange(for key: String) -> Date?
    /// Sets a display's level; not a user change.
    func applyAutomaticLevel(_ level: Double, for key: String)
    func autoBrightnessStatusDidChange()
}

@MainActor
final class AutoBrightnessController {
    /// What the monitors follow.
    enum Source: Equatable {
        /// The built-in display's brightness, 0…1.
        case builtIn(level: Double)
        /// An Apple display's brightness, 0…1.
        case appleDisplay(name: String, level: Double)
        /// Daylight, 0 at night to 1 by day, from the sun's height in degrees.
        case sun(daylight: Double, elevation: Double)

        /// The curve input, 0…1.
        var weight: Double {
            switch self {
            case .builtIn(let level), .appleDisplay(_, let level): return level
            case .sun(let daylight, _): return daylight
            }
        }

        var followsSun: Bool { if case .sun = self { return true } else { return false } }
    }

    /// Why automatic brightness leaves the monitors alone for now.
    enum Pause: Equatable {
        case safeMode
        case otherApp(String)
    }

    /// What Settings and the menu say about it.
    enum Status: Equatable {
        case off
        case followingBuiltIn
        case followingDisplay(String)
        case followingSun
        case paused(Pause)
        /// No display to follow, and the time zone has no known location.
        case noSource
    }

    /// A monitor moves once its target is this far from its level; smaller changes are not worth a DDC write.
    private static let threshold = 0.02
    /// After a manual change, a monitor is left alone this long (a drag or a run of key presses).
    private static let userGrace: TimeInterval = 5

    weak var delegate: AutoBrightnessDelegate?

    private(set) var status: Status = .off
    private(set) var source: Source?
    private let store: BrightnessStore
    private var timer: Timer?
    private var located: (zone: String, coordinate: (latitude: Double, longitude: Double)?)?

    init(store: BrightnessStore) {
        self.store = store
    }

    var enabled = false {
        didSet {
            guard enabled != oldValue else { return }
            timer?.invalidate()
            timer = nil
            if enabled {
                let timer = Timer(timeInterval: 1, repeats: true) { [weak self] _ in
                    MainActor.assumeIsolated { self?.tick() }
                }
                timer.tolerance = 0.3
                RunLoop.main.add(timer, forMode: .common)
                self.timer = timer
            }
            tick()
        }
    }

    /// Following a source and not paused: the monitors' levels are this controller's to set.
    var isActive: Bool { enabled && source != nil && delegate?.autoPause == nil }

    /// The level a display should have now, for a restore after wake or reconnect; nil while not active.
    func target(for key: String) -> Double? {
        guard isActive, let source, let curve = storedCurve(key, sun: source.followsSun) else { return nil }
        return curve.level(at: source.weight)
    }

    /// The user set a display's level by hand: its curve for the current source now gives that level here.
    func learn(_ level: Double, for model: DisplayModel) {
        guard isActive, let source else { return }
        let ratio = source.followsSun ? AutoBrightness.sunRatio : AutoBrightness.syncRatio
        store.update(model.key, name: model.name) { record in
            var curve = (source.followsSun ? record.sunCurve : record.syncCurve)
                ?? AutoBrightness.Curve(level: level, at: source.weight, ratio: ratio)
            curve.learn(level: level, at: source.weight)
            if source.followsSun { record.sunCurve = curve } else { record.syncCurve = curve }
        }
    }

    /// Forgets what a display learned, for both kinds of source; it starts again from its level at the time.
    func forget(_ model: DisplayModel) {
        store.update(model.key, name: model.name) {
            $0.syncCurve = nil
            $0.sunCurve = nil
        }
        DiagnosticsLog.shared.add("auto: \(model.key) learned levels forgotten")
    }

    // MARK: - Following

    private func tick() {
        source = enabled ? currentSource() : nil
        let paused = enabled ? delegate?.autoPause : nil
        let newStatus: Status
        switch (enabled, paused, source) {
        case (false, _, _): newStatus = .off
        case (true, let pause?, _): newStatus = .paused(pause)
        case (true, nil, nil): newStatus = .noSource
        case (true, nil, .builtIn?): newStatus = .followingBuiltIn
        case (true, nil, .appleDisplay(let name, _)?): newStatus = .followingDisplay(name)
        case (true, nil, .sun?): newStatus = .followingSun
        }
        if newStatus != status {
            status = newStatus
            DiagnosticsLog.shared.add("auto: \(newStatus)")
            delegate?.autoBrightnessStatusDidChange()
        }
        guard paused == nil, let source else { return }
        let now = Date()
        for model in delegate?.activeDisplays ?? [] where model.enabled && model.isDDC {
            guard let current = model.percent else { continue }
            if let changed = delegate?.lastUserChange(for: model.key), now.timeIntervalSince(changed) < Self.userGrace { continue }
            let target = curve(for: model, source: source, current: current).level(at: source.weight)
            if abs(target - current) >= Self.threshold { delegate?.applyAutomaticLevel(target, for: model.key) }
        }
    }

    /// The display's curve for this kind of source; a new one passes through its current level.
    private func curve(for model: DisplayModel, source: Source, current: Double) -> AutoBrightness.Curve {
        if let curve = storedCurve(model.key, sun: source.followsSun) { return curve }
        let ratio = source.followsSun ? AutoBrightness.sunRatio : AutoBrightness.syncRatio
        let curve = AutoBrightness.Curve(level: current, at: source.weight, ratio: ratio)
        store.update(model.key, name: model.name) {
            if source.followsSun { $0.sunCurve = curve } else { $0.syncCurve = curve }
        }
        DiagnosticsLog.shared.add(String(format: "auto: %@ starts its %@ curve at %.2f → %.0f%%", model.key,
                                         source.followsSun ? "daylight" : "display", source.weight, current * 100))
        return curve
    }

    private func storedCurve(_ key: String, sun: Bool) -> AutoBrightness.Curve? {
        let record = store.record(for: key)
        return sun ? record?.sunCurve : record?.syncCurve
    }

    private func currentSource() -> Source? {
        if let display = Self.followableDisplay() { return display }
        guard let coordinate = coordinate() else { return nil }
        let elevation = SunPosition.elevation(latitude: coordinate.latitude, longitude: coordinate.longitude, at: Date())
        return .sun(daylight: SunPosition.daylight(elevation: elevation), elevation: elevation)
    }

    /// The built-in display if it is on, else an Apple display that is on, with the brightness macOS gives it.
    private static func followableDisplay() -> Source? {
        guard let readBrightness = DisplayServicesBrightness.read else { return nil }
        var ids = [CGDirectDisplayID](repeating: 0, count: 16)
        var count: UInt32 = 0
        guard CGGetOnlineDisplayList(16, &ids, &count) == .success else { return nil }
        let awake = ids.prefix(Int(count)).filter { CGDisplayIsActive($0) != 0 && CGDisplayIsAsleep($0) == 0 }
        let candidates = awake.filter { CGDisplayIsBuiltin($0) != 0 } + awake.filter {
            CGDisplayIsBuiltin($0) == 0 && CGDisplayVendorNumber($0) == OnlineDisplay.appleVendor
        }
        for id in candidates {
            guard let level = readBrightness(id) else { continue }
            if CGDisplayIsBuiltin(id) != 0 { return .builtIn(level: level) }
            let name = NSScreen.screens.first { $0.displayID == id }?.localizedName ?? String(localized: "Apple display")
            return .appleDisplay(name: name, level: level)
        }
        return nil
    }

    /// The time zone's coordinates, looked up again only when the zone changes.
    private func coordinate() -> (latitude: Double, longitude: Double)? {
        let zone = TimeZone.autoupdatingCurrent.identifier
        if let located, located.zone == zone { return located.coordinate }
        let table = (try? String(contentsOfFile: "/usr/share/zoneinfo/zone.tab", encoding: .utf8)) ?? ""
        let coordinate = SunPosition.coordinate(forTimeZone: zone, zoneTable: table)
        located = (zone, coordinate)
        DiagnosticsLog.shared.add("auto: time zone \(zone) at \(coordinate.map { "\($0.latitude), \($0.longitude)" } ?? "unknown location")")
        return coordinate
    }

    #if DEBUG
    /// Sample state for offscreen previews, which never start the timer.
    func setPreviewStatus(_ status: Status) {
        self.status = status
    }
    #endif

    // MARK: - Diagnostics

    var diagnosticLines: [String] {
        var line = "auto: \(enabled ? "on" : "off"), \(status)"
        if let source { line += String(format: ", input %.2f", source.weight) }
        if case .sun(_, let elevation)? = source { line += String(format: ", sun %.1f°", elevation) }
        if let located { line += ", zone \(located.zone)" }
        var lines = [line]
        for model in delegate?.activeDisplays ?? [] where model.isDDC {
            let record = store.record(for: model.key)
            func text(_ curve: AutoBrightness.Curve?) -> String {
                guard let curve else { return "-" }
                return curve.points.sorted { $0.weight < $1.weight }
                    .map { String(format: "%.2f→%.0f%%", $0.weight, $0.level * 100) }.joined(separator: " ")
            }
            lines.append("auto: \(model.key) display curve \(text(record?.syncCurve)), daylight curve \(text(record?.sunCurve))")
        }
        return lines
    }
}

/// The brightness macOS keeps for the built-in display and Apple displays, from the private DisplayServices framework
/// (what Control Center's slider sets). `read` is nil on a macOS without it.
private enum DisplayServicesBrightness {
    private typealias GetBrightness = @convention(c) (CGDirectDisplayID, UnsafeMutablePointer<Float>) -> Int32

    static let read: (@Sendable (CGDirectDisplayID) -> Double?)? = {
        guard let handle = dlopen("/System/Library/PrivateFrameworks/DisplayServices.framework/DisplayServices", RTLD_LAZY),
              let symbol = dlsym(handle, "DisplayServicesGetBrightness") else { return nil }
        let get = unsafeBitCast(symbol, to: GetBrightness.self)
        return { id in
            var level: Float = 0
            return get(id, &level) == 0 ? Brightness.clamp(Double(level)) : nil
        }
    }()
}
