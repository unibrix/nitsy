import CoreGraphics
import Foundation

/// A display macOS reports as online, with what CoreGraphics and CoreDisplay know about it.
public struct OnlineDisplay: Sendable, Identifiable {
    public let id: CGDirectDisplayID
    public let isBuiltin: Bool
    public let isMain: Bool
    public let mirrorsDisplay: CGDirectDisplayID?
    public let vendor: UInt32
    public let model: UInt32
    public let serial: UInt32
    public let bounds: CGRect
    /// CoreDisplay's IORegistry path of the display's framebuffer.
    public let ioDisplayLocation: String?
    public let productName: String?

    /// Apple's display vendor number (CGDisplayVendorNumber), shared by the built-in panel and Apple's monitors.
    public static let appleVendor: UInt32 = 0x610

    /// The built-in panel or an Apple monitor (Studio Display, Pro Display XDR): macOS controls its brightness itself.
    public var isApple: Bool { isBuiltin || vendor == Self.appleVendor }

    public static func current() -> [OnlineDisplay] {
        var count: UInt32 = 0
        guard CGGetOnlineDisplayList(0, nil, &count) == .success, count > 0 else { return [] }
        var ids = [CGDirectDisplayID](repeating: 0, count: Int(count))
        guard CGGetOnlineDisplayList(count, &ids, &count) == .success else { return [] }
        return ids.prefix(Int(count)).map { id in
            let info = coreDisplayInfo(id)
            let names = info?["DisplayProductName"] as? [String: String]
            let mirror = CGDisplayMirrorsDisplay(id)
            return OnlineDisplay(
                id: id,
                isBuiltin: CGDisplayIsBuiltin(id) != 0,
                isMain: CGDisplayIsMain(id) != 0,
                mirrorsDisplay: mirror == kCGNullDirectDisplay ? nil : mirror,
                vendor: CGDisplayVendorNumber(id),
                model: CGDisplayModelNumber(id),
                serial: CGDisplaySerialNumber(id),
                bounds: CGDisplayBounds(id),
                ioDisplayLocation: info?["IODisplayLocation"] as? String,
                productName: names?["en_US"] ?? names?.values.sorted().first
            )
        }
    }

    /// CoreDisplay's description of a display (IODisplayLocation, vendor, product, serial, names), from a function
    /// CoreDisplay exports without a public header; nil on a macOS without it.
    static func coreDisplayInfo(_ id: CGDirectDisplayID) -> [String: Any]? {
        guard let createInfo = createInfoDictionary, let info = createInfo(id)?.takeRetainedValue() else { return nil }
        return (info as NSDictionary) as? [String: Any]
    }

    private typealias CreateInfoDictionary = @convention(c) (CGDirectDisplayID) -> Unmanaged<CFDictionary>?
    private static let createInfoDictionary: CreateInfoDictionary? = systemFunction(
        "CoreDisplay_DisplayCreateInfoDictionary", in: "/System/Library/Frameworks/CoreDisplay.framework/CoreDisplay")
}

/// An online display, the I2C service paired with it (if any) and its identity.
public struct PairedDisplay: @unchecked Sendable, Identifiable {
    public let display: OnlineDisplay
    public let node: AVServiceNode?
    public let edid: EDID?
    public let identity: DisplayIdentity
    /// Pairing confidence: 10 framebuffer path, 3 vendor+product, 2 serial, 1 name; 0 = single-candidate fallback.
    public let score: Int

    public var id: CGDirectDisplayID { display.id }
    public var hasService: Bool { node?.service != nil }
    public var name: String {
        identity.name ?? display.productName ?? node?.framebuffer?.productName ?? identity.displayName
    }

    /// A new transport for this display's I2C service, or nil when there is none.
    public func makeTransport() -> AVServiceTransport? {
        guard let service = node?.service else { return nil }
        return AVServiceTransport(service: service, label: node?.pipe ?? "display \(display.id)")
    }
}

public struct DiscoveryResult: @unchecked Sendable {
    public let displays: [PairedDisplay]
    public let snapshot: IORegistryScanner.Snapshot
    public let privateAPIAvailable: Bool

    /// External services no online display was paired with.
    public var unpairedServices: [AVServiceNode] {
        let used = Set(displays.compactMap { $0.node?.entryID })
        return snapshot.services.filter { $0.isExternal && !used.contains($0.entryID) }
    }
}

/// Finds online displays and pairs each external one with its DCPAVServiceProxy.
public enum DisplayDiscovery {
    public static func discover() -> DiscoveryResult {
        let online = OnlineDisplay.current()
        let snapshot = IORegistryScanner.scan()
        let external = snapshot.services.filter { $0.isExternal && $0.service != nil }

        // EDID per service, read once.
        var edids: [UInt64: EDID] = [:]
        for node in external {
            if let service = node.service, let bytes = AVServiceTransport(service: service, label: "").copyEDID(),
               let edid = EDID(bytes: bytes) {
                edids[node.entryID] = edid
            }
        }

        // Score every external display against every external service, assign greedily.
        let candidates = online.filter { !$0.isBuiltin }
        var scored: [(display: OnlineDisplay, node: AVServiceNode, score: Int)] = []
        for display in candidates {
            for node in external {
                scored.append((display, node, score(display: display, node: node, edid: edids[node.entryID])))
            }
        }
        scored.sort { $0.score > $1.score }

        var pairs: [CGDirectDisplayID: (AVServiceNode, Int)] = [:]
        var usedNodes = Set<UInt64>()
        for item in scored where item.score > 0 && pairs[item.display.id] == nil && !usedNodes.contains(item.node.entryID) {
            pairs[item.display.id] = (item.node, item.score)
            usedNodes.insert(item.node.entryID)
        }
        // One external display and one external service left over: pair them (score 0).
        let leftDisplays = candidates.filter { pairs[$0.id] == nil }
        let leftNodes = external.filter { !usedNodes.contains($0.entryID) }
        if leftDisplays.count == 1, leftNodes.count == 1 {
            pairs[leftDisplays[0].id] = (leftNodes[0], 0)
        }

        let displays = online.map { display -> PairedDisplay in
            let pair = pairs[display.id]
            let edid = pair.flatMap { edids[$0.0.entryID] }
            let identity = edid.map(DisplayIdentity.init(edid:)) ?? DisplayIdentity(
                vendor: UInt16(truncatingIfNeeded: display.vendor),
                product: UInt16(truncatingIfNeeded: display.model),
                serial: display.serial,
                serialString: pair?.0.framebuffer?.alphanumericSerial,
                name: display.productName ?? pair?.0.framebuffer?.productName
            )
            return PairedDisplay(display: display, node: pair?.0, edid: edid, identity: identity, score: pair?.1 ?? 0)
        }
        return DiscoveryResult(displays: displays, snapshot: snapshot, privateAPIAvailable: IOAVService.shared != nil)
    }

    public static func score(display: OnlineDisplay, node: AVServiceNode, edid: EDID?) -> Int {
        var score = 0
        if let location = display.ioDisplayLocation, let framebuffer = node.framebuffer, framebuffer.path == location {
            score += 10
        }
        if let edid {
            if UInt32(edid.vendorNumber) == display.vendor && UInt32(edid.productCode) == display.model { score += 3 }
            if edid.serialNumber != 0 && edid.serialNumber == display.serial { score += 2 }
        } else if let productID = node.framebuffer?.productID, UInt32(productID) == display.model {
            score += 2
        }
        if let a = node.framebuffer?.productName, let b = display.productName, a.caseInsensitiveCompare(b) == .orderedSame {
            score += 1
        }
        return score
    }
}
