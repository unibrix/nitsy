import AppKit
import IOKit.hid

/// Watches the keyboard's raw HID input for the brightness keys and reports each press.
///
/// On a Mac keyboard the brightness keys are F1 and F2. When they mean "brightness" (the default, "use F-keys as
/// standard function keys" off), macOS routes them to the built-in display's brightness below every CGEventTap point,
/// so an event tap — the way MonitorControl, m1ddc and Nitsy's first attempt all listened — never sees them. With the
/// lid closed there is no built-in display to dim, so the press simply vanishes. The device's own HID stream still
/// carries it, so Nitsy listens there instead.
///
/// This only observes; it never seizes the keyboard, so ordinary typing is untouched. macOS still does its own
/// (no-op, in clamshell) brightness handling for the same key — harmless, and why presses are de-duplicated downstream.
///
/// Every IOHID call runs on the listener's own thread, never on the main thread, because opening a keyboard can block.
/// Right after an unlock macOS once took two 5-second timeouts per keyboard and then refused each one; with the open on
/// the main thread the menu froze for a minute, and the refused keyboards stayed deaf until Nitsy restarted. The
/// listener now opens them again, with growing pauses, and again whenever a keyboard connects.
@MainActor
final class HIDBrightnessKeys {
    /// Called on the main thread for each fresh press; `true` means brighter.
    var onPress: ((Bool) -> Void)?

    /// Whether the source was asked to run. The listener may still be opening the keyboards.
    private(set) var isRunning = false
    private let listener = Listener()

    func start() {
        guard !isRunning else { return }
        isRunning = true
        listener.start { [weak self] up in
            DispatchQueue.main.async { self?.onPress?(up) }
        }
    }

    func stop() {
        guard isRunning else { return }
        isRunning = false
        listener.stop()
    }

    deinit {
        // The listener's thread closes the keyboards before letting the listener go.
        listener.stop()
    }
}

/// The IOHID side of `HIDBrightnessKeys`, on a thread of its own with its own run loop. Everything below `runLoop`
/// belongs to that thread; `start` and `stop` only hand it work, so they return at once however long the keyboards
/// take to open, and the work runs in the order it was handed over.
private final class Listener: @unchecked Sendable {
    private static let keyboardPage: UInt32 = 0x07   // Keyboard/Keypad
    private static let consumerPage: UInt32 = 0x0C    // Consumer
    private static let appleTopCasePage: UInt32 = 0x00FF   // Apple keyboards report fn here...
    private static let appleKeyboardPage: UInt32 = 0xFF00  // ...or here
    private static let fnUsage: UInt32 = 0x03
    private static let f1: UInt32 = 0x3A              // brightness down on a Mac keyboard
    private static let f2: UInt32 = 0x3B              // brightness up
    private static let consumerDown: UInt32 = 0x70    // some external keyboards
    private static let consumerUp: UInt32 = 0x6F
    /// A key still marked down this long after its press lost its release report; the next press counts again.
    private static let staleAfter: TimeInterval = 2
    /// Opening the keyboards normally takes milliseconds; anything slower goes to the diagnostics.
    private static let slowOpen: TimeInterval = 1
    /// Pauses before opening the keyboards again after macOS refused one; the last one repeats.
    private static let retryDelays: [TimeInterval] = [5, 15, 30, 60, 300]
    /// About 40 minutes of retries. A refusal that outlasts them is not a passing one; the next keyboard to connect,
    /// or turning the keys off and on, starts a new round.
    private static let maxAttempts = 12
    /// After a keyboard connects, the pause before opening them all again, so a dock's devices are opened together.
    private static let arrivalPause: TimeInterval = 2
    /// A run loop mode holding only the manager's own sources, run while opening; see `open(first:)`.
    private static let openingMode = CFRunLoopMode("app.nitsy.hid.opening" as CFString)

    private let lock = NSLock()
    private var runLoop: CFRunLoop?

    private var wanted = false
    private var deliver: (@Sendable (Bool) -> Void)?
    private var manager: IOHIDManager?
    /// Devices the manager had when it opened; the open's own result covers them.
    private var openedWith: Set<IOHIDDevice> = []
    private var reopenTimer: CFRunLoopTimer?
    private var attempts = 0
    private var lastValue: [UInt64: Int] = [:]
    private var pressedAt: [UInt64: TimeInterval] = [:]
    /// The physical fn (Globe) key, tracked from the keyboard's own reports. Trusted only while recent: a lost release
    /// report must not leave every later F1/F2 press treated as a function key.
    private var fnDown = false
    private var fnChangedAt: TimeInterval = 0
    private var fnHeld: Bool { fnDown && ProcessInfo.processInfo.systemUptime - fnChangedAt < 10 }
    private var notes = 0

    /// Starts listening; `deliver` is called on the listener's thread for each fresh press.
    func start(deliver: @escaping @Sendable (Bool) -> Void) {
        perform {
            self.wanted = true
            self.deliver = deliver
            self.open(first: true)
        }
    }

