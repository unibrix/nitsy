import AppKit
import CoreGraphics
import IOKit.hid

/// `--trace-keys`: logs what the brightness keys actually send, for diagnosing a keyboard whose keys Nitsy does not
/// hear. Off in normal use. While on, the brightness tap also listens to function keys and a raw HID trace runs.
/// Letters, digits and modifiers are never logged, only function and media keys, and only the first few events.
enum KeyTrace {
    static let enabled = CommandLine.arguments.contains("--trace-keys")

    /// Virtual key codes of F1–F20 and fn.
    private static let functionKeyCodes: Set<Int64> = [122, 120, 99, 118, 96, 97, 98, 100, 101, 109, 103, 111, 105, 107, 113, 106, 64, 79, 80, 90, 63]
    private static let budget = Budget(limit: 60)

    /// The extra events the brightness tap listens to while tracing (none otherwise); starts the raw HID trace.
    static func prepareTap() -> CGEventMask {
        guard enabled else { return 0 }
        DiagnosticsLog.shared.add("keys: tracing function keys; listen access \(CGPreflightListenEventAccess()), IOHID listen \(IOHIDCheckAccess(kIOHIDRequestTypeListenEvent).rawValue), IOHID post \(IOHIDCheckAccess(kIOHIDRequestTypePostEvent).rawValue)")
        DispatchQueue.main.async { HIDTrace.shared.start() }
        return (CGEventMask(1) << CGEventMask(CGEventType.keyDown.rawValue))
            | (CGEventMask(1) << CGEventMask(CGEventType.flagsChanged.rawValue))
    }

    /// An event that reached the brightness tap but is not a system-defined (media key) event.
    static func tapEvent(type: CGEventType, event: CGEvent) {
        guard enabled else { return }
        if type == .keyDown || type == .flagsChanged {
            let keyCode = event.getIntegerValueField(.keyboardEventKeycode)
            guard functionKeyCodes.contains(keyCode) else { return }
            log("\(type == .keyDown ? "keyDown" : "flagsChanged") keycode \(keyCode), flags 0x\(String(event.flags.rawValue, radix: 16))")
        } else {
            log("event of type \(type.rawValue) reached the brightness tap")
        }
    }

    /// A system-defined event, as the tap decoded it. Mouse-button events (subtype 7) arrive with every click and are skipped.
    static func systemEvent(subtype: Int16, data1: Int) {
        guard enabled, subtype != 7 else { return }
        let keyCode = (data1 & 0xFFFF_0000) >> 16
        let isDown = ((data1 & 0xFF00) >> 8) == 0x0A
        let isRepeat = (data1 & 0x1) == 1
        log("system event subtype \(subtype), key \(keyCode), \(isDown ? "down" : "up")\(isRepeat ? " repeat" : ""), data1 0x\(String(data1, radix: 16))")
    }

    fileprivate static func log(_ message: String) {
        switch budget.take() {
        case .granted: DiagnosticsLog.shared.add("keys: \(message)")
        case .exhaustedNow: DiagnosticsLog.shared.add("keys: further event traces muted")
        case .exhausted: break
        }
    }

    /// Lets through the first `limit` messages, from any thread.
    private final class Budget: @unchecked Sendable {
        enum Answer { case granted, exhaustedNow, exhausted }
        private let lock = NSLock()
        private let limit: Int
        private var used = 0
        init(limit: Int) { self.limit = limit }
        func take() -> Answer {
            lock.withLock {
                used += 1
                if used <= limit { return .granted }
                return used == limit + 1 ? .exhaustedNow : .exhausted
            }
        }
    }
}

/// The raw HID side of `--trace-keys`: function and media key usages straight from each keyboard, with its name.
@MainActor
private final class HIDTrace {
    static let shared = HIDTrace()
    private var manager: IOHIDManager?

    func start() {
        guard manager == nil else { return }
        let manager = IOHIDManagerCreate(kCFAllocatorDefault, IOOptionBits(kIOHIDOptionsTypeNone))
        let matches: [[String: Int]] = [
            [kIOHIDDeviceUsagePageKey: kHIDPage_GenericDesktop, kIOHIDDeviceUsageKey: kHIDUsage_GD_Keyboard],
            [kIOHIDDeviceUsagePageKey: kHIDPage_Consumer, kIOHIDDeviceUsageKey: kHIDUsage_Csmr_ConsumerControl],
            [kIOHIDDeviceUsagePageKey: 0xFF],
            [kIOHIDDeviceUsagePageKey: 0xFF00],
            [kIOHIDDeviceUsagePageKey: 0xFF01],
        ]
        IOHIDManagerSetDeviceMatchingMultiple(manager, matches as CFArray)
        IOHIDManagerRegisterInputValueCallback(manager, { _, _, sender, value in
            HIDTrace.report(value: value, sender: sender)
        }, nil)
        IOHIDManagerScheduleWithRunLoop(manager, CFRunLoopGetMain(), CFRunLoopMode.commonModes.rawValue)
        let result = IOHIDManagerOpen(manager, IOOptionBits(kIOHIDOptionsTypeNone))
        self.manager = manager
        DiagnosticsLog.shared.add("hid: trace open result \(result) (0 = ok)")
    }

    private nonisolated static func report(value: IOHIDValue, sender: UnsafeMutableRawPointer?) {
        let element = IOHIDValueGetElement(value)
        let page = IOHIDElementGetUsagePage(element)
        let usage = IOHIDElementGetUsage(element)
        if page == 0x07 && !((0x3A...0x45).contains(usage) || (0x68...0x73).contains(usage)) { return }
        if page == UInt32(kHIDPage_GenericDesktop) || page == UInt32(kHIDPage_LEDs) || page == UInt32(kHIDPage_Button) { return }
        var product = "?"
        if let sender {
            let device = Unmanaged<IOHIDDevice>.fromOpaque(sender).takeUnretainedValue()
            product = (IOHIDDeviceGetProperty(device, kIOHIDProductKey as CFString) as? String) ?? "?"
        }
        KeyTrace.log("hid \(product): page 0x\(String(page, radix: 16)) usage 0x\(String(usage, radix: 16)) value \(IOHIDValueGetIntegerValue(value))")
    }
}
