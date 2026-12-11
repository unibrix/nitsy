import Foundation
import NitsyCore
import XCTest

final class AutoBrightnessTests: XCTestCase {
    typealias Curve = AutoBrightness.Curve

    func testNewCurvePassesThroughTheCurrentLevelAndKeepsItsShape() {
        let curve = Curve(level: 0.25, at: 1, ratio: AutoBrightness.sunRatio)
        XCTAssertEqual(curve.level(at: 1), 0.25, accuracy: 0.0001)
        XCTAssertEqual(curve.level(at: 0), 0.10, accuracy: 0.0001)
        let dusk = Curve(level: 0.4, at: 0.3, ratio: AutoBrightness.sunRatio)
        XCTAssertEqual(dusk.level(at: 0.3), 0.4, accuracy: 0.0001)
        XCTAssertLessThan(dusk.level(at: 0), dusk.level(at: 1))
    }

    func testEveryCorrectionIsKeptAndHitExactly() {
        var curve = Curve(level: 0.30, at: 0.60, ratio: AutoBrightness.syncRatio)
        curve.learn(level: 0.12, at: 0.20)
        curve.learn(level: 0.70, at: 0.95)
        XCTAssertEqual(curve.points.count, 3)
        XCTAssertEqual(curve.level(at: 0.20), 0.12, accuracy: 0.0001)
        XCTAssertEqual(curve.level(at: 0.60), 0.30, accuracy: 0.0001)
        XCTAssertEqual(curve.level(at: 0.95), 0.70, accuracy: 0.0001)
        XCTAssertEqual(curve.level(at: 0.40), 0.21, accuracy: 0.0001)   // straight between neighbours
    }

    func testACorrectionReplacesOnesCloseToIt() {
        var curve = Curve(level: 0.30, at: 0.60, ratio: AutoBrightness.syncRatio)
        curve.learn(level: 0.33, at: 0.62)
        XCTAssertEqual(curve.points, [Curve.Point(weight: 0.62, level: 0.33)])
    }

    func testTheNewestCorrectionWinsOverOnesItContradicts() {
        var curve = Curve(level: 0.30, at: 0.60, ratio: AutoBrightness.syncRatio)
        curve.learn(level: 0.12, at: 0.20)
        curve.learn(level: 0.08, at: 0.40)   // dimmer than 12% at a brighter input: 20%→12% goes
        XCTAssertFalse(curve.points.contains { $0.weight == 0.20 })
        XCTAssertEqual(curve.level(at: 0.40), 0.08, accuracy: 0.0001)
        var previous = -1.0
        for step in 0 ... 20 {
            let level = curve.level(at: Double(step) / 20)
            XCTAssertGreaterThanOrEqual(level, previous - 0.0001)
            previous = level
        }
    }

    func testPointsAreCapped() {
        var curve = Curve(level: 0.1, at: 0, ratio: AutoBrightness.sunRatio)
        // 12 corrections, each brighter and further than the merge distance from the last.
        for step in 1 ... 11 { curve.learn(level: 0.1 + Double(step) * 0.05, at: Double(step) * 0.09) }
        XCTAssertEqual(curve.points.count, Curve.maximumPoints)
    }

    func testDaylightRampsBetweenDuskAndDay() {
        XCTAssertEqual(SunPosition.daylight(elevation: -10), 0)
        XCTAssertEqual(SunPosition.daylight(elevation: -6), 0)
        XCTAssertEqual(SunPosition.daylight(elevation: 2), 0.5, accuracy: 0.0001)
        XCTAssertEqual(SunPosition.daylight(elevation: 10), 1)
        XCTAssertEqual(SunPosition.daylight(elevation: 40), 1)
    }

    func testSunriseAndSunsetInWarsaw() {
        // 3 November 2026, Warsaw (52.25 N, 21.00 E): sunrise 06:37 and sunset 16:07 local time (UTC+1).
        func elevation(utcHour: Double) -> Double {
            let date = Date(timeIntervalSince1970: 1_793_664_000 + utcHour * 3600)   // 2026-11-03 00:00 UTC
            return SunPosition.elevation(latitude: 52.25, longitude: 21.0, at: date)
        }
        XCTAssertLessThan(elevation(utcHour: 5.5), -0.833)       // 06:30 local, before sunrise
        XCTAssertGreaterThan(elevation(utcHour: 5.75), -0.833)   // 06:45 local, after sunrise
        XCTAssertGreaterThan(elevation(utcHour: 14.95), -0.833)  // 15:57 local, before sunset
        XCTAssertLessThan(elevation(utcHour: 15.25), -0.833)     // 16:15 local, after sunset
        XCTAssertEqual(elevation(utcHour: 10.6), 22.6, accuracy: 0.5)   // around noon
    }

    func testCoordinatesFromTheTimeZoneTable() throws {
        let table = """
        # comment
        PL\t+5215+02100\tEurope/Warsaw
        JP\t+353916+1394441\tAsia/Tokyo
        AR\t-3436-05827\tAmerica/Argentina/Buenos_Aires\tBuenos Aires (BA, CF)
        """
        let warsaw = try XCTUnwrap(SunPosition.coordinate(forTimeZone: "Europe/Warsaw", zoneTable: table))
        XCTAssertEqual(warsaw.latitude, 52.25, accuracy: 0.0001)
        XCTAssertEqual(warsaw.longitude, 21.0, accuracy: 0.0001)
        let tokyo = try XCTUnwrap(SunPosition.coordinate(forTimeZone: "Asia/Tokyo", zoneTable: table))
        XCTAssertEqual(tokyo.latitude, 35 + 39.0 / 60 + 16.0 / 3600, accuracy: 0.0001)
        XCTAssertEqual(tokyo.longitude, 139 + 44.0 / 60 + 41.0 / 3600, accuracy: 0.0001)
        let buenosAires = try XCTUnwrap(SunPosition.coordinate(forTimeZone: "America/Argentina/Buenos_Aires", zoneTable: table))
        XCTAssertEqual(buenosAires.latitude, -(34 + 36.0 / 60), accuracy: 0.0001)
        XCTAssertEqual(buenosAires.longitude, -(58 + 27.0 / 60), accuracy: 0.0001)
        XCTAssertNil(SunPosition.coordinate(forTimeZone: "Mars/Olympus", zoneTable: table))
    }
}
