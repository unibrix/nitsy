import CoreGraphics
import Foundation

/// A device OpenDisplay shows this Mac's screen on (an iPad, an iPhone), as its control interface lists it.
public struct OpenDisplayDevice: Equatable, Sendable {
    /// The device's own id: the same over cable and WiFi and after a rename.
    public let id: String
    public var name: String
    /// The device's virtual display. Nil in mirror mode and while OpenDisplay rebuilds the display (a rotation, say);
    /// it changes during a session, so it is never kept past the next list.
    public var displayID: CGDirectDisplayID?
    /// The backlight level, 0…1. Nil when the device's app cannot set its backlight.
    public var brightness: Double?

    public init(id: String, name: String, displayID: CGDirectDisplayID?, brightness: Double?) {
        self.id = id
        self.name = name
        self.displayID = displayID
        self.brightness = brightness
    }
}

/// The lines of OpenDisplay's local control interface (CONTROL.md in its repository): one JSON object per line over
/// a Unix socket. Nitsy says hello, reads the device list OpenDisplay sends on every change, and sets levels.
/// Unknown lines and fields are ignored on both sides, which is how the interface grows.
public enum OpenDisplayControl {
    /// The interface version Nitsy speaks.
    public static let version = 1

    public enum Line: Equatable, Sendable {
        /// The answer to hello, with the version OpenDisplay speaks.
        case welcome(version: Int)
        /// The whole device list; every one replaces the last.
        case state([OpenDisplayDevice])
    }

    /// A line from OpenDisplay, or nil for one Nitsy has no use for.
    public static func parse(_ line: String) -> Line? {
        guard let object = try? JSONSerialization.jsonObject(with: Data(line.utf8)) as? [String: Any],
              let op = object["op"] as? String else { return nil }
        switch op {
        case "welcome":
            guard let version = integer(object["v"]) else { return nil }
            return .welcome(version: version)
        case "state":
            guard let displays = object["displays"] as? [Any] else { return nil }
            return .state(displays.compactMap(device))
        default:
            return nil
        }
    }

    /// The first line on a connection. `client` is a name for people; OpenDisplay shows it in its log.
    public static func hello(client: String) -> String {
        "{\"op\":\"hello\",\"v\":\(version),\"client\":\(quoted(client))}\n"
    }

    public static func set(id: String, level: Double) -> String {
        "{\"op\":\"set\",\"id\":\(quoted(id)),\"level\":\(String(format: "%.4f", min(max(level, 0), 1)))}\n"
    }

    private static func device(_ value: Any) -> OpenDisplayDevice? {
        guard let entry = value as? [String: Any], let id = entry["id"] as? String, !id.isEmpty else { return nil }
        let displayID = integer(entry["displayID"]).flatMap { $0 > 0 ? CGDirectDisplayID(exactly: $0) : nil }
        let brightness = number(entry["brightness"]).map { min(max($0, 0), 1) }
        return OpenDisplayDevice(id: id, name: entry["name"] as? String ?? id, displayID: displayID, brightness: brightness)
    }

    /// A JSON number. `true` and `false` also arrive as NSNumber, and are not numbers.
    private static func number(_ value: Any?) -> Double? {
        guard let number = value as? NSNumber, CFGetTypeID(number) != CFBooleanGetTypeID() else { return nil }
        let double = number.doubleValue
        return double.isFinite ? double : nil
    }

    private static func integer(_ value: Any?) -> Int? {
        number(value).flatMap { Int(exactly: $0) }
    }

    private static func quoted(_ text: String) -> String {
        let data = (try? JSONSerialization.data(withJSONObject: [text])) ?? Data("[\"\"]".utf8)
        return String(String(decoding: data, as: UTF8.self).dropFirst().dropLast())
    }
}

/// Cuts the bytes arriving on the socket into lines.
public struct OpenDisplayLineBuffer: Sendable {
    /// A device list is a few hundred bytes; a line far past that is not this interface.
    public static let limit = 256 * 1024
    private var pending = Data()

    public init() {}

    /// The complete lines the new bytes finish, or nil when a line outgrew the limit and the connection should close.
    public mutating func append(_ data: Data) -> [String]? {
        pending.append(data)
        var lines: [String] = []
        while let newline = pending.firstIndex(of: 0x0A) {
            lines.append(String(decoding: pending[pending.startIndex ..< newline], as: UTF8.self))
            pending = Data(pending[pending.index(after: newline)...])
        }
        return pending.count > Self.limit ? nil : lines
    }
}
