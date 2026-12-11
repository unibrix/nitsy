import CoreGraphics
import DDCKit
import Foundation

// nitsy-cli: developer harness for DDCKit. Not shipped to users.

let usage = """
nitsy-cli \(DDCKit.version): developer harness for Nitsy's DDC library

USAGE
  nitsy-cli list                          online displays and the I2C service paired with each
  nitsy-cli probe                         registry nodes, EDIDs, pairing scores and a test read per display
  nitsy-cli get    [-d N] [--vcp 0x10]    read a VCP feature (default: brightness)
  nitsy-cli set    VALUE [-d N] [--vcp 0x10] [--dry-run] [--no-verify] [--allow-dark]
                                          VALUE is raw (0…max) or a percentage such as 40%
  nitsy-cli frames VALUE                  print the brightness frames without touching the bus
  nitsy-cli stress [-d N] [--count 200]   rapid coalesced writes through DDCDisplay, then restore

  Pacing (all commands): --read-delay MS  --retries N  --style standard|legacy  --write-cycles N  --ignore-checksum

  -d N   display number from `list` (default: the main display, else the first DDC display),
         or part of the display's name
"""

struct Options {
    var command = ""
    var positional: [String] = []
    var display: String?
    var vcp: UInt8 = VCP.brightness
    var dryRun = false
    var verify = true
    var allowDark = false
    var count = 200
    var profile = PacingProfile.default
}

func parse(_ arguments: [String]) -> Options? {
    var options = Options()
    var iterator = arguments.makeIterator()
    guard let command = iterator.next() else { return nil }
    options.command = command
    while let argument = iterator.next() {
        switch argument {
        case "-d", "--display": options.display = iterator.next()
        case "--vcp":
            guard let text = iterator.next(), let value = UInt8(text.hasPrefix("0x") ? String(text.dropFirst(2)) : text, radix: text.hasPrefix("0x") ? 16 : 10) else { return nil }
            options.vcp = value
        case "--dry-run": options.dryRun = true
        case "--no-verify": options.verify = false
        case "--allow-dark": options.allowDark = true
        case "--count":
            guard let text = iterator.next(), let value = Int(text), value > 0 else { return nil }
            options.count = value
        case "--read-delay":
            guard let text = iterator.next(), let value = Int(text), value >= 0 else { return nil }
            options.profile.readDelayMs = value
        case "--retries":
            guard let text = iterator.next(), let value = Int(text), value >= 0 else { return nil }
            options.profile.retries = value
        case "--style":
            guard let text = iterator.next(), let style = MCCS.RequestChecksum(rawValue: text) else { return nil }
            options.profile.requestChecksum = style
        case "--write-cycles":
            guard let text = iterator.next(), let value = Int(text), value >= 1 else { return nil }
            options.profile.writeCycles = value
        case "--ignore-checksum": options.profile.ignoreReplyChecksum = true
        case "-h", "--help": return nil
        default: options.positional.append(argument)
        }
    }
    return options
}

func fail(_ message: String, code: Int32 = 1) -> Never {
    FileHandle.standardError.write((message + "\n").data(using: .utf8)!)
    exit(code)
}

func milliseconds(since start: DispatchTime) -> Int {
    Int((DispatchTime.now().uptimeNanoseconds - start.uptimeNanoseconds) / 1_000_000)
}

func pad(_ text: String, _ width: Int) -> String {
    text.count >= width ? text : text + String(repeating: " ", count: width - text.count)
}

/// Picks a display by number (1-based, as `list` prints) or by name; default main DDC display.
func select(_ result: DiscoveryResult, _ selector: String?) -> PairedDisplay {
    let displays = result.displays
    if let selector {
        if let number = Int(selector), number >= 1, number <= displays.count { return displays[number - 1] }
        if let match = displays.first(where: { $0.name.localizedCaseInsensitiveContains(selector) }) { return match }
        fail("no display matches \"\(selector)\"; run `nitsy-cli list`")
    }
    if let main = displays.first(where: { $0.display.isMain && $0.hasService }) { return main }
    if let first = displays.first(where: { $0.hasService }) { return first }
    fail("no external display with an I2C service was found; run `nitsy-cli probe`")
}

