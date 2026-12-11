@testable import NitsyCore
import XCTest

final class EffectiveModeTests: XCTestCase {
    func testModeFollowsTheNumberOfDisplays() {
        XCTAssertEqual(EffectiveMode.resolve(ddcDisplayCount: 0, choice: .unified), .none)
        XCTAssertEqual(EffectiveMode.resolve(ddcDisplayCount: 1, choice: .unified), .single)
        XCTAssertEqual(EffectiveMode.resolve(ddcDisplayCount: 2, choice: .unified), .unified)
        XCTAssertEqual(EffectiveMode.resolve(ddcDisplayCount: 2, choice: .separate), .separate)
    }
}

final class KeyRoutingTests: XCTestCase {
    private let builtIn: UInt32 = 1
    private let main: UInt32 = 5
    private let second: UInt32 = 6

    func testPointerOnADisplayNitsyDoesNotDriveLeavesTheKeyToMacOS() {
        let targets = KeyRouting.targets(mode: .single, rule: .underPointer, pointerDisplay: builtIn,
                                         mainDisplay: main, ddcDisplays: [main])
        XCTAssertEqual(targets, [])
    }

    func testSingleDisplayTakesEveryPress() {
        XCTAssertEqual(KeyRouting.targets(mode: .single, rule: .underPointer, pointerDisplay: main, mainDisplay: main, ddcDisplays: [main]), [main])
        XCTAssertEqual(KeyRouting.targets(mode: .single, rule: .underPointer, pointerDisplay: nil, mainDisplay: main, ddcDisplays: [main]), [main])
    }

    func testUnifiedDrivesAllDisplays() {
        XCTAssertEqual(KeyRouting.targets(mode: .unified, rule: .underPointer, pointerDisplay: second,
                                          mainDisplay: main, ddcDisplays: [second, main]), [main, second])
    }

    func testSeparateFollowsTheChosenRule() {
        XCTAssertEqual(KeyRouting.targets(mode: .separate, rule: .underPointer, pointerDisplay: second,
                                          mainDisplay: main, ddcDisplays: [main, second]), [second])
        XCTAssertEqual(KeyRouting.targets(mode: .separate, rule: .mainDisplay, pointerDisplay: second,
                                          mainDisplay: main, ddcDisplays: [main, second]), [main])
    }

    func testNoDisplaysNoTargets() {
        XCTAssertEqual(KeyRouting.targets(mode: .none, rule: .underPointer, pointerDisplay: nil, mainDisplay: main, ddcDisplays: []), [])
    }

    func testDisabledSnapshotTakesNothing() {
        let snapshot = KeyRoutingSnapshot(enabled: false, mode: .single, rule: .underPointer, ddcDisplays: [main])
        XCTAssertEqual(snapshot.targets(pointerDisplay: nil, mainDisplay: main), [])
    }
}
