import Foundation

/// Automatic brightness: each monitor follows an input between 0 and 1 (the built-in display's brightness, or
/// daylight) through its own curve, learned from the user's manual changes.
public enum AutoBrightness {
    /// A monitor's levels across the input, learned from the user: each manual change is a point (this input, this
    /// level). Between points the curve is straight; beyond the outermost ones it keeps its shape, the level at input
    /// 0 being `ratio` × the level at input 1. So two monitors whose percentages mean different brightness each learn
    /// their own mapping, and every correction makes it more exact where it was made, without moving the rest.
    public struct Curve: Codable, Equatable, Sendable {
        public struct Point: Codable, Equatable, Sendable {
            public var weight: Double
            public var level: Double

            public init(weight: Double, level: Double) {
                self.weight = weight
                self.level = level
            }
        }

        /// Oldest first.
        public private(set) var points: [Point]
        public let ratio: Double

        /// A correction replaces the points this close to it (the same moment, as far as brightness goes).
        public static let mergeDistance = 0.08
        public static let maximumPoints = 10

        /// The curve through a monitor's current level, so turning automatic brightness on changes nothing by itself.
        public init(level: Double, at weight: Double, ratio: Double) {
            points = [Point(weight: Brightness.clamp(weight), level: Brightness.clamp(level))]
            self.ratio = min(max(ratio, 0.05), 1)
        }

        public func level(at weight: Double) -> Double {
            let w = Brightness.clamp(weight)
            let sorted = points.sorted { $0.weight < $1.weight }
            guard let first = sorted.first, let last = sorted.last else { return 0 }
            if w <= first.weight { return scaled(first, to: w) }
            if w >= last.weight { return scaled(last, to: w) }
            for (a, b) in zip(sorted, sorted.dropFirst()) where w <= b.weight {
                let span = b.weight - a.weight
                return span > 0 ? a.level + (b.level - a.level) * (w - a.weight) / span : b.level
            }
            return last.level
        }

        /// The user chose `level` at `weight`. It replaces older points close to it and any older point it
        /// contradicts (dimmer at a brighter input, or brighter at a dimmer one): the newest choice wins, and the
        /// curve never runs backwards.
        public mutating func learn(level: Double, at weight: Double) {
            let point = Point(weight: Brightness.clamp(weight), level: Brightness.clamp(level))
            points.removeAll { abs($0.weight - point.weight) < Self.mergeDistance }
            points.removeAll {
                ($0.weight < point.weight && $0.level > point.level) || ($0.weight > point.weight && $0.level < point.level)
            }
            points.append(point)
            if points.count > Self.maximumPoints { points.removeFirst(points.count - Self.maximumPoints) }
        }

        /// Beyond the outermost points: the point's level, scaled along the curve's shape.
        private func scaled(_ point: Point, to weight: Double) -> Double {
            func shape(_ w: Double) -> Double { ratio + (1 - ratio) * w }
            return Brightness.clamp(point.level * shape(weight) / shape(point.weight))
        }
    }

    /// The shape of a new curve following another display: at its lowest, a fifth of its highest.
    public static let syncRatio = 0.2
    /// Following the sun: at night, 40% as bright as by day.
    public static let sunRatio = 0.4
}

/// Where the sun is, for automatic brightness by daylight. Low-precision formulas (the Astronomical Almanac's), good to
/// a fraction of a degree, which is plenty for dimming a monitor at dusk.
public enum SunPosition {
    /// The sun's height above the horizon, in degrees, seen from `latitude`/`longitude` (degrees, east positive).
    public static func elevation(latitude: Double, longitude: Double, at date: Date) -> Double {
        let days = date.timeIntervalSince1970 / 86_400 + 2_440_587.5 - 2_451_545.0   // since J2000.0
        let meanLongitude = 280.460 + 0.985_647_4 * days
        let anomaly = radians(357.528 + 0.985_600_3 * days)
        let eclipticLongitude = radians(meanLongitude + 1.915 * sin(anomaly) + 0.020 * sin(2 * anomaly))
        let obliquity = radians(23.439 - 0.000_000_4 * days)
        let rightAscension = atan2(cos(obliquity) * sin(eclipticLongitude), cos(eclipticLongitude))
        let declination = asin(sin(obliquity) * sin(eclipticLongitude))
        let siderealHours = 18.697_374_558 + 24.065_709_824_419_08 * days
        let hourAngle = radians(siderealHours * 15 + longitude) - rightAscension
        let lat = radians(latitude)
        let sine = sin(lat) * sin(declination) + cos(lat) * cos(declination) * cos(hourAngle)
        return degrees(asin(min(max(sine, -1), 1)))
    }

    /// Daylight from 0 (night) to 1 (day) for a sun `elevation` in degrees: 0 from civil dusk (the sun 6° below the
    /// horizon), 1 once it is 10° up, a smooth step in between. Monitors dim across sunset and brighten across sunrise.
    public static func daylight(elevation: Double) -> Double {
        let t = min(max((elevation + 6) / 16, 0), 1)
        return t * t * (3 - 2 * t)
    }

    /// The coordinates the time zone database gives a zone (its main city), from a `zone.tab` table:
    /// "PL\t+5215+02100\tEurope/Warsaw". Close enough for sunrise and sunset, and needs no location access.
    public static func coordinate(forTimeZone identifier: String, zoneTable: String)
        -> (latitude: Double, longitude: Double)? {
        for line in zoneTable.split(separator: "\n") where !line.hasPrefix("#") {
            let fields = line.split(separator: "\t")
            guard fields.count >= 3, fields[2] == identifier else { continue }
            return parse(String(fields[1]))
        }
        return nil
    }

    /// "+5215+02100" or "+353916+1394441": ±DDMM[SS] then ±DDDMM[SS].
    static func parse(_ text: String) -> (latitude: Double, longitude: Double)? {
        guard let split = text.dropFirst().firstIndex(where: { $0 == "+" || $0 == "-" }) else { return nil }
        guard let latitude = angle(String(text[..<split]), degreeDigits: 2),
              let longitude = angle(String(text[split...]), degreeDigits: 3) else { return nil }
        return (latitude, longitude)
    }

    private static func angle(_ text: String, degreeDigits: Int) -> Double? {
        guard let sign = text.first, sign == "+" || sign == "-" else { return nil }
        let digits = Array(text.dropFirst())
        guard digits.count == degreeDigits + 2 || digits.count == degreeDigits + 4,
              digits.allSatisfy(\.isNumber) else { return nil }
        func number(_ range: Range<Int>) -> Double { Double(String(digits[range]))! }
        var value = number(0 ..< degreeDigits) + number(degreeDigits ..< degreeDigits + 2) / 60
        if digits.count == degreeDigits + 4 { value += number(degreeDigits + 2 ..< degreeDigits + 4) / 3600 }
        return sign == "-" ? -value : value
    }

    private static func radians(_ degrees: Double) -> Double { degrees * .pi / 180 }
    private static func degrees(_ radians: Double) -> Double { radians * 180 / .pi }
}
