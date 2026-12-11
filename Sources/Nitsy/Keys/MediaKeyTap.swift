import AppKit
import CoreGraphics
import NitsyCore

/// Active CGEventTap for media-key brightness events, running on its own thread so a busy main thread never delays
/// typing. Claimed presses are swallowed and handed to `onPress` on the main thread; everything else passes through.
/// Needs the Accessibility permission; `start()` returns false without it.
final class MediaKeyTap: @unchecked Sendable {
    private static let systemDefinedType = CGEventType(rawValue: 14)!   // NX_SYSDEFINED
    private static let auxControlButtons: Int16 = 8                      // NX_SUBTYPE_AUX_CONTROL_BUTTONS
    private static let brightnessUp = 2                                  // NX_KEYTYPE_BRIGHTNESS_UP
    private static let brightnessDown = 3                                // NX_KEYTYPE_BRIGHTNESS_DOWN

    var onPress: ((BrightnessKeyPress) -> Void)?

    private let lock = NSLock()
    private var snapshot = KeyRoutingSnapshot()
    private var claimedDown = Set<Int>()
    private var port: CFMachPort?
    private var runLoop: CFRunLoop?
    private var thread: Thread?

    var isRunning: Bool { lock.withLock { port != nil } }

    func update(_ snapshot: KeyRoutingSnapshot) {
        lock.withLock { self.snapshot = snapshot }
    }

    @discardableResult
    func start() -> Bool {
        if isRunning { return true }
        let mask = (CGEventMask(1) << CGEventMask(Self.systemDefinedType.rawValue)) | KeyTrace.prepareTap()
        guard let port = CGEvent.tapCreate(
            tap: .cgSessionEventTap,
            place: .headInsertEventTap,
            options: .defaultTap,
            eventsOfInterest: mask,
            callback: { _, type, event, refcon in
                guard let refcon else { return Unmanaged.passUnretained(event) }
                let tap = Unmanaged<MediaKeyTap>.fromOpaque(refcon).takeUnretainedValue()
                return tap.handle(type: type, event: event)
            },
            userInfo: Unmanaged.passUnretained(self).toOpaque()
        ) else {
            DiagnosticsLog.shared.add("keys: event tap refused (Accessibility not granted?)")
            return false
        }
        // Both go to the tap's thread; CoreFoundation does not mark them Sendable, but they are made for this.
        nonisolated(unsafe) let tapPort = port
        nonisolated(unsafe) let source = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, port, 0)
        let ready = DispatchSemaphore(value: 0)
        let thread = Thread { [weak self] in
            let loop = CFRunLoopGetCurrent()
            CFRunLoopAddSource(loop, source, .commonModes)
            CGEvent.tapEnable(tap: tapPort, enable: true)
            self?.lock.withLock { self?.runLoop = loop }
            ready.signal()
            CFRunLoopRun()
        }
        thread.name = "app.nitsy.keys"
        thread.qualityOfService = .userInteractive
        lock.withLock {
            self.port = port
            self.thread = thread
        }
        thread.start()
        ready.wait()
        DiagnosticsLog.shared.add("keys: brightness key tap running")
        return true
    }

    func stop() {
        let (port, loop): (CFMachPort?, CFRunLoop?) = lock.withLock {
            defer {
                self.port = nil
                self.runLoop = nil
                self.thread = nil
                self.claimedDown.removeAll()
            }
            return (self.port, self.runLoop)
        }
        guard let port else { return }
        CGEvent.tapEnable(tap: port, enable: false)
        CFMachPortInvalidate(port)
        if let loop { CFRunLoopStop(loop) }
        DiagnosticsLog.shared.add("keys: brightness key tap stopped")
    }

    /// What WindowServer reports about this process's taps, for "Copy diagnostics".
    var systemReport: String {
        var count: UInt32 = 0
        CGGetEventTapList(0, nil, &count)
        var taps = [CGEventTapInformation](repeating: CGEventTapInformation(), count: Int(count))
        CGGetEventTapList(count, &taps, &count)
        let pid = ProcessInfo.processInfo.processIdentifier
        let mine = taps.prefix(Int(count)).filter { pid_t($0.tappingProcess) == pid }
        guard !mine.isEmpty else { return "no tap registered with WindowServer" }
        return mine.map { "tap enabled \($0.enabled), mask 0x\(String($0.eventsOfInterest, radix: 16)), latency avg \(Int($0.avgUsecLatency)) us" }
            .joined(separator: "; ")
    }

    private func handle(type: CGEventType, event: CGEvent) -> Unmanaged<CGEvent>? {
        if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
            if let port = lock.withLock({ port }) { CGEvent.tapEnable(tap: port, enable: true) }
            DiagnosticsLog.shared.add("keys: tap was disabled by the system (\(type.rawValue)); re-enabled")
            return Unmanaged.passUnretained(event)
        }
        guard type == Self.systemDefinedType, let nsEvent = NSEvent(cgEvent: event) else {
            KeyTrace.tapEvent(type: type, event: event)
            return Unmanaged.passUnretained(event)
        }
        let subtype = nsEvent.subtype.rawValue
        let data1 = nsEvent.data1
        let keyCode = (data1 & 0xFFFF_0000) >> 16
        let isDown = ((data1 & 0xFF00) >> 8) == 0x0A
        KeyTrace.systemEvent(subtype: subtype, data1: data1)
        guard subtype == Self.auxControlButtons,
              keyCode == Self.brightnessUp || keyCode == Self.brightnessDown else { return Unmanaged.passUnretained(event) }

        if !isDown {
            // Swallow the key-up only if we took the key-down.
            let claimed = lock.withLock { claimedDown.remove(keyCode) != nil }
            return claimed ? nil : Unmanaged.passUnretained(event)
        }
        let current = lock.withLock { snapshot }
        guard current.enabled else {
            DiagnosticsLog.shared.add("keys: brightness key left to macOS (Nitsy's keys are off)")
            return Unmanaged.passUnretained(event)
        }
        let targets = current.targets(pointer: event.location)
        guard !targets.isEmpty else {
            let pointer = KeyRouting.display(at: event.location).map { String($0) } ?? "none"
            DiagnosticsLog.shared.add("keys: brightness key left to macOS (pointer on display \(pointer), Nitsy drives \(current.ddcDisplays.sorted()))")
            return Unmanaged.passUnretained(event)
        }
        lock.withLock { _ = claimedDown.insert(keyCode) }
        let fine = event.flags.contains(.maskAlternate) && event.flags.contains(.maskShift)
        let press = BrightnessKeyPress(up: keyCode == Self.brightnessUp, targets: targets, fine: fine)
        DispatchQueue.main.async { [weak self] in self?.onPress?(press) }
        return nil
    }
}
