@testable import DDCKit
import XCTest

final class MCCSTests: XCTestCase {
    func testSetBrightnessFrameMatchesKnownBytes() {
        XCTAssertEqual(MCCS.setVCPFrame(code: VCP.brightness, value: 50), [0x84, 0x03, 0x10, 0x00, 0x32, 0x9A])
        XCTAssertEqual(MCCS.setVCPFrame(code: VCP.brightness, value: 25), [0x84, 0x03, 0x10, 0x00, 0x19, 0xB1])
        XCTAssertEqual(MCCS.setVCPFrame(code: VCP.brightness, value: 24), [0x84, 0x03, 0x10, 0x00, 0x18, 0xB0])
    }

    func testSetFrameSplitsSixteenBitValues() {
        let frame = MCCS.setVCPFrame(code: VCP.brightness, value: 0x0123)
        XCTAssertEqual(Array(frame[3 ... 4]), [0x01, 0x23])
        XCTAssertEqual(frame[5], MCCS.checksum(seed: 0x6E ^ 0x51, Array(frame[0 ..< 5])))
    }

    func testGetRequestChecksumStyles() {
        XCTAssertEqual(MCCS.getVCPFrame(code: VCP.brightness, checksum: .standard), [0x82, 0x01, 0x10, 0xAC])
        XCTAssertEqual(MCCS.getVCPFrame(code: VCP.brightness, checksum: .legacy), [0x82, 0x01, 0x10, 0xFD])
    }

    func testHexString() {
        XCTAssertEqual([UInt8]([0x6E, 0x80, 0xBE]).hexString, "6E 80 BE")
    }
}

final class VCPReplyTests: XCTestCase {
    /// Captured from an AOC Q24G2 on 2026-11-01.
    let aocReply: [UInt8] = [0x6E, 0x88, 0x02, 0x00, 0x10, 0x00, 0x00, 0x64, 0x00, 0x19, 0xD9]

    func testParsesRealAOCReply() throws {
        let reply = try VCPReply.parse(aocReply, expecting: VCP.brightness)
        XCTAssertEqual(reply.current, 25)
        XCTAssertEqual(reply.maximum, 100)
        XCTAssertTrue(reply.checksumValid)
    }

    func testNullMessageIsRejectedEvenWithStaleTail() {
        let null: [UInt8] = [0x6E, 0x80, 0xBE, 0x00, 0x10, 0x00, 0x00, 0x64, 0x00, 0x19, 0xD9]
        XCTAssertThrowsError(try VCPReply.parse(null, expecting: VCP.brightness)) {
            XCTAssertEqual($0 as? VCPReplyError, .nullMessage)
        }
    }

    func testAllZeroIsRejected() {
        XCTAssertThrowsError(try VCPReply.parse(Array(repeating: 0, count: 11), expecting: VCP.brightness)) {
            XCTAssertEqual($0 as? VCPReplyError, .allZero)
        }
    }

    func testUnsupportedCode() {
        let raw = SimulatedMonitor.reply(code: 0x10, current: 0, maximum: 0, result: 0x01)
        XCTAssertThrowsError(try VCPReply.parse(raw, expecting: 0x10)) {
            XCTAssertEqual($0 as? VCPReplyError, .unsupported(0x10))
        }
    }

    func testWrongCode() {
        let raw = SimulatedMonitor.reply(code: 0x12, current: 50, maximum: 100)
        XCTAssertThrowsError(try VCPReply.parse(raw, expecting: 0x10)) {
            XCTAssertEqual($0 as? VCPReplyError, .wrongCode(expected: 0x10, got: 0x12))
        }
    }

    func testBadChecksumThrowsUnlessIgnored() throws {
        var raw = aocReply
        raw[10] ^= 0xFF
        XCTAssertThrowsError(try VCPReply.parse(raw, expecting: VCP.brightness))
        let lenient = try VCPReply.parse(raw, expecting: VCP.brightness, verifyChecksum: false)
        XCTAssertEqual(lenient.current, 25)
        XCTAssertFalse(lenient.checksumValid)
    }

    func testReplyWithoutSourceByte() throws {
        let reply = try VCPReply.parse(Array(aocReply.dropFirst()) + [0], expecting: VCP.brightness)
        XCTAssertEqual(reply.current, 25)
    }
}