    func stop() {
        guard lock.withLock({ runLoop != nil }) else { return }
        perform {
            guard self.wanted else { return }
            self.wanted = false
            self.close()
            self.deliver = nil
            self.attempts = 0
            DiagnosticsLog.shared.add("keys: HID brightness source stopped")
        }
    }

    // MARK: - The listener's thread

    /// Runs `work` on the listener's thread, after all work handed to it before.
    private func perform(_ work: @escaping @Sendable () -> Void) {
        let loop = listenerRunLoop()
        CFRunLoopPerformBlock(loop, CFRunLoopMode.defaultMode.rawValue, work)
        CFRunLoopWakeUp(loop)
    }

    /// The thread's run loop, starting the thread the first time. Waits only for the thread to begin, never for IOHID.
    private func listenerRunLoop() -> CFRunLoop {
        lock.withLock {
            if let runLoop { return runLoop }
            let ready = DispatchSemaphore(value: 0)
            nonisolated(unsafe) var started: CFRunLoop?
            let thread = Thread {
                started = CFRunLoopGetCurrent()
                // The manager is scheduled in the common modes, so it is in this one too.
                CFRunLoopAddCommonMode(started, Self.openingMode)
                // An empty run loop returns at once; the port keeps it waiting for work.
                RunLoop.current.add(NSMachPort(), forMode: .default)
                ready.signal()
                CFRunLoopRun()
            }
            thread.name = "app.nitsy.hid"
            thread.qualityOfService = .userInteractive
            thread.start()
            ready.wait()
            runLoop = started
            return started!
        }
    }

    // MARK: - Opening and closing

    /// Opens every keyboard. `first` is the start of listening, as opposed to opening them again.
    private func open(first: Bool) {
        guard wanted, manager == nil else { return }
        let manager = IOHIDManagerCreate(kCFAllocatorDefault, IOOptionBits(kIOHIDOptionsTypeNone))
        let matches: [[String: Int]] = [
            [kIOHIDDeviceUsagePageKey: Int(kHIDPage_GenericDesktop), kIOHIDDeviceUsageKey: Int(kHIDUsage_GD_Keyboard)],
            [kIOHIDDeviceUsagePageKey: Int(kHIDPage_Consumer), kIOHIDDeviceUsageKey: Int(kHIDUsage_Csmr_ConsumerControl)],
        ]
        IOHIDManagerSetDeviceMatchingMultiple(manager, matches as CFArray)
        // `close()` removes both callbacks, and runs before the listener can go away, so the contexts need no retain.
        let context = Unmanaged.passUnretained(self).toOpaque()
        IOHIDManagerRegisterInputValueCallback(manager, { context, _, _, value in
            guard let context else { return }
            Unmanaged<Listener>.fromOpaque(context).takeUnretainedValue().handle(value)
        }, context)
        IOHIDManagerRegisterDeviceMatchingCallback(manager, { context, _, _, device in
            guard let context else { return }
            Unmanaged<Listener>.fromOpaque(context).takeUnretainedValue().matched(device)
        }, context)
        IOHIDManagerScheduleWithRunLoop(manager, CFRunLoopGetCurrent(), CFRunLoopMode.commonModes.rawValue)
        self.manager = manager
        let began = ProcessInfo.processInfo.systemUptime
        let result = IOHIDManagerOpen(manager, IOOptionBits(kIOHIDOptionsTypeNone))
        let took = ProcessInfo.processInfo.systemUptime - began
        openedWith = (IOHIDManagerCopyDevices(manager) as? Set<IOHIDDevice>) ?? []
        let slow = took > Self.slowOpen ? String(format: ", took %.1f s", took) : ""
        if first {
            let access = IOHIDCheckAccess(kIOHIDRequestTypeListenEvent).rawValue
            DiagnosticsLog.shared.add("keys: HID brightness source started (open \(Self.hex(result)), access \(access)\(slow))")
        } else if attempts > 0 || !slow.isEmpty {
            DiagnosticsLog.shared.add("keys: opened the keyboards again\(attempts > 0 ? ", attempt \(attempts)" : "") (open \(Self.hex(result))\(slow))")
        }
        // The manager finishes setting up on its next run loop turn, where it reports the devices it found. Closed
        // before that, it and its devices stay open for good, so give it that turn now, in a mode where nothing else
        // runs: a stop handed over meanwhile then always finds it complete. Bounded, in case a device keeps reporting.
        var turns = 0
        while turns < 50, CFRunLoopRunInMode(Self.openingMode, 0, true) == .handledSource { turns += 1 }
        if result == kIOReturnSuccess {
            attempts = 0
        } else {
            retryLater(because: "macOS refused a keyboard (\(Self.hex(result)))")
        }
    }

