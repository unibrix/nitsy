import Foundation
import os

/// Synchronous, paced DDC/CI access to one display. Not thread-safe: callers serialize access
/// (`DDCDisplay` runs every call on its own serial queue). Calls block for tens of milliseconds.
public final class DDCChannel {
    public private(set) var transport: I2CTransport
    public var profile: PacingProfile
    /// The request checksum style the monitor answered last; tried first next time.
    public private(set) var workingRequestChecksum: MCCS.RequestChecksum?
    /// The last bytes read from the monitor, for diagnostics.
    public private(set) var lastRawReply: [UInt8] = []

    private let log = Logger(subsystem: "app.nitsy", category: "ddc")

    public init(transport: I2CTransport, profile: PacingProfile = .default) {
        self.transport = transport
        self.profile = profile
    }

    /// Swaps in a fresh transport after the display was re-paired.
    public func replaceTransport(_ transport: I2CTransport) {
        self.transport = transport
    }

    /// Get VCP Feature with retries; tries both request checksum styles until one works.
    public func read(_ code: UInt8 = VCP.brightness) throws -> VCPReply {
        var lastError = DDCError.reply(.allZero)
        for attempt in 0 ... max(0, profile.retries) {
            if attempt > 0 { pause(profile.retryBackoffMs << (attempt - 1)) }
            for (index, style) in requestStyles().enumerated() {
                if index > 0 { pause(profile.writeSleepMs) }
                do {
                    // Send the request writeCycles times: a monitor whose DDC engine dozes drops the first message
                    // that wakes it (measured on an AOC Q24G2: one request after idle -> null reply, two -> answer).
                    let request = MCCS.getVCPFrame(code: code, checksum: style)
                    for cycle in 0 ..< max(1, profile.writeCycles) {
                        if cycle > 0 { pause(profile.writeSleepMs) }
                        try transport.write(chip: MCCS.displayAddress, dataAddress: MCCS.hostAddress, bytes: request)
                    }
                    pause(profile.readDelayMs)
                    let raw = try transport.read(chip: MCCS.displayAddress, offset: MCCS.hostAddress, count: MCCS.getVCPReplyLength)
                    lastRawReply = raw
                    let reply = try VCPReply.parse(raw, expecting: code, verifyChecksum: !profile.ignoreReplyChecksum)
                    if workingRequestChecksum != style {
                        log.info("\(self.transport.label, privacy: .public): Get VCP answers with \(style.rawValue, privacy: .public) request checksum")
                    }
                    workingRequestChecksum = style
                    return reply
                } catch let error as DDCError {
                    lastError = error
                    if error.isServiceGone { throw error }
                } catch let error as VCPReplyError {
                    lastError = .reply(error)
                    if case .unsupported = error { throw lastError }
                }
            }
        }
        log.error("\(self.transport.label, privacy: .public): read 0x\(String(code, radix: 16), privacy: .public) failed: \(lastError.description, privacy: .public)")
        throw lastError
    }

    /// Set VCP Feature with repeated writes and retries. Does not read back.
    public func write(_ code: UInt8 = VCP.brightness, value: UInt16) throws {
        let frame = MCCS.setVCPFrame(code: code, value: value)
        var lastError = DDCError.noService
        for attempt in 0 ... max(0, profile.retries) {
            if attempt > 0 { pause(profile.retryBackoffMs << (attempt - 1)) }
            do {
                for cycle in 0 ..< max(1, profile.writeCycles) {
                    if cycle > 0 { pause(profile.writeSleepMs) }
                    try transport.write(chip: MCCS.displayAddress, dataAddress: MCCS.hostAddress, bytes: frame)
                }
                return
            } catch let error as DDCError {
                lastError = error
                if error.isServiceGone { throw error }
            }
        }
        log.error("\(self.transport.label, privacy: .public): write 0x\(String(code, radix: 16), privacy: .public)=\(value) failed: \(lastError.description, privacy: .public)")
        throw lastError
    }

    /// Writes, waits, reads back; one corrective write if the monitor reports a different value.
    /// A difference of 1 is accepted (some monitors round). Returns the monitor's final answer.
    @discardableResult
    public func writeVerified(_ code: UInt8 = VCP.brightness, value: UInt16) throws -> VCPReply {
        try write(code, value: value)
        pause(profile.readDelayMs)
        var reply = try read(code)
        if reply.current.difference(to: value) > 1 {
            try write(code, value: value)
            pause(profile.readDelayMs)
            reply = try read(code)
            if reply.current.difference(to: value) > 1 {
                throw DDCError.verifyMismatch(expected: value, got: reply.current)
            }
        }
        return reply
    }

    func requestStyles() -> [MCCS.RequestChecksum] {
        if let fixed = profile.requestChecksum { return [fixed] }
        let first = workingRequestChecksum ?? .standard
        return [first, first == .standard ? .legacy : .standard]
    }

    func pause(_ milliseconds: Int) {
        if milliseconds > 0 { usleep(useconds_t(milliseconds) * 1000) }
    }
}

extension UInt16 {
    /// How far apart two VCP values are, unsigned (Strideable's `distance(to:)` is signed); a difference of 1 is within
    /// a monitor's rounding.
    func difference(to other: UInt16) -> UInt16 { self > other ? self - other : other - self }
}
