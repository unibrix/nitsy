import Foundation
import Network
import NitsyCore

@MainActor
protocol OpenDisplayClientDelegate: AnyObject {
    /// The devices OpenDisplay lists, or one of their levels, changed.
    func openDisplayDevicesDidChange()
}

/// Talks to OpenDisplay (github.com/peetzweg/opendisplay), the app that turns an iPad into a display for this Mac,
/// through its local control interface: a Unix socket in OpenDisplay's Application Support folder. OpenDisplay lists
/// the devices it is showing with their backlight levels, and sets a level when asked, so an iPad can be a row in
/// Nitsy next to the DDC monitors.
///
/// Nitsy never starts OpenDisplay. It looks for the socket at its own start and whenever something changes in the
/// folder the socket lives in: OpenDisplay creates the socket when it starts and removes it when it quits. (A launch
/// notification would not do: OpenDisplay can run as a menu bar app, and those post none.) A socket that is there
/// but does not answer yet is tried again for a few seconds. When the connection closes the devices are gone from
/// the list at once. The release app and its Debug build have a socket each; both are
/// used. Everything here runs on the main queue: the lines are a few hundred bytes, a few times a second at most.
@MainActor
final class OpenDisplayClient {
    private struct Endpoint {
        let bundleID: String
        let socket: String
        let label: String
    }

    private static let endpoints = [
        Endpoint(bundleID: "com.peetzweg.opensidecar.mac", socket: "control.sock", label: "OpenDisplay"),
        Endpoint(bundleID: "com.peetzweg.opensidecar.mac.debug", socket: "control-dev.sock", label: "OpenDisplay Dev"),
    ]
    /// How often a socket that is there is tried, a second apart, before Nitsy waits for the folder to change.
    private static let maxAttempts = 15

    /// One connection. Only ever touched on the main actor.
    @MainActor
    private final class Link {
        let connection: NWConnection
        var buffer = OpenDisplayLineBuffer()
        var welcomed = false
        var devices: [OpenDisplayDevice] = []
        init(connection: NWConnection) { self.connection = connection }
    }

    weak var delegate: OpenDisplayClientDelegate?
    /// The devices of every OpenDisplay that is connected, each once.
    private(set) var devices: [OpenDisplayDevice] = []

    private var links: [String: Link] = [:]
    private var attempts: [String: Int] = [:]
    private var retryPending = Set<String>()
    private var started = false
    private var folderWatch: DispatchSourceFileSystemObject?
    /// The watch is on OpenDisplay's own folder, not on Application Support while that folder does not exist yet.
    private var watchingOwnFolder = false

    private static var folder: URL {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("OpenDisplay", isDirectory: true)
    }

    func start() {
        guard !started else { return }
        started = true
        watchFolder()
        for endpoint in Self.endpoints { connect(endpoint) }
    }

    func stop() {
        guard started else { return }
        started = false
        folderWatch?.cancel()
        folderWatch = nil
        for link in links.values { link.connection.cancel() }
        links.removeAll()
        publish()
    }

    /// Asks OpenDisplay to set a device's backlight; false when no connected OpenDisplay lists the device.
    @discardableResult
    func set(_ deviceID: String, level: Double) -> Bool {
        guard let link = links.values.first(where: { link in link.devices.contains { $0.id == deviceID } }) else { return false }
        send(OpenDisplayControl.set(id: deviceID, level: level), on: link)
        return true
    }

    // MARK: - Connecting

    /// Watches the folder the sockets live in, or the one above it until OpenDisplay has made its own.
    private func watchFolder() {
        folderWatch?.cancel()
        folderWatch = nil
        let own = FileManager.default.fileExists(atPath: Self.folder.path)
        let descriptor = open((own ? Self.folder : Self.folder.deletingLastPathComponent()).path, O_EVTONLY)
        guard descriptor >= 0 else { return }
        let source = DispatchSource.makeFileSystemObjectSource(fileDescriptor: descriptor, eventMask: [.write, .delete, .rename], queue: .main)
        source.setEventHandler { [weak self] in
            MainActor.assumeIsolated { self?.folderChanged() }
        }
        source.setCancelHandler { Darwin.close(descriptor) }
        source.resume()
        folderWatch = source
        watchingOwnFolder = own
    }

    private func folderChanged() {
        guard started else { return }
        // The folder appeared, or was removed and may come back: watch the right one.
        if watchingOwnFolder != FileManager.default.fileExists(atPath: Self.folder.path) { watchFolder() }
        for endpoint in Self.endpoints where links[endpoint.bundleID] == nil {
            attempts[endpoint.bundleID] = 0
            connect(endpoint)
        }
    }

