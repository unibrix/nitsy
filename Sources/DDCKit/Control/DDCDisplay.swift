import CoreGraphics
import Foundation
import os

/// One external display under DDC control.
///
/// Every I2C call for the display runs on its own serial queue, so a slow or stuck monitor never blocks the UI or
/// another display. Brightness changes are coalesced: while a write is in flight only the newest requested value
/// is kept, and once the burst ends the final value is verified with one read-back.
public final class DDCDisplay: @unchecked Sendable {
    public struct State: Equatable, Sendable {
        public var current: UInt16?
        public var maximum: UInt16?
        public var lastError: DDCError?
        public var consecutiveFailures = 0
        public var lastSuccess: Date?

        public init() {}
    }

    /// Failures in a row after which the display is treated as unresponsive until it is re-paired.
    public static let unresponsiveThreshold = 3

    /// Identity key (`DisplayIdentity.key`), stable across reconnects.
    public let key: String
    public var displayID: CGDirectDisplayID { lock.withLock { _displayID } }
    public var state: State { lock.withLock { _state } }
    public var isUnresponsive: Bool { state.consecutiveFailures >= Self.unresponsiveThreshold }
    public var profile: PacingProfile { lock.withLock { _profile } }

    /// Called on the display queue after every state change. Hop to the main thread before touching UI.
    public var onStateChange: ((State) -> Void)?
    /// Called on the display queue when the I2C service went away; the owner should re-pair.
    public var onServiceLost: (() -> Void)?

    private let queue: DispatchQueue
    private let channel: DDCChannel
    private let lock = NSLock()
    private let log = Logger(subsystem: "app.nitsy", category: "ddc")
    private var _displayID: CGDirectDisplayID
    private var _state = State()
    private var _profile: PacingProfile
    private var pendingTarget: UInt16?
    private var draining = false

    public init(key: String, displayID: CGDirectDisplayID, transport: I2CTransport, profile: PacingProfile = .default) {
        self.key = key
        _displayID = displayID
        _profile = profile
        channel = DDCChannel(transport: transport, profile: profile)
        queue = DispatchQueue(label: "app.nitsy.ddc.\(key)", qos: .userInitiated)
    }

    // MARK: - Configuration

    /// Swaps in the transport of a freshly paired service (after unplug, sleep or re-enumeration).
    public func replaceTransport(_ transport: I2CTransport, displayID: CGDirectDisplayID) {
        lock.withLock {
            _displayID = displayID
            _state.consecutiveFailures = 0
            _state.lastError = nil
        }
        queue.async { self.channel.replaceTransport(transport) }
    }

    public func updateProfile(_ profile: PacingProfile) {
        lock.withLock { _profile = profile }
        queue.async { self.channel.profile = profile }
    }

    // MARK: - Reading

    /// Reads the current brightness on the display queue.
    public func refresh(_ completion: (@Sendable (Result<VCPReply, DDCError>) -> Void)? = nil) {
        queue.async {
            let result = self.readNow()
            completion?(result)
        }
    }

    public func refresh() async throws -> VCPReply {
        try await withCheckedThrowingContinuation { continuation in
            refresh { continuation.resume(with: $0) }
        }
    }

    // MARK: - Writing

    /// Requests a new raw brightness value. Coalesced: latest wins; verified once the burst ends.
    public func setValue(_ value: UInt16) {
        let start: Bool = lock.withLock {
            pendingTarget = value
            if draining { return false }
            draining = true
            return true
        }
        if start { queue.async { self.drain() } }
    }

    /// Writes a value and waits for the read-back (used for restores). Bypasses coalescing but stays serialized.
    @discardableResult
    public func setValueVerified(_ value: UInt16) async throws -> VCPReply {
        try await withCheckedThrowingContinuation { continuation in
            queue.async {
                do {
                    let reply = try self.channel.writeVerified(VCP.brightness, value: value)
                    self.recordSuccess(reply)
                    continuation.resume(returning: reply)
                } catch let error as DDCError {
                    self.recordFailure(error)
                    continuation.resume(throwing: error)
                } catch {
                    continuation.resume(throwing: error)
                }
            }
        }
    }

    /// Blocks until every queued operation for this display has finished (CLI and tests).
    public func waitUntilIdle() {
        while lock.withLock({ draining }) {
            queue.sync {}
        }
        queue.sync {}
    }

    // MARK: - Queue work

    private func drain() {
        var lastWritten: UInt16?
        while true {
            let target: UInt16? = lock.withLock {
                let next = pendingTarget
                pendingTarget = nil
                return next
            }
            guard let value = target else { break }
            do {
                try channel.write(VCP.brightness, value: value)
                lastWritten = value
                lock.withLock {
                    _state.current = value
                    _state.lastError = nil
                    _state.consecutiveFailures = 0
                    _state.lastSuccess = Date()
                }
                notify()
            } catch let error as DDCError {
                recordFailure(error)
                if error.isServiceGone || isUnresponsive {
                    lock.withLock { pendingTarget = nil }
                    break
                }
            } catch {}
            channel.pause(profile.coalesceIntervalMs)
        }

        // Verify the final value of the burst unless a newer value arrived meanwhile.
        if let value = lastWritten, lock.withLock({ pendingTarget == nil }) {
            verify(value)
        }

        let again: Bool = lock.withLock {
            if pendingTarget != nil { return true }
            draining = false
            return false
        }
        if again { queue.async { self.drain() } }
    }

    private func verify(_ value: UInt16) {
        channel.pause(profile.readDelayMs)
        switch readNow() {
        case .success(let reply) where reply.current.difference(to: value) > 1:
            log.notice("\(self.key, privacy: .public): monitor reports \(reply.current) after writing \(value); rewriting once")
            do {
                try channel.writeVerified(VCP.brightness, value: value)
                lock.withLock { _state.current = value }
                notify()
            } catch let error as DDCError {
                recordFailure(error)
            } catch {}
        default:
            break
        }
    }

    private func readNow() -> Result<VCPReply, DDCError> {
        do {
            let reply = try channel.read(VCP.brightness)
            recordSuccess(reply)
            return .success(reply)
        } catch let error as DDCError {
            recordFailure(error)
            return .failure(error)
        } catch {
            return .failure(.noService)
        }
    }

    private func recordSuccess(_ reply: VCPReply) {
        lock.withLock {
            _state.current = reply.current
            _state.maximum = reply.maximum
            _state.lastError = nil
            _state.consecutiveFailures = 0
            _state.lastSuccess = Date()
        }
        notify()
    }

    private func recordFailure(_ error: DDCError) {
        let failures: Int = lock.withLock {
            _state.lastError = error
            _state.consecutiveFailures += 1
            return _state.consecutiveFailures
        }
        log.error("\(self.key, privacy: .public): \(error.description, privacy: .public) (failure \(failures))")
        notify()
        if error.isServiceGone || failures == Self.unresponsiveThreshold { onServiceLost?() }
    }

    private func notify() {
        onStateChange?(state)
    }
}
