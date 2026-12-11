@testable import DDCKit
import XCTest

final class EDIDTests: XCTestCase {
    /// A synthetic EDID with the AOC Q24G2's identity fields.
    static func aocEDID() -> [UInt8] {
        var bytes = [UInt8](repeating: 0, count: 128)
        bytes[0 ..< 8] = [0x00, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0x00]
        bytes[8] = 0x05; bytes[9] = 0xE3          // "AOC"
        bytes[10] = 0x05; bytes[11] = 0xB2        // product 0xB205, little-endian
        bytes[12] = 30                            // serial 30
        bytes[16] = 18; bytes[17] = 33            // week 18, 2023
        func descriptor(_ offset: Int, tag: UInt8, _ text: String) {
            bytes[offset + 3] = tag
            let payload = Array(text.utf8) + [0x0A] + Array(repeating: 0x20, count: 13)
            bytes[(offset + 5) ..< (offset + 18)] = ArraySlice(payload.prefix(13))
        }
        descriptor(72, tag: 0xFF, "SAMPLE0000030")
        descriptor(90, tag: 0xFC, "Q24G2")
        return bytes
    }

    func testParsesIdentityFields() throws {
        let edid = try XCTUnwrap(EDID(bytes: Self.aocEDID()))
        XCTAssertEqual(edid.manufacturerID, "AOC")
        XCTAssertEqual(edid.vendorNumber, 0x05E3)
        XCTAssertEqual(edid.productCode, 0xB205)
        XCTAssertEqual(edid.serialNumber, 30)
        XCTAssertEqual(edid.yearOfManufacture, 2023)
        XCTAssertEqual(edid.monitorName, "Q24G2")
        XCTAssertEqual(edid.serialString, "SAMPLE0000030")
    }

    func testRejectsBadHeader() {
        var bytes = Self.aocEDID()
        bytes[0] = 0x01
        XCTAssertNil(EDID(bytes: bytes))
        XCTAssertNil(EDID(bytes: Array(bytes.prefix(64))))
    }

    func testIdentityKey() throws {
        let identity = DisplayIdentity(edid: try XCTUnwrap(EDID(bytes: Self.aocEDID())))
        XCTAssertEqual(identity.key, "AOC-B205-SAMPLE0000030")
        XCTAssertEqual(identity.displayName, "Q24G2")
    }

    func testPipeNames() {
        XCTAssertEqual(IORegistryScanner.pipeName("dispext0:dcpav-service-epic:0"), "dispext0")
        XCTAssertEqual(IORegistryScanner.pipeName("dispext0@4000000"), "dispext0")
        XCTAssertEqual(IORegistryScanner.pipeName("disp0"), "disp0")
    }
}

final class PairingTests: XCTestCase {
    let path = "IOService:/AppleARMPE/arm-io@10F00000/AppleH15IO/dispext0@4000000/IOMobileFramebufferShim"

    func display(location: String?) -> OnlineDisplay {
        OnlineDisplay(id: 5, isBuiltin: false, isMain: true, mirrorsDisplay: nil, vendor: 0x05E3, model: 0xB205, serial: 30,
                      bounds: .zero, ioDisplayLocation: location, productName: "Q24G2")
    }

    func node() -> AVServiceNode {
        let framebuffer = FramebufferNode(entryID: 1, name: "IOMobileFramebufferShim", path: path, pipe: "dispext0",
                                          edidUUID: nil, productName: "Q24G2", manufacturerID: "AOC", productID: 0xB205,
                                          serialNumber: 30, alphanumericSerial: "SAMPLE0000030", transport: "DP -> DP")
        return AVServiceNode(entryID: 2, path: "…/DCPAVServiceProxy", location: "External",
                             parentName: "dispext0:dcpav-service-epic:0", pipe: "dispext0", framebuffer: framebuffer, service: nil)
    }

    func testFullMatchScoresSixteen() throws {
        let edid = try XCTUnwrap(EDID(bytes: EDIDTests.aocEDID()))
        XCTAssertEqual(DisplayDiscovery.score(display: display(location: path), node: node(), edid: edid), 16)
    }

    func testWithoutLocationStillMatchesByIdentity() throws {
        let edid = try XCTUnwrap(EDID(bytes: EDIDTests.aocEDID()))
        XCTAssertEqual(DisplayDiscovery.score(display: display(location: nil), node: node(), edid: edid), 6)
    }
}
