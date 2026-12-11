import Foundation
import IOKit

/// Raw I2C access to one display. `AVServiceTransport` is the real one; tests use a fake. A transport is handed to
/// the display's own queue and used there, so it must be safe to pass between threads.
public protocol I2CTransport: AnyObject, Sendable {
    var label: String { get }
    func write(chip: UInt8, dataAddress: UInt8, bytes: [UInt8]) throws
    func read(chip: UInt8, offset: UInt8, count: Int) throws -> [UInt8]
}

/// I2C through the private `IOAVService` API of the Apple Silicon display pipe.
/// Immutable: the service reference is the only state, and IOKit takes calls on it from any thread.
public final class AVServiceTransport: I2CTransport, @unchecked Sendable {
    public let label: String
    private let service: AnyObject

    /// `service` is an IOAVServiceRef from `IOAVService.create`.
    public init(service: AnyObject, label: String) {
        self.service = service
        self.label = label
    }

    public func write(chip: UInt8, dataAddress: UInt8, bytes: [UInt8]) throws {
        guard let api = IOAVService.shared else { throw DDCError.privateAPIUnavailable }
        let result = bytes.withUnsafeBytes { raw in
            api.writeI2C(service, UInt32(chip), UInt32(dataAddress), raw.baseAddress!, UInt32(raw.count))
        }
        guard result == kIOReturnSuccess else { throw DDCError.io(.write, result) }
    }

    public func read(chip: UInt8, offset: UInt8, count: Int) throws -> [UInt8] {
        guard let api = IOAVService.shared else { throw DDCError.privateAPIUnavailable }
        var buffer = [UInt8](repeating: 0, count: count)
        let result = buffer.withUnsafeMutableBytes { raw in
            api.readI2C(service, UInt32(chip), UInt32(offset), raw.baseAddress!, UInt32(raw.count))
        }
        guard result == kIOReturnSuccess else { throw DDCError.io(.read, result) }
        return buffer
    }

    /// The monitor's EDID as the display pipe sees it.
    public func copyEDID() -> [UInt8]? {
        guard let api = IOAVService.shared else { return nil }
        var data: Unmanaged<CFData>?
        guard api.copyEDID(service, &data) == kIOReturnSuccess, let edid = data?.takeRetainedValue() else { return nil }
        return [UInt8](edid as Data)
    }
}

public enum DDCError: Error, Equatable, Sendable, CustomStringConvertible {
    public enum Operation: String, Sendable { case write, read }

    case privateAPIUnavailable
    case noService
    case io(Operation, IOReturn)
    case reply(VCPReplyError)
    case verifyMismatch(expected: UInt16, got: UInt16)

    /// The display pipe went away (unplug, sleep, re-enumeration): re-pair before retrying.
    public var isServiceGone: Bool {
        if case .io(_, let code) = self { return Self.serviceGoneCodes.contains(code) }
        return false
    }

    private static let serviceGoneCodes: Set<IOReturn> = [
        kIOReturnNoDevice, kIOReturnNotAttached, kIOReturnOffline, kIOReturnNotFound, kIOReturnNotReady,
    ]

    public var description: String {
        switch self {
        case .privateAPIUnavailable: return "this macOS does not provide the IOAVService I2C functions"
        case .noService: return "no I2C service is paired with this display"
        case .io(let operation, let code):
            let text = mach_error_string(code).map { String(cString: $0) } ?? "unknown error"
            return "I2C \(operation.rawValue) failed: \(text) (0x\(String(UInt32(bitPattern: code), radix: 16)))"
        case .reply(let error): return "bad reply: \(error)"
        case .verifyMismatch(let expected, let got): return "the monitor reports \(got) after writing \(expected)"
        }
    }
}
