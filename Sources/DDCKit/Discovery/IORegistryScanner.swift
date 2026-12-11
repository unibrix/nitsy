import Foundation
import IOKit

/// A display pipe's framebuffer node (`IOMobileFramebufferShim`, `AppleCLCD2` on older systems).
public struct FramebufferNode: Sendable {
    public let entryID: UInt64
    public let name: String
    public let path: String
    /// Pipe name from the parent node, e.g. "dispext0" or "disp0".
    public let pipe: String?
    public let edidUUID: String?
    public let productName: String?
    public let manufacturerID: String?
    public let productID: Int?
    public let serialNumber: Int?
    public let alphanumericSerial: String?
    /// "DP -> DP", "DP -> HDMI", …
    public let transport: String?
}

/// A `DCPAVServiceProxy` node: the I2C/AUX endpoint of one display pipe.
public struct AVServiceNode: @unchecked Sendable {
    public let entryID: UInt64
    public let path: String
    /// "External" or "Embedded".
    public let location: String?
    /// Parent node name, e.g. "dispext0:dcpav-service-epic:0".
    public let parentName: String?
    /// Pipe name from the parent, e.g. "dispext0".
    public let pipe: String?
    /// The framebuffer of the same pipe.
    public let framebuffer: FramebufferNode?
    /// IOAVServiceRef, created for external nodes only.
    public let service: AnyObject?

    public var isExternal: Bool { location == "External" }
}

/// Walks the IOService plane once and collects framebuffers and DCPAVServiceProxy nodes, pairing each proxy with the
/// framebuffer of the same display pipe (by pipe name, falling back to the last framebuffer seen, as MonitorControl does).
public enum IORegistryScanner {
    public struct Snapshot: @unchecked Sendable {
        public let framebuffers: [FramebufferNode]
        public let services: [AVServiceNode]
    }

    public static func scan() -> Snapshot {
        let root = IORegistryGetRootEntry(kIOMainPortDefault)
        defer { IOObjectRelease(root) }
        var iterator = io_iterator_t()
        guard IORegistryEntryCreateIterator(root, kIOServicePlane, IOOptionBits(kIORegistryIterateRecursively), &iterator) == KERN_SUCCESS else {
            return Snapshot(framebuffers: [], services: [])
        }
        defer { IOObjectRelease(iterator) }

        var framebuffers: [FramebufferNode] = []
        var services: [AVServiceNode] = []
        let avService = IOAVService.shared

        while true {
            let entry = IOIteratorNext(iterator)
            if entry == 0 { break }
            defer { IOObjectRelease(entry) }
            let name = registryName(entry)

            if name.contains("IOMobileFramebufferShim") || name.contains("AppleCLCD2") {
                framebuffers.append(framebufferNode(entry, name: name))
            } else if name.contains("DCPAVServiceProxy") && !name.contains("UserClient") {
                let parent = parentName(entry)
                let pipe = parent.map(pipeName)
                let location = stringProperty(entry, "Location")
                let framebuffer = framebuffers.last(where: { $0.pipe != nil && $0.pipe == pipe }) ?? framebuffers.last
                var service: AnyObject?
                if location == "External", let avService {
                    service = avService.create(kCFAllocatorDefault, entry)?.takeRetainedValue()
                }
                services.append(AVServiceNode(entryID: entryID(entry), path: registryPath(entry), location: location,
                                              parentName: parent, pipe: pipe, framebuffer: framebuffer, service: service))
            }
        }
        return Snapshot(framebuffers: framebuffers, services: services)
    }

    // MARK: - IORegistry helpers

    static func framebufferNode(_ entry: io_registry_entry_t, name: String) -> FramebufferNode {
        let attributes = property(entry, "DisplayAttributes") as? [String: Any]
        let product = attributes?["ProductAttributes"] as? [String: Any]
        let transport = property(entry, "Transport") as? [String: Any]
        var transportText: String?
        if let up = transport?["Upstream"] as? String, let down = transport?["Downstream"] as? String {
            transportText = "\(up) -> \(down)"
        }
        return FramebufferNode(
            entryID: entryID(entry),
            name: name,
            path: registryPath(entry),
            pipe: parentName(entry).map(pipeName),
            edidUUID: stringProperty(entry, "EDID UUID"),
            productName: product?["ProductName"] as? String,
            manufacturerID: product?["ManufacturerID"] as? String,
            productID: (product?["ProductID"] as? NSNumber)?.intValue,
            serialNumber: (product?["SerialNumber"] as? NSNumber)?.intValue,
            alphanumericSerial: product?["AlphanumericSerialNumber"] as? String,
            transport: transportText
        )
    }

    /// "dispext0:dcpav-service-epic:0" -> "dispext0"; "dispext0@4000000" -> "dispext0".
    static func pipeName(_ nodeName: String) -> String {
        let beforeAt = nodeName.split(separator: "@", maxSplits: 1).first.map(String.init) ?? nodeName
        return beforeAt.split(separator: ":", maxSplits: 1).first.map(String.init) ?? beforeAt
    }

    static func registryName(_ entry: io_registry_entry_t) -> String {
        var buffer = [CChar](repeating: 0, count: 128)
        guard IORegistryEntryGetName(entry, &buffer) == KERN_SUCCESS else { return "" }
        return string(buffer)
    }

    static func registryPath(_ entry: io_registry_entry_t) -> String {
        var buffer = [CChar](repeating: 0, count: 512)
        guard IORegistryEntryGetPath(entry, kIOServicePlane, &buffer) == KERN_SUCCESS else { return "" }
        return string(buffer)
    }

    /// The text before the NUL in a C string buffer.
    static func string(_ buffer: [CChar]) -> String {
        String(decoding: buffer.prefix { $0 != 0 }.map { UInt8(bitPattern: $0) }, as: UTF8.self)
    }

    static func entryID(_ entry: io_registry_entry_t) -> UInt64 {
        var id: UInt64 = 0
        IORegistryEntryGetRegistryEntryID(entry, &id)
        return id
    }

    static func parentName(_ entry: io_registry_entry_t) -> String? {
        var parent: io_registry_entry_t = 0
        guard IORegistryEntryGetParentEntry(entry, kIOServicePlane, &parent) == KERN_SUCCESS, parent != 0 else { return nil }
        defer { IOObjectRelease(parent) }
        let name = registryName(parent)
        return name.isEmpty ? nil : name
    }

    static func property(_ entry: io_registry_entry_t, _ key: String) -> Any? {
        IORegistryEntryCreateCFProperty(entry, key as CFString, kCFAllocatorDefault, 0)?.takeRetainedValue()
    }

    static func stringProperty(_ entry: io_registry_entry_t, _ key: String) -> String? {
        property(entry, key) as? String
    }
}
