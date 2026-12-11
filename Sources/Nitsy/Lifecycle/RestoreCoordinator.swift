import CoreGraphics
import DDCKit
import Foundation
import NitsyCore

/// Restores the saved brightness after launch, reconnect, wake and unlock.
///
/// Guards, in order: nothing blocks restores (turned off, safe mode, another brightness app in charge); the display is
/// enabled; a saved value exists and is not below the display's floor; the display is online and answers a read first;
/// nothing is written when the monitor already shows the saved value; a change by the user meanwhile wins. While
/// automatic brightness is active, the level is its target instead of the saved one.
@MainActor
protocol RestoreCoordinatorDelegate: AnyObject {
    /// Why restores are skipped right now, or nil when they may run.
    var restoreBlocker: String? { get }
    /// When the user last changed a display's brightness.
    func lastUserChange(for key: String) -> Date?
    /// While automatic brightness is active, the level it wants for a display; restores use it instead of the saved one.
    func automaticTarget(for key: String) -> Double?
    /// After each restore attempt, so the UI shows the level the monitor ended at.
    func restoreDidFinish()
}

@MainActor
final class RestoreCoordinator {
    weak var delegate: RestoreCoordinatorDelegate?

    private let controller: DisplayController
    private let store: BrightnessStore
    private let lifecycle = LifecycleObserver()
    private var pending: DispatchWorkItem?
    private var restoring = Set<String>()

    init(controller: DisplayController, store: BrightnessStore) {
        self.controller = controller
        self.store = store
    }

    func start() {
        lifecycle.onEvent = { [weak self] event in self?.schedule(after: event) }
        lifecycle.start()
    }

    /// A newly paired display answered its first read.
    func displayDidAppear(_ key: String) {
        restoreIfNeeded(key, reason: "display appeared")
    }

    func stop() {
        lifecycle.stop()
        pending?.cancel()
    }

    /// Debounced: a dock replug or wake fires several events within a second or two.
    private func schedule(after event: LifecycleObserver.Event) {
        DiagnosticsLog.shared.add("lifecycle: \(event.rawValue)")
        pending?.cancel()
        let work = DispatchWorkItem { [weak self] in
            MainActor.assumeIsolated {
                guard let self else { return }
                self.controller.rescan(reason: event.rawValue) { [weak self] in
                    self?.restoreAll(reason: event.rawValue)
                }
            }
        }
        pending = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 2, execute: work)
    }

    private func restoreAll(reason: String) {
        for entry in controller.orderedEntries {
            restoreIfNeeded(entry.display.key, reason: reason)
        }
    }

    private func restoreIfNeeded(_ key: String, reason: String) {
        if let blocker = delegate?.restoreBlocker {
            DiagnosticsLog.shared.add("restore \(key) (\(reason)): skipped, \(blocker)")
            return
        }
        guard !restoring.contains(key) else { return }
        guard let record = store.record(for: key), record.enabled else { return }
        let level: Double
        if let target = delegate?.automaticTarget(for: key) {
            // Automatic brightness decides; its curves are the user's own choices, so the floor does not apply.
            level = target
        } else {
            guard let saved = record.lastPercent else { return }
            guard saved >= record.floorPercent else {
                DiagnosticsLog.shared.add("restore \(key): saved \(Brightness.percentText(saved)) is below the floor \(Brightness.percentText(record.floorPercent)), skipped")
                return
            }
            level = saved
        }
        restoring.insert(key)
        Task { @MainActor in
            await self.restore(key, to: level, reason: reason)
            self.restoring.remove(key)
            self.delegate?.restoreDidFinish()
        }
    }

    private func restore(_ key: String, to level: Double, reason: String) async {
        guard let display = controller.entries[key]?.display else { return }

        // Wait until the display is online and answering (up to 10 s), never writing blind.
        var current: VCPReply?
        for _ in 0 ..< 20 {
            if CGDisplayIsOnline(display.displayID) != 0, let reply = try? await display.refresh() {
                current = reply
                break
            }
            try? await Task.sleep(nanoseconds: 500_000_000)
            if controller.entries[key] == nil { return }
        }
        guard let reply = current else {
            DiagnosticsLog.shared.add("restore \(key) (\(reason)): display did not answer within 10 s, skipped")
            return
        }
        let target = Brightness.raw(level, maximum: reply.maximum > 0 ? reply.maximum : 100)
        if abs(Int(reply.current) - Int(target)) <= 1 {
            DiagnosticsLog.shared.add("restore \(key) (\(reason)): already at \(reply.current)")
            return
        }
        if let changed = delegate?.lastUserChange(for: key), Date().timeIntervalSince(changed) < 15 {
            DiagnosticsLog.shared.add("restore \(key) (\(reason)): user changed brightness meanwhile, skipped")
            return
        }
        for attempt in 1 ... 2 {
            guard CGDisplayIsOnline(display.displayID) != 0 else { break }
            do {
                let after = try await display.setValueVerified(target)
                DiagnosticsLog.shared.add("restore \(key) (\(reason)): \(reply.current) -> \(after.current) (target \(Brightness.percentText(level)))")
                return
            } catch {
                DiagnosticsLog.shared.add("restore \(key) (\(reason)): attempt \(attempt) failed: \(error)")
                try? await Task.sleep(nanoseconds: 1_000_000_000)
            }
        }
    }
}
