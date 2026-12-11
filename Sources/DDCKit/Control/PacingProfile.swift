import Foundation

/// Timing and retry settings for one display. The defaults follow the values proven by MonitorControl and m1ddc.
public struct PacingProfile: Codable, Equatable, Sendable {
    /// Times each message (Set VCP and Get VCP request) is sent. Must stay >= 2 for monitors whose DDC engine dozes
    /// and drops the first message after idle (MonitorControl and m1ddc repeat messages too).
    public var writeCycles: Int = 2
    /// Pause between repeated writes.
    public var writeSleepMs: Int = 10
    /// Pause between a request and reading the reply, and after a write before verifying it.
    public var readDelayMs: Int = 50
    /// Extra attempts after a failure.
    public var retries: Int = 3
    /// First retry pause; doubles on each further retry.
    public var retryBackoffMs: Int = 20
    /// Minimum spacing of coalesced writes (key repeat, slider drags).
    public var coalesceIntervalMs: Int = 40
    /// Accept replies whose checksum does not match.
    public var ignoreReplyChecksum: Bool = false
    /// Fix the Get VCP request checksum style; nil tries standard first, then legacy, and remembers the one that works.
    public var requestChecksum: MCCS.RequestChecksum?

    public init() {}

    public static let `default` = PacingProfile()
}
