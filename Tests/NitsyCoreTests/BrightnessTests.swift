@testable import NitsyCore
import XCTest

final class BrightnessStepTests: XCTestCase {
    func testNormalStepMovesOneSixteenth() {
        XCTAssertEqual(Brightness.step(from: 0.25, up: true, steps: 16, fine: false), 0.3125, accuracy: 1e-9)
        XCTAssertEqual(Brightness.step(from: 0.25, up: false, steps: 16, fine: false), 0.1875, accuracy: 1e-9)
    }

    func testStepSnapsToTheGridFirst() {
        // 0.30 is 4.8 steps: it snaps to 5, then moves to 6.
        XCTAssertEqual(Brightness.step(from: 0.30, up: true, steps: 16, fine: false), 0.375, accuracy: 1e-9)
    }

    func testStepStopsAtTheEnds() {
        XCTAssertEqual(Brightness.step(from: 0, up: false, steps: 16, fine: false), 0)
        XCTAssertEqual(Brightness.step(from: 1, up: true, steps: 16, fine: false), 1)
    }

    func testFineStepIsAQuarterStep() {
        XCTAssertEqual(Brightness.step(from: 0.25, up: true, steps: 16, fine: true), 0.265625, accuracy: 1e-9)
        XCTAssertEqual(Brightness.step(from: 0.25, up: false, steps: 16, fine: true), 0.234375, accuracy: 1e-9)
    }

    func testNormalStepAfterFineStepsSnapsBackToWholeSteps() {
        let fine = Brightness.step(from: 0.25, up: true, steps: 16, fine: true)
        XCTAssertEqual(Brightness.step(from: fine, up: true, steps: 16, fine: false), 0.3125, accuracy: 1e-9)
    }

    func testFinerStepCountMovesHalfAsFar() {
        XCTAssertEqual(Brightness.step(from: 0.5, up: true, steps: 32, fine: false), 0.53125, accuracy: 1e-9)
    }
}

final class BrightnessConversionTests: XCTestCase {
    func testRawValueRoundsAndClamps() {
        XCTAssertEqual(Brightness.raw(0.25, maximum: 100), 25)
        XCTAssertEqual(Brightness.raw(0.444, maximum: 100), 44)
        XCTAssertEqual(Brightness.raw(1.2, maximum: 100), 100)
        XCTAssertEqual(Brightness.raw(-0.1, maximum: 100), 0)
    }

    func testFractionNeedsAKnownMaximum() {
        XCTAssertEqual(Brightness.fraction(25, maximum: 100), 0.25)
        XCTAssertNil(Brightness.fraction(25, maximum: 0))
    }

    func testPercentText() {
        XCTAssertEqual(Brightness.percentText(0.4375), "44%")
        XCTAssertEqual(Brightness.percentText(nil), "–")
    }
}

final class BarFillTests: XCTestCase {
    func testWholeStepsLightWholeBars() {
        // 0.25 is exactly 4 of 16 bars.
        XCTAssertEqual(Brightness.barFill(0.25, index: 3), 1)
        XCTAssertEqual(Brightness.barFill(0.25, index: 4), 0)
    }

    func testAFineStepLightsAQuarterOfTheNextBar() {
        // One quarter step above 4 bars: 17 quarters of 64.
        let fraction = Brightness.step(from: 0.25, up: true, steps: 16, fine: true)
        XCTAssertEqual(Brightness.barFill(fraction, index: 3), 1)
        XCTAssertEqual(Brightness.barFill(fraction, index: 4), 0.25)
        XCTAssertEqual(Brightness.barFill(fraction, index: 5), 0)
    }

    func testEmptyAndFull() {
        XCTAssertEqual((0 ..< Brightness.barCount).map { Brightness.barFill(0, index: $0) }.reduce(0, +), 0)
        XCTAssertEqual((0 ..< Brightness.barCount).map { Brightness.barFill(1, index: $0) }.reduce(0, +), Double(Brightness.barCount))
    }
}
