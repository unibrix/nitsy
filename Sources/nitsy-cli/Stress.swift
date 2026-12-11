import DDCKit
import Foundation

/// Counts the I2C messages that actually reach the transport. The counters are written on the display's queue and
/// read once it is idle.
final class CountingTransport: I2CTransport, @unchecked Sendable {
    let inner: I2CTransport
    private(set) var writes = 0
    private(set) var reads = 0
    var label: String { inner.label }

    init(_ inner: I2CTransport) { self.inner = inner }

    func write(chip: UInt8, dataAddress: UInt8, bytes: [UInt8]) throws {
        writes += 1
        try inner.write(chip: chip, dataAddress: dataAddress, bytes: bytes)
    }

    func read(chip: UInt8, offset: UInt8, count: Int) throws -> [UInt8] {
        reads += 1
        return try inner.read(chip: chip, offset: offset, count: count)
    }
}

/// Fires `count` brightness changes at DDCDisplay as fast as possible (a small wobble around the current value),
/// ending on the original value, then checks the monitor really is back where it started.
func stress(_ options: Options) {
    let paired = select(DisplayDiscovery.discover(), options.display)
    guard let base = paired.makeTransport() else { fail("\(paired.name) has no I2C service") }
    let counting = CountingTransport(base)
    let display = DDCDisplay(key: paired.identity.key, displayID: paired.id, transport: counting, profile: options.profile)

    let original: VCPReply
    do { original = try DDCChannel(transport: base, profile: options.profile).read() } catch { fail("cannot read the current value: \(error)") }
    let low = original.current >= 2 ? original.current - 2 : 0
    let high = min(original.current + 2, original.maximum)
    print("\(paired.name): \(options.count) rapid sets wobbling \(low)…\(high), ending on \(original.current)")

    let start = DispatchTime.now()
    for i in 0 ..< options.count {
        let target: UInt16 = i == options.count - 1 ? original.current : (i % 2 == 0 ? low : high)
        display.setValue(target)
        usleep(2_000) // ~500 requests per second, faster than any key repeat
    }
    display.waitUntilIdle()
    let elapsed = milliseconds(since: start)

    let final: VCPReply
    do { final = try DDCChannel(transport: base, profile: options.profile).read() } catch { fail("final read failed: \(error)") }
    let ok = final.current == original.current
    print("requests: \(options.count)  I2C writes: \(counting.writes)  I2C reads: \(counting.reads)  time: \(elapsed) ms")
    print("final value: \(final.current) (expected \(original.current)) -> \(ok ? "PASS" : "FAIL")")
    if let error = display.state.lastError { print("last error during run: \(error)") }
    exit(ok ? 0 : 1)
}
