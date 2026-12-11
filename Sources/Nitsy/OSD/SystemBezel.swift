import AppKit
import NitsyCore
import ObjectiveC

/// The brightness popup macOS itself draws, through the private OSD.framework `OSDManager` (the same call
/// MonitorControl uses). `make()` returns nil when this macOS does not provide it.
@MainActor
final class SystemBezel: BrightnessPopup {
    private typealias SharedManager = @convention(c) (AnyClass, Selector) -> Unmanaged<AnyObject>?
    private typealias ShowImage = @convention(c) (AnyObject, Selector, Int64, UInt32, UInt32, UInt32, UInt32, UInt32, Bool) -> Void

    /// OSDGraphicBacklight.
    private static let brightnessImage: Int64 = 1
    /// OSDPriorityDefault.
    private static let priority: UInt32 = 0x1F4
    private static let selector = NSSelectorFromString("showImage:onDisplayID:priority:msecUntilFade:filledChiclets:totalChiclets:locked:")

    private let manager: AnyObject
    private let showImage: ShowImage

    static func make() -> SystemBezel? {
        guard dlopen("/System/Library/PrivateFrameworks/OSD.framework/OSD", RTLD_LAZY) != nil,
              let managerClass = NSClassFromString("OSDManager"),
              let sharedMethod = class_getClassMethod(managerClass, NSSelectorFromString("sharedManager")) else {
            DiagnosticsLog.shared.add("osd: OSD.framework unavailable; Classic falls back to Nitsy's bezel")
            return nil
        }
        let shared = unsafeBitCast(method_getImplementation(sharedMethod), to: SharedManager.self)
        guard let manager = shared(managerClass, NSSelectorFromString("sharedManager"))?.takeUnretainedValue(),
              let method = class_getInstanceMethod(object_getClass(manager), selector),
              method_getNumberOfArguments(method) == 9 else {
            DiagnosticsLog.shared.add("osd: OSDManager.showImage signature not found; Classic falls back to Nitsy's bezel")
            return nil
        }
        return SystemBezel(manager: manager, showImage: unsafeBitCast(method_getImplementation(method), to: ShowImage.self))
    }

    private init(manager: AnyObject, showImage: ShowImage) {
        self.manager = manager
        self.showImage = showImage
    }

    func show(_ fraction: Double, on displayID: CGDirectDisplayID, fine: Bool) {
        // The system bezel showed Option+Shift quarter steps by counting four times as many chiclets.
        let total = UInt32(Brightness.barCount * (fine ? Brightness.fineStepDivisor : 1))
        let filled = UInt32((Brightness.clamp(fraction) * Double(total)).rounded())
        showImage(manager, Self.selector, Self.brightnessImage, displayID, Self.priority, 1000, filled, total, false)
    }

    /// The system hides its own bezel.
    func dismiss() {}
}
