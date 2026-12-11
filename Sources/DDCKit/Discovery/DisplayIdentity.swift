import Foundation

/// Who a monitor is, independent of port, dock and CGDirectDisplayID. Used as the persistence key.
public struct DisplayIdentity: Hashable, Codable, Sendable, CustomStringConvertible {
    public var vendor: UInt16
    public var product: UInt16
    public var serial: UInt32
    public var serialString: String?
    public var name: String?

    public init(vendor: UInt16, product: UInt16, serial: UInt32, serialString: String? = nil, name: String? = nil) {
        self.vendor = vendor
        self.product = product
        self.serial = serial
        self.serialString = serialString
        self.name = name
    }

    public init(edid: EDID) {
        self.init(vendor: edid.vendorNumber, product: edid.productCode, serial: edid.serialNumber,
                  serialString: edid.serialString, name: edid.monitorName)
    }

    public var manufacturerID: String { EDID.pnpID(vendor) }

    /// Stable key, e.g. `AOC-B205-SAMPLE0000030`.
    public var key: String {
        let serialPart = serialString.map { $0.replacingOccurrences(of: " ", with: "") } ?? String(format: "%08X", serial)
        return "\(manufacturerID)-\(String(format: "%04X", product))-\(serialPart)"
    }

    public var displayName: String { name ?? "\(manufacturerID) \(String(format: "%04X", product))" }

    public var description: String { "\(displayName) [\(key)]" }
}
