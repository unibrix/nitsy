import CoreGraphics
import Foundation

/// One DDC display as the UI sees it.
struct DisplayModel: Identifiable, Equatable {
    enum Status: Equatable {
        case reading
        case ok
        case error(String)
        case unresponsive
    }

    let key: String
    var id: String { key }
    var name: String
    var displayID: CGDirectDisplayID
    var isMain: Bool
    /// 0…1, nil until the first successful read.
    var percent: Double?
    var maximum: UInt16
    var status: Status
    var enabled: Bool
}
