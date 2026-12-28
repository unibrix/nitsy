import CoreGraphics
import Foundation

/// One display Nitsy drives, as the UI sees it: a DDC monitor, or a device OpenDisplay shows the Mac's screen on.
struct DisplayModel: Identifiable, Equatable {
    /// What sets the display's backlight.
    enum Kind: Equatable {
        /// A monitor, over DDC/CI.
        case ddc
        /// An iPad or iPhone, through the OpenDisplay app (OpenDisplayClient).
        case openDisplay(deviceID: String)
    }

    enum Status: Equatable {
        case reading
        case ok
        case error(String)
        case unresponsive
    }

    let key: String
    var id: String { key }
    var name: String
    /// `kCGNullDirectDisplay` for an OpenDisplay device that has no display of its own right now (mirror mode, or
    /// its display is being rebuilt): it keeps its slider, and the keys cannot be over it.
    var displayID: CGDirectDisplayID
    var isMain: Bool
    /// 0…1, nil until the first successful read.
    var percent: Double?
    var maximum: UInt16
    var status: Status
    var enabled: Bool
    var kind = Kind.ddc

    var isDDC: Bool { kind == .ddc }

    /// The key an OpenDisplay device's row and settings go by.
    static func openDisplayKey(_ deviceID: String) -> String { "opendisplay:\(deviceID)" }
}
