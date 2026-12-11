import Foundation

/// VESA MCCS (Monitor Control Command Set) over DDC/CI, shaped for IOAVServiceWriteI2C / IOAVServiceReadI2C.
///
/// On the wire a host-to-display message is:
///
///     0x6E (display 0x37 << 1) · 0x51 (host source) · 0x80|length · payload… · checksum
///
/// `IOAVServiceWriteI2C(service, 0x37, 0x51, buffer, n)` sends the first two bytes itself, so every frame built
/// here starts at the length byte. The checksum is still the XOR of every byte on the wire, 0x6E and 0x51 included.
public enum MCCS {
    /// 7-bit I2C address of the DDC/CI endpoint in the monitor.
    public static let displayAddress: UInt8 = 0x37
    /// Host source address. IOAVService takes it as the "data address" (write) and "offset" (read) argument.
    public static let hostAddress: UInt8 = 0x51
    /// Destination byte on the wire, `0x37 << 1`.
    public static let destinationByte: UInt8 = 0x6E
    /// Replies are checksummed against the virtual host address 0x50.
    public static let replySeed: UInt8 = 0x50
    /// A Get VCP reply is 11 bytes: `6E 88 02 result code type maxHi maxLo curHi curLo checksum`.
    public static let getVCPReplyLength = 11

    public enum Opcode {
        public static let getVCP: UInt8 = 0x01
        public static let getVCPReply: UInt8 = 0x02
        public static let setVCP: UInt8 = 0x03
    }

    /// How the checksum of a Get VCP *request* is seeded.
    /// `standard` follows the DDC/CI spec (0x6E ^ 0x51);
    /// `legacy` seeds with 0x6E only, as m1ddc and MonitorControl do. Most monitors accept both.
    public enum RequestChecksum: String, Codable, CaseIterable, Sendable {
        case standard
        case legacy
    }

    public static func checksum(seed: UInt8, _ bytes: [UInt8]) -> UInt8 {
        bytes.reduce(seed, ^)
    }

    /// Set VCP Feature: `84 03 code valueHi valueLo checksum`.
    public static func setVCPFrame(code: UInt8, value: UInt16) -> [UInt8] {
        let body: [UInt8] = [0x84, Opcode.setVCP, code, UInt8(truncatingIfNeeded: value >> 8), UInt8(truncatingIfNeeded: value)]
        return body + [checksum(seed: destinationByte ^ hostAddress, body)]
    }

    /// Get VCP Feature request: `82 01 code checksum`.
    public static func getVCPFrame(code: UInt8, checksum style: RequestChecksum = .standard) -> [UInt8] {
        let body: [UInt8] = [0x82, Opcode.getVCP, code]
        let seed: UInt8 = style == .standard ? destinationByte ^ hostAddress : destinationByte
        return body + [checksum(seed: seed, body)]
    }
}

/// VCP feature codes Nitsy uses.
public enum VCP {
    public static let brightness: UInt8 = 0x10
}

/// A parsed Get VCP Feature reply.
public struct VCPReply: Equatable, Sendable, CustomStringConvertible {
    public let code: UInt8
    /// 0x00 set parameter, 0x01 momentary.
    public let type: UInt8
    public let maximum: UInt16
    public let current: UInt16
    /// False when the reply checksum did not match and the caller asked to ignore that.
    public let checksumValid: Bool

    public init(code: UInt8, type: UInt8, maximum: UInt16, current: UInt16, checksumValid: Bool) {
        self.code = code
        self.type = type
        self.maximum = maximum
        self.current = current
        self.checksumValid = checksumValid
    }

    public var description: String {
        String(format: "VCP 0x%02X = %d / %d", code, current, maximum) + (checksumValid ? "" : " (checksum ignored)")
    }

    /// Parses the bytes read after a Get VCP request.
    /// Expected `6E 88 02 result code type maxHi maxLo curHi curLo checksum`; the variant without the leading
    /// source byte (`88 02 …`) is accepted too.
    public static func parse(_ raw: [UInt8], expecting code: UInt8, verifyChecksum: Bool = true) throws -> VCPReply {
        guard raw.contains(where: { $0 != 0 }) else { throw VCPReplyError.allZero }
        // A null message (`6E 80 BE`, length 0) means the monitor rejected or could not answer the request;
        // the rest of the buffer is stale data from an earlier reply and must not be parsed.
        if raw.count >= 2 && (raw[0] == 0x80 || (raw[0] == MCCS.destinationByte && raw[1] == 0x80)) {
            throw VCPReplyError.nullMessage
        }
        guard let start = (0 ..< min(3, raw.count)).first(where: {
            $0 + 1 < raw.count && raw[$0] == 0x88 && raw[$0 + 1] == MCCS.Opcode.getVCPReply
        }) else { throw VCPReplyError.notAReply }
        guard raw.count >= start + 9 else { throw VCPReplyError.tooShort(raw.count) }

        // body = 88 02 result code type maxHi maxLo curHi curLo
        let body = Array(raw[start ..< start + 9])
        let result = body[2]
        let replyCode = body[3]
        guard replyCode == code else { throw VCPReplyError.wrongCode(expected: code, got: replyCode) }
        guard result == 0 else { throw VCPReplyError.unsupported(code) }

        var valid = false
        if raw.count > start + 9 {
            let source = start > 0 ? raw[start - 1] : MCCS.destinationByte
            let expected = MCCS.checksum(seed: MCCS.replySeed ^ source, body)
            valid = expected == raw[start + 9]
            if verifyChecksum && !valid { throw VCPReplyError.badChecksum(expected: expected, got: raw[start + 9]) }
        } else if verifyChecksum {
            throw VCPReplyError.tooShort(raw.count)
        }
        return VCPReply(
            code: code,
            type: body[4],
            maximum: UInt16(body[5]) << 8 | UInt16(body[6]),
            current: UInt16(body[7]) << 8 | UInt16(body[8]),
            checksumValid: valid
        )
    }
}

public enum VCPReplyError: Error, Equatable, Sendable, CustomStringConvertible {
    case allZero
    case nullMessage
    case notAReply
    case tooShort(Int)
    case wrongCode(expected: UInt8, got: UInt8)
    case unsupported(UInt8)
    case badChecksum(expected: UInt8, got: UInt8)

    public var description: String {
        switch self {
        case .allZero: return "the monitor returned only zeros"
        case .nullMessage: return "the monitor answered with a DDC null message (request rejected, bad checksum or busy)"
        case .notAReply: return "the bytes are not a Get VCP reply"
        case .tooShort(let n): return "the reply is too short (\(n) bytes)"
        case .wrongCode(let e, let g): return String(format: "reply for VCP 0x%02X, expected 0x%02X", g, e)
        case .unsupported(let c): return String(format: "the monitor does not support VCP 0x%02X", c)
        case .badChecksum(let e, let g): return String(format: "reply checksum 0x%02X, expected 0x%02X", g, e)
        }
    }
}

public extension Collection where Element == UInt8 {
    /// `"84 03 10 00 32 9A"`
    var hexString: String { map { String(format: "%02X", $0) }.joined(separator: " ") }
}
