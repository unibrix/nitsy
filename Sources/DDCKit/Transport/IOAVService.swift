import Foundation
import IOKit

/// The private IOKit functions that reach a monitor's I2C bus through the Apple Silicon display pipe, the same calls
/// MonitorControl and m1ddc use. IOKit exports them without a public header, so they are looked up by
/// name: on a macOS without them `shared` is nil and DDC is off, instead of the app failing to launch.
struct IOAVService {
    typealias Create = @convention(c) (CFAllocator?, io_service_t) -> Unmanaged<CFTypeRef>?
    typealias CopyEDID = @convention(c) (CFTypeRef, UnsafeMutablePointer<Unmanaged<CFData>?>) -> IOReturn
    typealias ReadI2C = @convention(c) (CFTypeRef, UInt32, UInt32, UnsafeMutableRawPointer, UInt32) -> IOReturn
    typealias WriteI2C = @convention(c) (CFTypeRef, UInt32, UInt32, UnsafeRawPointer, UInt32) -> IOReturn

    /// The functions, or nil when this macOS lacks any of them.
    static let shared = IOAVService()

    /// `(allocator, service) -> IOAVServiceRef`, for a `DCPAVServiceProxy` registry entry.
    let create: Create
    let copyEDID: CopyEDID
    /// `(service, chipAddress, offset, buffer, size)`
    let readI2C: ReadI2C
    /// `(service, chipAddress, dataAddress, buffer, size)`
    let writeI2C: WriteI2C

    private init?() {
        let iokit = "/System/Library/Frameworks/IOKit.framework/IOKit"
        guard let create: Create = systemFunction("IOAVServiceCreateWithService", in: iokit),
              let copyEDID: CopyEDID = systemFunction("IOAVServiceCopyEDID", in: iokit),
              let readI2C: ReadI2C = systemFunction("IOAVServiceReadI2C", in: iokit),
              let writeI2C: WriteI2C = systemFunction("IOAVServiceWriteI2C", in: iokit) else { return nil }
        self.create = create
        self.copyEDID = copyEDID
        self.readI2C = readI2C
        self.writeI2C = writeI2C
    }
}

/// A C function exported by a system framework, found by name; nil when this macOS lacks the framework or the function.
func systemFunction<Function>(_ name: String, in framework: String) -> Function? {
    guard let handle = dlopen(framework, RTLD_LAZY), let symbol = dlsym(handle, name) else { return nil }
    return unsafeBitCast(symbol, to: Function.self)
}
