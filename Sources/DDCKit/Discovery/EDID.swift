import Foundation

/// The parts of an EDID base block Nitsy uses to identify a monitor.
public struct EDID: Equatable, Sendable {
    public let bytes: [UInt8]
    /// Packed PNP manufacturer ID (big-endian), the value `CGDisplayVendorNumber` returns.
    public let vendorNumber: UInt16
    /// Three-letter PNP ID, e.g. "AOC".
    public let manufacturerID: String
    /// Product code, the value `CGDisplayModelNumber` returns.
    public let productCode: UInt16
    /// 32-bit serial, the value `CGDisplaySerialNumber` returns (0 when the vendor did not set one).
    public let serialNumber: UInt32
    public let weekOfManufacture: UInt8
    public let yearOfManufacture: Int
    /// Display descriptor 0xFC.
    public let monitorName: String?
    /// Display descriptor 0xFF.
    public let serialString: String?

    public static let header: [UInt8] = [0x00, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0x00]

    public init?(bytes: [UInt8]) {
        guard bytes.count >= 128, Array(bytes[0 ..< 8]) == EDID.header else { return nil }
        self.bytes = bytes
        vendorNumber = UInt16(bytes[8]) << 8 | UInt16(bytes[9])
        manufacturerID = EDID.pnpID(vendorNumber)
        productCode = UInt16(bytes[10]) | UInt16(bytes[11]) << 8
        serialNumber = UInt32(bytes[12]) | UInt32(bytes[13]) << 8 | UInt32(bytes[14]) << 16 | UInt32(bytes[15]) << 24
        weekOfManufacture = bytes[16]
        yearOfManufacture = Int(bytes[17]) + 1990

        var name: String?
        var serial: String?
        for offset in stride(from: 54, through: 108, by: 18) where bytes[offset] == 0 && bytes[offset + 1] == 0 && bytes[offset + 2] == 0 {
            let text = EDID.descriptorText(Array(bytes[(offset + 5) ..< (offset + 18)]))
            switch bytes[offset + 3] {
            case 0xFC: name = text
            case 0xFF: serial = text
            default: break
            }
        }
        monitorName = name
        serialString = serial
    }

    /// Unpacks a PNP manufacturer ID: three 5-bit letters, 1 = "A".
    public static func pnpID(_ value: UInt16) -> String {
        let codes: [UInt16] = [(value >> 10) & 0x1F, (value >> 5) & 0x1F, value & 0x1F]
        return String(codes.map { code -> Character in
            (1 ... 26).contains(code) ? Character(UnicodeScalar(UInt8(code) + 64)) : "?"
        })
    }

    static func descriptorText(_ raw: [UInt8]) -> String? {
        let cut = raw.prefix { $0 != 0x0A && $0 != 0x00 }
        let text = String(decoding: cut, as: UTF8.self).trimmingCharacters(in: .whitespaces)
        return text.isEmpty ? nil : text
    }
}
