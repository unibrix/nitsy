import AppKit
import CoreGraphics

/// Watches the events after which a monitor may have lost or reset its brightness:
/// display reconfiguration (dock replug, lid open or close, mode change), system and screen wake, and unlock.
@MainActor
final class LifecycleObserver {
    enum Event: String {
        case reconfigured = "display reconfiguration"
        case wake = "system wake"
        case screensWake = "screens woke"
        case unlock = "unlock"
    }

    var onEvent: ((Event) -> Void)?
    private var tokens: [NSObjectProtocol] = []
    private var registered = false

    /// The pointer CoreGraphics hands back to the reconfiguration callback; valid while registered.
    private var callbackContext: UnsafeMutableRawPointer { Unmanaged.passUnretained(self).toOpaque() }

    func start() {
        guard !registered else { return }
        registered = true
        CGDisplayRegisterReconfigurationCallback(displayReconfigurationCallback, callbackContext)

        let workspace = NSWorkspace.shared.notificationCenter
        tokens.append(workspace.addObserver(forName: NSWorkspace.didWakeNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.onEvent?(.wake) }
        })
        tokens.append(workspace.addObserver(forName: NSWorkspace.screensDidWakeNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.onEvent?(.screensWake) }
        })
        tokens.append(DistributedNotificationCenter.default().addObserver(forName: NSNotification.Name("com.apple.screenIsUnlocked"), object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.onEvent?(.unlock) }
        })
    }

    func stop() {
        guard registered else { return }
        registered = false
        CGDisplayRemoveReconfigurationCallback(displayReconfigurationCallback, callbackContext)
        tokens.forEach {
            NSWorkspace.shared.notificationCenter.removeObserver($0)
            DistributedNotificationCenter.default().removeObserver($0)
        }
        tokens.removeAll()
    }

    fileprivate func reconfigured() {
        onEvent?(.reconfigured)
    }
}

/// CoreGraphics calls this twice per change; only the end of a configuration matters.
private func displayReconfigurationCallback(_ display: CGDirectDisplayID, _ flags: CGDisplayChangeSummaryFlags,
                                            _ context: UnsafeMutableRawPointer?) {
    guard !flags.contains(.beginConfigurationFlag), let context else { return }
    let observer = Unmanaged<LifecycleObserver>.fromOpaque(context).takeUnretainedValue()
    DispatchQueue.main.async {
        MainActor.assumeIsolated { observer.reconfigured() }
    }
}
