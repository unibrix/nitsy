@testable import NitsyCore
import XCTest

final class OpenDisplayControlTests: XCTestCase {
    /// Lines as OpenDisplay Dev sent them with two iPads connected.
    private let welcome = #"{"op":"welcome","v":1,"app":"OpenDisplay","version":"0.0.0"}"#
    private let state = #"{"op":"state","displays":[{"id":"2D525AD7","name":"iPad mini","kind":"iPad","displayID":252,"mode":"extend","brightness":0.0500,"keysHeldBy":null},{"id":"258C1673","name":"iPad","kind":"iPad","displayID":251,"mode":"extend","brightness":1.0000,"keysHeldBy":null}]}"#

    func testParsesWelcome() {
        XCTAssertEqual(OpenDisplayControl.parse(welcome), .welcome(version: 1))
    }

    func testParsesTheDeviceList() {
        XCTAssertEqual(OpenDisplayControl.parse(state), .state([
            OpenDisplayDevice(id: "2D525AD7", name: "iPad mini", displayID: 252, brightness: 0.05),
            OpenDisplayDevice(id: "258C1673", name: "iPad", displayID: 251, brightness: 1),
        ]))
        XCTAssertEqual(OpenDisplayControl.parse(#"{"op":"state","displays":[]}"#), .state([]))
    }

    func testADeviceWithoutADisplayOrBacklightControlKeepsNilThere() {
        let mirrored = #"{"op":"state","displays":[{"id":"A","name":"iPad","displayID":null,"mode":"mirror","brightness":0.3}]}"#
        XCTAssertEqual(OpenDisplayControl.parse(mirrored), .state([OpenDisplayDevice(id: "A", name: "iPad", displayID: nil, brightness: 0.3)]))
        let oldApp = #"{"op":"state","displays":[{"id":"B","name":"iPad","displayID":7,"brightness":null}]}"#
        XCTAssertEqual(OpenDisplayControl.parse(oldApp), .state([OpenDisplayDevice(id: "B", name: "iPad", displayID: 7, brightness: nil)]))
    }

    func testValuesOfTheWrongKindAreNotNumbers() {
        let line = #"{"op":"state","displays":[{"id":"A","name":7,"displayID":true,"brightness":false},{"name":"no id"},{"id":"C","brightness":3}]}"#
        XCTAssertEqual(OpenDisplayControl.parse(line), .state([
            OpenDisplayDevice(id: "A", name: "A", displayID: nil, brightness: nil),
            OpenDisplayDevice(id: "C", name: "C", displayID: nil, brightness: 1),
        ]))
    }

    func testIgnoresWhatItDoesNotKnow() {
        XCTAssertNil(OpenDisplayControl.parse(#"{"op":"later","x":1}"#))
        XCTAssertNil(OpenDisplayControl.parse(#"{"displays":[]}"#))
        XCTAssertNil(OpenDisplayControl.parse("not json"))
        XCTAssertNil(OpenDisplayControl.parse(#"["op"]"#))
        XCTAssertNil(OpenDisplayControl.parse(#"{"op":"welcome","v":"1"}"#))
    }

    func testWritesHelloAndSet() {
        XCTAssertEqual(OpenDisplayControl.hello(client: "Nitsy"), "{\"op\":\"hello\",\"v\":1,\"client\":\"Nitsy\"}\n")
        XCTAssertEqual(OpenDisplayControl.set(id: "2D525AD7", level: 0.4), "{\"op\":\"set\",\"id\":\"2D525AD7\",\"level\":0.4000}\n")
        XCTAssertEqual(OpenDisplayControl.set(id: "a\"b", level: 7), "{\"op\":\"set\",\"id\":\"a\\\"b\",\"level\":1.0000}\n")
    }

    func testLineBufferCutsLinesAcrossReads() {
        var buffer = OpenDisplayLineBuffer()
        XCTAssertEqual(buffer.append(Data("{\"op\":\"wel".utf8)), [])
        XCTAssertEqual(buffer.append(Data("come\"}\n{\"op\":\"state\"}\n{".utf8)), ["{\"op\":\"welcome\"}", "{\"op\":\"state\"}"])
        XCTAssertEqual(buffer.append(Data("}\n".utf8)), ["{}"])
    }

    func testLineBufferGivesUpOnALineWithoutEnd() {
        var buffer = OpenDisplayLineBuffer()
        XCTAssertNil(buffer.append(Data(repeating: 0x20, count: OpenDisplayLineBuffer.limit + 1)))
    }
}
