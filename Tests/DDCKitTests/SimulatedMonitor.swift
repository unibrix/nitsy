@testable import DDCKit
import Foundation

/// An I2CTransport that behaves like a DDC/CI monitor, including the AOC Q24G2's dozing engine:
/// after a reply has been read (or at start) the first message is dropped because it only wakes the engine.
/// Its state is touched on the display's queue and read by the tests once that queue is idle.
final class SimulatedMonitor: I2CTransport, @unchecked Sendable {
    let label = "simulated"
    var value: UInt16
    let maximum: UInt16
    var dozes: Bool
    var failWritesWith: IOReturn?
    private var asleep = true
    private var pendingReply: [UInt8]?
    private var stale: [UInt8] = Array(repeating: 0, count: 11)
    private(set) var writes = 0
    private(set) var reads = 0
    private(set) var appliedValues: [UInt16] = []

    init(value: UInt16 = 25, maximum: UInt16 = 100, dozes: Bool = true) {
        self.value = value
        self.maximum = maximum
        self.dozes = dozes
    }

    func write(chip: UInt8, dataAddress: UInt8, bytes: [UInt8]) throws {
        writes += 1
        if let code = failWritesWith { throw DDCError.io(.write, code) }
        if dozes && asleep { asleep = false; return }
        guard bytes.count >= 4 else { return }
        if bytes[0] == 0x84, bytes[1] == MCCS.Opcode.setVCP, bytes.count == 6,
           MCCS.checksum(seed: MCCS.destinationByte ^ dataAddress, Array(bytes[0 ..< 5])) == bytes[5], bytes[2] == VCP.brightness {
            value = min(UInt16(bytes[3]) << 8 | UInt16(bytes[4]), maximum)
            appliedValues.append(value)
        } else if bytes[0] == 0x82, bytes[1] == MCCS.Opcode.getVCP {
            pendingReply = SimulatedMonitor.reply(code: bytes[2], current: value, maximum: maximum)
        }
    }

    func read(chip: UInt8, offset: UInt8, count: Int) throws -> [UInt8] {
        reads += 1
        defer { if dozes { asleep = true } }
        if let reply = pendingReply {
            pendingReply = nil
            stale = reply
            return Array((reply + Array(repeating: 0, count: max(0, count - reply.count))).prefix(count))
        }
        var null = stale
        null[0] = 0x6E; null[1] = 0x80; null[2] = 0xBE
        return Array(null.prefix(count))
    }

    static func reply(code: UInt8, current: UInt16, maximum: UInt16, result: UInt8 = 0) -> [UInt8] {
        let body: [UInt8] = [0x88, 0x02, result, code, 0x00,
                             UInt8(maximum >> 8), UInt8(maximum & 0xFF), UInt8(current >> 8), UInt8(current & 0xFF)]
        return [0x6E] + body + [MCCS.checksum(seed: MCCS.replySeed ^ 0x6E, body)]
    }
}

extension PacingProfile {
    /// No sleeps: unit tests run against the simulator in microseconds.
    static var instant: PacingProfile {
        var profile = PacingProfile()
        profile.writeSleepMs = 0
        profile.readDelayMs = 0
        profile.retryBackoffMs = 0
        profile.coalesceIntervalMs = 0
        return profile
    }
}