func channel(for display: PairedDisplay, _ options: Options) -> DDCChannel {
    guard let transport = display.makeTransport() else {
        fail("\(display.name) has no I2C service (built-in, Apple display, or not DDC-capable)")
    }
    return DDCChannel(transport: transport, profile: options.profile)
}

// MARK: - Commands

func list() {
    let result = DisplayDiscovery.discover()
    print("\(pad("#", 3))\(pad("ID", 6))\(pad("Main", 6))\(pad("Built-in", 10))\(pad("Name", 14))\(pad("Identity", 26))\(pad("I2C service", 22))Score")
    for (index, paired) in result.displays.enumerated() {
        let d = paired.display
        let service = paired.node.map { "\($0.pipe ?? "?") (\($0.location ?? "?"))" } ?? "none"
        print("\(pad(String(index + 1), 3))\(pad(String(d.id), 6))\(pad(d.isMain ? "yes" : "no", 6))\(pad(d.isBuiltin ? "yes" : "no", 10))\(pad(paired.name, 14))\(pad(paired.identity.key, 26))\(pad(service, 22))\(paired.node == nil ? "-" : String(paired.score))")
    }
    if !result.privateAPIAvailable { print("\nIOAVService functions are not available on this macOS: DDC is disabled.") }
}

func probe() {
    let started = DispatchTime.now()
    let result = DisplayDiscovery.discover()
    print("== Nitsy probe (DDCKit \(DDCKit.version), scan \(milliseconds(since: started)) ms) ==")
    print("IOAVService I2C functions: \(result.privateAPIAvailable ? "available" : "MISSING")")
    print("")

    print("-- Online displays (CoreGraphics + CoreDisplay)")
    for paired in result.displays {
        let d = paired.display
        print(String(format: "display %u  main=%@  builtin=%@  vendor=0x%04X model=0x%04X serial=%u  bounds=%@",
                     d.id, d.isMain ? "yes" : "no", d.isBuiltin ? "yes" : "no", d.vendor, d.model, d.serial,
                     NSStringFromRect(NSRectFromCGRect(d.bounds))))
        print("   name: \(d.productName ?? "-")   IODisplayLocation: \(d.ioDisplayLocation ?? "-")")
    }
    print("")

    print("-- Framebuffers in the IOService plane")
    for fb in result.snapshot.framebuffers {
        print("\(fb.name)  pipe=\(fb.pipe ?? "-")  entry=0x\(String(fb.entryID, radix: 16))")
        print("   path: \(fb.path)")
        if fb.productName != nil || fb.edidUUID != nil {
            print("   product: \(fb.manufacturerID ?? "-") \(fb.productName ?? "-") id=\(fb.productID.map(String.init) ?? "-") serial=\(fb.serialNumber.map(String.init) ?? "-") \(fb.alphanumericSerial ?? "")")
            print("   EDID UUID: \(fb.edidUUID ?? "-")   transport: \(fb.transport ?? "-")")
        }
    }
    print("")

    print("-- DCPAVServiceProxy nodes")
    for node in result.snapshot.services {
        print("location=\(node.location ?? "-")  pipe=\(node.pipe ?? "-")  parent=\(node.parentName ?? "-")  service=\(node.service == nil ? "no" : "yes")")
        print("   path: \(node.path)")
        print("   framebuffer: \(node.framebuffer.map { "\($0.pipe ?? "-") \($0.path)" } ?? "-")")
    }
    if result.snapshot.services.isEmpty { print("(none: no external display pipe is active)") }
    print("")

    print("-- Pairing")
    for paired in result.displays where !paired.display.isBuiltin {
        if let node = paired.node {
            print("display \(paired.id) \(paired.name) <-> \(node.pipe ?? "-")  score \(paired.score)  identity \(paired.identity.key)")
        } else {
            print("display \(paired.id) \(paired.name): no I2C service paired")
        }
        if let edid = paired.edid {
            print("   EDID: \(edid.manufacturerID) product 0x\(String(format: "%04X", edid.productCode)) serial \(edid.serialNumber) \(edid.serialString ?? "") name \(edid.monitorName ?? "-") week \(edid.weekOfManufacture)/\(edid.yearOfManufacture)")
        }
    }
    for node in result.unpairedServices { print("unpaired external service on \(node.pipe ?? "-")") }
    print("")

    print("-- Test reads (Get VCP 0x10, each request checksum style)")
    for paired in result.displays where paired.hasService {
        guard let transport = paired.makeTransport() else { continue }
        for style in MCCS.RequestChecksum.allCases {
            var profile = PacingProfile.default
            profile.requestChecksum = style
            profile.retries = 0
            let ddc = DDCChannel(transport: transport, profile: profile)
            let start = DispatchTime.now()
            do {
                let reply = try ddc.read(VCP.brightness)
                print("\(paired.name) [\(style.rawValue)]: \(reply)  in \(milliseconds(since: start)) ms  raw \(ddc.lastRawReply.hexString)")
            } catch {
                print("\(paired.name) [\(style.rawValue)]: \(error)  after \(milliseconds(since: start)) ms  raw \(ddc.lastRawReply.hexString)")
            }
            usleep(60_000)
        }
    }
}

func get(_ options: Options) {
    let paired = select(DisplayDiscovery.discover(), options.display)
    let ddc = channel(for: paired, options)
    let start = DispatchTime.now()
    do {
        let reply = try ddc.read(options.vcp)
        print("\(paired.name): \(reply)  (\(milliseconds(since: start)) ms, request checksum \(ddc.workingRequestChecksum?.rawValue ?? "-"), raw \(ddc.lastRawReply.hexString))")
    } catch {
        fail("\(paired.name): \(error)  raw \(ddc.lastRawReply.hexString)")
    }
}

func set(_ options: Options) {
    guard let valueText = options.positional.first else { fail(usage, code: 2) }
    let paired = select(DisplayDiscovery.discover(), options.display)
    let ddc = channel(for: paired, options)

    let before: VCPReply
    do { before = try ddc.read(options.vcp) } catch { fail("\(paired.name): cannot read the current value first: \(error)") }
    let maximum = max(Int(before.maximum), 1)

    var target: Int
    if valueText.hasSuffix("%") {
        guard let percent = Double(valueText.dropLast()), (0 ... 100).contains(percent) else { fail("bad percentage \(valueText)", code: 2) }
        target = Int((percent / 100 * Double(maximum)).rounded())
    } else {
        guard let raw = Int(valueText), raw >= 0 else { fail("bad value \(valueText)", code: 2) }
        target = raw
    }
    guard target <= maximum else { fail("\(target) is above the monitor's maximum \(maximum)", code: 2) }
    if options.vcp == VCP.brightness && target * 100 < maximum * 5 && !options.allowDark {
        fail("refusing to set brightness below 5% without --allow-dark", code: 2)
    }

    let frame = MCCS.setVCPFrame(code: options.vcp, value: UInt16(target))
    print("\(paired.name): \(before.current) -> \(target) (max \(maximum))")
    print("frame after 6E 51: \(frame.hexString)")
    if options.dryRun { print("dry run: nothing written"); return }

    let start = DispatchTime.now()
    do {
        if options.verify {
            let after = try ddc.writeVerified(options.vcp, value: UInt16(target))
            print("verified: \(after)  (\(milliseconds(since: start)) ms incl. read-back)")
        } else {
            try ddc.write(options.vcp, value: UInt16(target))
            print("written (\(milliseconds(since: start)) ms, not verified)")
        }
    } catch {
        fail("\(paired.name): \(error)")
    }
}

func frames(_ options: Options) {
    guard let text = options.positional.first, let value = UInt16(text) else { fail(usage, code: 2) }
    print("Set VCP 0x10 = \(value):      6E 51 | \(MCCS.setVCPFrame(code: VCP.brightness, value: value).hexString)")
    print("Get VCP 0x10 (standard):  6E 51 | \(MCCS.getVCPFrame(code: VCP.brightness, checksum: .standard).hexString)")
    print("Get VCP 0x10 (legacy):    6E 51 | \(MCCS.getVCPFrame(code: VCP.brightness, checksum: .legacy).hexString)")
}

// MARK: - Main

guard let options = parse(Array(CommandLine.arguments.dropFirst())) else { print(usage); exit(2) }
switch options.command {
case "list": list()
case "probe": probe()
case "get": get(options)
case "set": set(options)
case "frames": frames(options)
case "stress": stress(options)
default: print(usage); exit(2)
}
