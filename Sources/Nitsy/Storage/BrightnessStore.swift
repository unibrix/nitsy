import DDCKit
import Foundation
import NitsyCore

/// Everything Nitsy remembers about one monitor, keyed by `DisplayIdentity.key` so it follows the monitor across
/// ports, docks and reboots.
struct DisplayRecord: Codable, Equatable {
    var name: String
    var lastPercent: Double?
    var maximum: UInt16?
    var enabled = true
    /// Never restore automatically below this fraction (0…1).
    var floorPercent = Brightness.defaultFloor
    var profile = PacingProfile.default
    /// Automatic brightness: how this monitor follows the built-in or an Apple display, and daylight. Learned from
    /// manual changes; nil until automatic brightness first drives the monitor.
    var syncCurve: AutoBrightness.Curve?
    var sunCurve: AutoBrightness.Curve?
    var lastRegistryPath: String?
    var updatedAt: Date?
}

/// Per-display records in a JSON file, written at most once per second.
@MainActor
final class BrightnessStore {
    /// ~/Library/Application Support/Nitsy/displays.json
    static var defaultFileURL: URL {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Nitsy", isDirectory: true)
            .appendingPathComponent("displays.json")
    }

    private(set) var records: [String: DisplayRecord] = [:]
    /// Where the records are saved; nil keeps them in memory only (previews).
    let fileURL: URL?
    private var saveScheduled = false

    init(fileURL: URL?) {
        self.fileURL = fileURL
        load()
    }

    func record(for key: String) -> DisplayRecord? { records[key] }

    /// Automatic restores never go below this for the display.
    func floorPercent(for key: String) -> Double { records[key]?.floorPercent ?? Brightness.defaultFloor }

    func update(_ key: String, name: String, _ mutate: (inout DisplayRecord) -> Void) {
        let existing = records[key]
        var record = existing ?? DisplayRecord(name: name)
        record.name = name
        mutate(&record)
        // Compare before stamping the time, so unchanged records never trigger a write.
        if let existing, existing == record { return }
        record.updatedAt = Date()
        records[key] = record
        scheduleSave()
    }

    func flush() {
        saveScheduled = false
        guard let fileURL else { return }
        do {
            try FileManager.default.createDirectory(at: fileURL.deletingLastPathComponent(), withIntermediateDirectories: true)
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
            encoder.dateEncodingStrategy = .iso8601
            try encoder.encode(records).write(to: fileURL, options: .atomic)
        } catch {
            DiagnosticsLog.shared.add("store: save failed: \(error.localizedDescription)")
        }
    }

    private func load() {
        guard let fileURL, let data = try? Data(contentsOf: fileURL) else { return }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        do {
            records = try decoder.decode([String: DisplayRecord].self, from: data)
        } catch {
            DiagnosticsLog.shared.add("store: \(fileURL.path) unreadable, starting empty: \(error.localizedDescription)")
        }
    }

    private func scheduleSave() {
        guard !saveScheduled else { return }
        saveScheduled = true
        DispatchQueue.main.asyncAfter(deadline: .now() + 1) { [weak self] in
            MainActor.assumeIsolated { self?.flush() }
        }
    }
}
