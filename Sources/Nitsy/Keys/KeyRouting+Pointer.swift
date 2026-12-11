import CoreGraphics
import NitsyCore

extension KeyRoutingSnapshot {
    /// The displays a press drives with the pointer at `pointer` (global coordinates); empty means the key stays macOS's.
    func targets(pointer: CGPoint?) -> [CGDirectDisplayID] {
        targets(pointerDisplay: pointer.flatMap(KeyRouting.display(at:)), mainDisplay: CGMainDisplayID())
    }
}

extension KeyRouting {
    /// The display under a point in global coordinates, if any.
    static func display(at point: CGPoint) -> CGDirectDisplayID? {
        var display = CGDirectDisplayID(0)
        var count: UInt32 = 0
        guard CGGetDisplaysWithPoint(point, 1, &display, &count) == .success, count > 0 else { return nil }
        return display
    }
}
