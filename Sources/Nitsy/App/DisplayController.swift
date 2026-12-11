import CoreGraphics
import DDCKit
import Foundation
import NitsyCore

@MainActor
protocol DisplayControllerDelegate: AnyObject {
    /// The displays or their state changed.
    func displaysDidChange()
    /// A newly paired display answered its first read.
    func displayDidAppear(_ key: String)
}

/// Owns one `DDCDisplay` per online DDC monitor, keeps each paired with the right I2C service, and saves what the
/// monitors report. Discovery runs off the main thread; results are applied on the main actor.
@MainActor
final class DisplayController {
    struct Entry {
        let display: DDCDisplay
        var paired: PairedDisplay
    }

    private(set) var entries: [String: Entry] = [:]
    private(set) var lastResult: DiscoveryResult?
    weak var delegate: DisplayControllerDelegate?

    private let store: BrightnessStore
    private let queue = DispatchQueue(label: "app.nitsy.discovery", qos: .userInitiated)
    private var scanInFlight = false
    private var scanAgain = false
    private var completions: [() -> Void] = []

    init(store: BrightnessStore) {
        self.store = store
    }

    /// Main display first, then by name.
    var orderedEntries: [Entry] {
        entries.values.sorted { a, b in
            if a.paired.display.isMain != b.paired.display.isMain { return a.paired.display.isMain }
            return a.paired.name.localizedCaseInsensitiveCompare(b.paired.name) == .orderedAscending
        }
    }

    func rescan(reason: String, completion: (() -> Void)? = nil) {
        if let completion { completions.append(completion) }
        if scanInFlight {
            scanAgain = true
            return
        }
        scanInFlight = true
        DiagnosticsLog.shared.add("rescan: \(reason)")
        queue.async {
            let result = DisplayDiscovery.discover()
            Task { @MainActor in self.apply(result) }
        }
    }

    private func apply(_ result: DiscoveryResult) {
        lastResult = result
        if !result.privateAPIAvailable {
            DiagnosticsLog.shared.add("IOAVService functions missing on this macOS: DDC disabled")
        }
        var seen = Set<String>()
        for paired in result.displays where !paired.display.isBuiltin && paired.hasService {
            let key = paired.identity.key
            seen.insert(key)
            if var entry = entries[key] {
                let moved = entry.paired.node?.entryID != paired.node?.entryID || entry.display.displayID != paired.id
                if moved || entry.display.isUnresponsive, let transport = paired.makeTransport() {
                    entry.display.replaceTransport(transport, displayID: paired.id)
                    DiagnosticsLog.shared.add("\(key): re-paired with \(paired.node?.pipe ?? "?") as display \(paired.id)")
                    entry.display.refresh()
                }
                entry.paired = paired
                entries[key] = entry
            } else if let transport = paired.makeTransport() {
                let profile = store.record(for: key)?.profile ?? .default
                let display = DDCDisplay(key: key, displayID: paired.id, transport: transport, profile: profile)
                display.onStateChange = { [weak self] _ in
                    Task { @MainActor in
                        self?.recordReading(key)
                        self?.delegate?.displaysDidChange()
                    }
                }
                display.onServiceLost = { [weak self] in
                    Task { @MainActor in self?.rescan(reason: "\(key) lost its I2C service") }
                }
                entries[key] = Entry(display: display, paired: paired)
                DiagnosticsLog.shared.add("\(key): paired with \(paired.node?.pipe ?? "?") score \(paired.score) as display \(paired.id)")
                display.refresh { [weak self] _ in
                    Task { @MainActor in self?.delegate?.displayDidAppear(key) }
                }
            }
        }
        for key in entries.keys where !seen.contains(key) {
            entries.removeValue(forKey: key)
            DiagnosticsLog.shared.add("\(key): no longer online")
        }
        scanInFlight = false
        entries.keys.forEach(recordReading)
        delegate?.displaysDidChange()
        let finished = completions
        completions.removeAll()
        finished.forEach { $0() }
        if scanAgain {
            scanAgain = false
            rescan(reason: "queued while scanning")
        }
    }

    /// Remembers a monitor's maximum and where its service lives. The saved level is seeded from the first read
    /// only, so a monitor that comes back at a default level does not overwrite what the user chose.
    private func recordReading(_ key: String) {
        guard let entry = entries[key] else { return }
        let state = entry.display.state
        guard let current = state.current, let maximum = state.maximum, maximum > 0 else { return }
        store.update(key, name: entry.paired.name) {
            $0.maximum = maximum
            $0.lastRegistryPath = entry.paired.node?.path
            if $0.lastPercent == nil { $0.lastPercent = Brightness.fraction(current, maximum: maximum) }
        }
    }

    var diagnosticLines: [String] {
        var lines: [String] = []
        for entry in orderedEntries {
            let state = entry.display.state
            lines.append("display \(entry.display.displayID) \(entry.paired.name) [\(entry.display.key)] pipe \(entry.paired.node?.pipe ?? "-") score \(entry.paired.score)")
            lines.append("   current \(state.current.map(String.init) ?? "-") / \(state.maximum.map(String.init) ?? "-")  failures \(state.consecutiveFailures)  last error \(state.lastError?.description ?? "-")")
            lines.append("   profile \(entry.display.profile)")
        }
        for node in lastResult?.unpairedServices ?? [] {
            lines.append("unpaired external service on \(node.pipe ?? "-")")
        }
        return lines
    }
}
