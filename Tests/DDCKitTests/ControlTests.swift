@testable import DDCKit
import XCTest

final class DDCChannelTests: XCTestCase {
    func testReadAnswersOnDozingMonitorBecauseRequestsAreRepeated() throws {
        let monitor = SimulatedMonitor(value: 25, dozes: true)
        let channel = DDCChannel(transport: monitor, profile: .instant)
        let reply = try channel.read()
        XCTAssertEqual(reply.current, 25)
        XCTAssertEqual(channel.workingRequestChecksum, .standard)
    }

    func testSingleSendFailsOnDozingMonitor() {
        var profile = PacingProfile.instant
        profile.writeCycles = 1
        profile.retries = 0
        profile.requestChecksum = .standard
        let channel = DDCChannel(transport: SimulatedMonitor(dozes: true), profile: profile)
        XCTAssertThrowsError(try channel.read()) { XCTAssertEqual($0 as? DDCError, .reply(.nullMessage)) }
    }

    func testWriteVerifiedUpdatesMonitor() throws {
        let monitor = SimulatedMonitor(value: 25, dozes: true)
        let reply = try DDCChannel(transport: monitor, profile: .instant).writeVerified(value: 60)
        XCTAssertEqual(reply.current, 60)
        XCTAssertEqual(monitor.value, 60)
    }

    func testWriteErrorsAreRetriedThenSurfaced() {
        let monitor = SimulatedMonitor()
        monitor.failWritesWith = 0x2BC // kIOReturnError
        var profile = PacingProfile.instant
        profile.retries = 2
        XCTAssertThrowsError(try DDCChannel(transport: monitor, profile: profile).write(value: 40))
        XCTAssertEqual(monitor.writes, 3)
    }
}

final class DDCDisplayTests: XCTestCase {
    func testBurstIsCoalescedAndEndsOnLastValue() {
        let monitor = SimulatedMonitor(value: 25, dozes: true)
        let display = DDCDisplay(key: "test", displayID: 1, transport: monitor, profile: .instant)
        for i in 0 ..< 200 { display.setValue(UInt16(20 + i % 10)) }
        display.setValue(42)
        display.waitUntilIdle()
        XCTAssertEqual(monitor.value, 42)
        XCTAssertEqual(display.state.current, 42)
        XCTAssertLessThan(monitor.appliedValues.count, 200)
    }

    func testFailuresMarkDisplayUnresponsiveAndReportServiceLoss() {
        let monitor = SimulatedMonitor()
        monitor.failWritesWith = 0x2BC
        var profile = PacingProfile.instant
        profile.retries = 0
        let display = DDCDisplay(key: "test", displayID: 1, transport: monitor, profile: profile)
        let lost = expectation(description: "service lost reported")
        display.onServiceLost = { lost.fulfill() }
        for value in [10, 20, 30] as [UInt16] {
            display.setValue(value)
            display.waitUntilIdle()
        }
        wait(for: [lost], timeout: 1)
        XCTAssertTrue(display.isUnresponsive)
    }

    func testReplaceTransportClearsFailures() {
        let broken = SimulatedMonitor()
        broken.failWritesWith = 0x2BC
        var profile = PacingProfile.instant
        profile.retries = 0
        let display = DDCDisplay(key: "test", displayID: 1, transport: broken, profile: profile)
        display.setValue(10)
        display.waitUntilIdle()
        XCTAssertEqual(display.state.consecutiveFailures, 1)

        let healthy = SimulatedMonitor(value: 10)
        display.replaceTransport(healthy, displayID: 2)
        display.setValue(70)
        display.waitUntilIdle()
        XCTAssertEqual(healthy.value, 70)
        XCTAssertEqual(display.state.consecutiveFailures, 0)
        XCTAssertEqual(display.displayID, 2)
    }
}