    private func connect(_ endpoint: Endpoint) {
        guard started, links[endpoint.bundleID] == nil else { return }
        let path = Self.folder.appendingPathComponent(endpoint.socket).path
        // No socket, no OpenDisplay; the folder watch says when one appears.
        guard FileManager.default.fileExists(atPath: path) else { return }
        let connection = NWConnection(to: .unix(path: path), using: .tcp)
        let link = Link(connection: connection)
        links[endpoint.bundleID] = link
        connection.stateUpdateHandler = { [weak self, weak link] state in
            MainActor.assumeIsolated {
                guard let self, let link, self.links[endpoint.bundleID] === link else { return }
                switch state {
                case .ready:
                    self.send(OpenDisplayControl.hello(client: "Nitsy"), on: link)
                    self.receive(endpoint, link)
                case .failed, .waiting, .cancelled:
                    // "waiting" is what a socket file nobody listens on gives (left behind by a crash).
                    self.close(endpoint, link, reason: "no answer", retry: true)
                default:
                    break
                }
            }
        }
        connection.start(queue: .main)
    }

    private func receive(_ endpoint: Endpoint, _ link: Link) {
        link.connection.receive(minimumIncompleteLength: 1, maximumLength: 64 * 1024) { [weak self, weak link] data, _, finished, error in
            MainActor.assumeIsolated {
                guard let self, let link, self.links[endpoint.bundleID] === link else { return }
                if let data, !data.isEmpty {
                    guard let lines = link.buffer.append(data) else {
                        self.close(endpoint, link, reason: "a line that is too long", retry: false)
                        return
                    }
                    for line in lines where self.links[endpoint.bundleID] === link {
                        self.handle(line, endpoint, link)
                    }
                }
                guard self.links[endpoint.bundleID] === link else { return }
                if finished || error != nil {
                    self.close(endpoint, link, reason: "closed", retry: true)
                } else {
                    self.receive(endpoint, link)
                }
            }
        }
    }

    private func handle(_ line: String, _ endpoint: Endpoint, _ link: Link) {
        switch OpenDisplayControl.parse(line) {
        case .welcome(let version):
            guard version == OpenDisplayControl.version else {
                close(endpoint, link, reason: "it speaks version \(version), Nitsy \(OpenDisplayControl.version)", retry: false)
                return
            }
            link.welcomed = true
            attempts[endpoint.bundleID] = 0
            DiagnosticsLog.shared.add("opendisplay: connected to \(endpoint.label)")
        case .state(let devices):
            guard link.welcomed, devices != link.devices else { return }
            let before = link.devices.map(\.id)
            link.devices = devices
            if devices.map(\.id) != before {
                DiagnosticsLog.shared.add("opendisplay: \(endpoint.label) lists \(devices.isEmpty ? "no devices" : devices.map(Self.describe).joined(separator: ", "))")
            }
            publish()
        case nil:
            break
        }
    }

    private func close(_ endpoint: Endpoint, _ link: Link, reason: String, retry again: Bool) {
        guard links[endpoint.bundleID] === link else { return }
        links[endpoint.bundleID] = nil
        link.connection.stateUpdateHandler = nil
        link.connection.cancel()
        if link.welcomed { DiagnosticsLog.shared.add("opendisplay: \(endpoint.label) gone (\(reason))") }
        publish()
        if again { retry(endpoint) }
    }

    /// Another try in a second, while the tries last. `connect` gives up at once when the socket is gone.
    private func retry(_ endpoint: Endpoint) {
        let made = attempts[endpoint.bundleID, default: 0]
        guard started, made < Self.maxAttempts, !retryPending.contains(endpoint.bundleID) else { return }
        attempts[endpoint.bundleID] = made + 1
        retryPending.insert(endpoint.bundleID)
        DispatchQueue.main.asyncAfter(deadline: .now() + 1) { [weak self] in
            MainActor.assumeIsolated {
                self?.retryPending.remove(endpoint.bundleID)
                self?.connect(endpoint)
            }
        }
    }

    private func send(_ line: String, on link: Link) {
        link.connection.send(content: Data(line.utf8), completion: .contentProcessed { _ in })
    }

    private func publish() {
        var seen = Set<String>()
        var merged: [OpenDisplayDevice] = []
        for endpoint in Self.endpoints {
            for device in links[endpoint.bundleID]?.devices ?? [] where seen.insert(device.id).inserted {
                merged.append(device)
            }
        }
        guard merged != devices else { return }
        devices = merged
        delegate?.openDisplayDevicesDidChange()
    }

    // MARK: - Diagnostics

    private static func describe(_ device: OpenDisplayDevice) -> String {
        "\(device.name) (display \(device.displayID.map(String.init) ?? "-"), \(device.brightness == nil ? "no backlight control" : "backlight"))"
    }

    var diagnosticLines: [String] {
        let connected = Self.endpoints.filter { links[$0.bundleID]?.welcomed == true }.map(\.label)
        var lines = ["opendisplay: \(connected.isEmpty ? "not connected" : "connected to " + connected.joined(separator: ", "))"]
        for device in devices {
            let level = device.brightness.map { String(format: "%.0f%%", $0 * 100) } ?? "-"
            lines.append("opendisplay: \(device.name) [\(device.id)] display \(device.displayID.map(String.init) ?? "-") level \(level)")
        }
        return lines
    }
}