    /// Closes the keyboards and forgets what they reported. The caller decides whether to open them again.
    private func close() {
        if let reopenTimer { CFRunLoopTimerInvalidate(reopenTimer) }
        reopenTimer = nil
        guard let manager else { return }
        IOHIDManagerUnscheduleFromRunLoop(manager, CFRunLoopGetCurrent(), CFRunLoopMode.commonModes.rawValue)
        IOHIDManagerRegisterInputValueCallback(manager, nil, nil)
        IOHIDManagerRegisterDeviceMatchingCallback(manager, nil, nil)
        IOHIDManagerClose(manager, IOOptionBits(kIOHIDOptionsTypeNone))
        self.manager = nil
        openedWith.removeAll()
        lastValue.removeAll()
        pressedAt.removeAll()
        fnDown = false
    }

    /// A device the manager found. One that arrives after the open (a reconnect, a dock) is opened by the manager on
    /// its own, and a refusal then goes unreported, so open everything again shortly, the way it was at the start,
    /// which reports one.
    private func matched(_ device: IOHIDDevice) {
        guard manager != nil, openedWith.remove(device) == nil else { return }
        attempts = 0
        reopen(after: Self.arrivalPause)
    }

    /// After macOS refused a keyboard: opens them all again after a growing pause. A device object remembers being
    /// refused and gives the same answer when asked again, so only a fresh manager, with fresh devices, gets a new
    /// answer from macOS.
    private func retryLater(because reason: String) {
        guard wanted, reopenTimer == nil else { return }
        guard attempts < Self.maxAttempts else {
            DiagnosticsLog.shared.add("keys: \(reason) after \(attempts) attempts; waiting for a keyboard to connect")
            return
        }
        let delay = Self.retryDelays[min(attempts, Self.retryDelays.count - 1)]
        attempts += 1
        if attempts <= Self.retryDelays.count {
            DiagnosticsLog.shared.add("keys: \(reason); opening the keyboards again in \(Int(delay)) s")
        }
        reopen(after: delay)
    }

    /// Closes and opens every keyboard after `delay`, unless that is already due sooner.
    private func reopen(after delay: TimeInterval) {
        let due = CFAbsoluteTimeGetCurrent() + delay
        if let reopenTimer {
            if CFRunLoopTimerGetNextFireDate(reopenTimer) > due { CFRunLoopTimerSetNextFireDate(reopenTimer, due) }
            return
        }
        let timer = CFRunLoopTimerCreateWithHandler(kCFAllocatorDefault, due, 0, 0, 0) { [weak self] _ in
            guard let self else { return }
            self.reopenTimer = nil
            guard self.wanted else { return }
            self.close()
            self.open(first: false)
        }
        CFRunLoopAddTimer(CFRunLoopGetCurrent(), timer, .defaultMode)
        reopenTimer = timer
    }

    // MARK: - Presses

    private func handle(_ value: IOHIDValue) {
        let element = IOHIDValueGetElement(value)
        let page = IOHIDElementGetUsagePage(element)
        let usage = IOHIDElementGetUsage(element)
        let intValue = IOHIDValueGetIntegerValue(value)
        if usage == Self.fnUsage && (page == Self.appleTopCasePage || page == Self.appleKeyboardPage) {
            fnDown = intValue != 0
            fnChangedAt = ProcessInfo.processInfo.systemUptime
            return
        }
        let up: Bool
        switch (page, usage) {
        case (Self.keyboardPage, Self.f1), (Self.consumerPage, Self.consumerDown): up = false
        case (Self.keyboardPage, Self.f2), (Self.consumerPage, Self.consumerUp): up = true
        default: return
        }
        // The device reports the same press through several elements; act once, on the press, not on the release.
        let key = (UInt64(page) << 32) | UInt64(usage)
        let now = ProcessInfo.processInfo.systemUptime
        let previous = lastValue[key] ?? 0
        lastValue[key] = intValue
        guard intValue == 1 else { return }
        if previous == 1 {
            guard now - (pressedAt[key] ?? 0) > Self.staleAfter else { return }
            note("keys: a brightness key release went missing; counting the new press")
        }
        pressedAt[key] = now
        if page == Self.keyboardPage && !Self.functionKeysMeanBrightness(fnHeld: fnHeld) {
            note("keys: F\(usage == Self.f1 ? 1 : 2) used as a function key (fn \(fnHeld ? "held" : "not held"))")
            return
        }
        deliver?(up)
    }

    /// F1/F2 mean brightness unless fn is held; with "Use F1, F2, etc. keys as standard function keys" on, it is the
    /// other way round. Read on every press, so a change in System Settings applies at once.
    private static func functionKeysMeanBrightness(fnHeld: Bool) -> Bool {
        let standardFunctionKeys = UserDefaults(suiteName: UserDefaults.globalDomain)?.bool(forKey: "com.apple.keyboard.fnState") ?? false
        return standardFunctionKeys ? fnHeld : !fnHeld
    }

    // MARK: - Diagnostics

    /// Unusual cases go to the diagnostics, a limited number of times.
    private func note(_ message: String) {
        notes += 1
        if notes <= 30 { DiagnosticsLog.shared.add(message) }
    }

    private static func hex(_ result: IOReturn) -> String {
        "0x" + String(UInt32(bitPattern: result), radix: 16)
    }
}
