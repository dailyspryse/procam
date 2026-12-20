import Foundation
import Network

/// Finds iPhones running ProCam and holds the connection to one of them.
///
/// Lives off the main actor: video frames arrive here at up to 60 per second
/// and go straight to the decoder. Only status and connection changes are
/// hopped to the UI.
final class PhoneLink {

    struct Phone: Hashable, Identifiable {
        let name: String
        let endpoint: NWEndpoint
        var id: String { "\(endpoint)" }
    }

    static let usb = Phone(name: "USB", endpoint: .unix(path: "/var/run/usbmuxd"))
    private var tunnelReady = false

    enum State: Equatable {
        case idle
        case connecting(String)
        case connected(String)
    }

    var onPhones: (([Phone]) -> Void)?
    var onState: ((State) -> Void)?
    var onStatus: ((CameraStatus) -> Void)?
    var onFormat: ((VideoFormat) -> Void)?
    var onFrame: ((_ sample: Data, _ ptsUs: UInt64, _ keyframe: Bool) -> Void)?

    private let queue = DispatchQueue(label: "procam.link", qos: .userInteractive)
    private var browser: NWBrowser?
    private var connection: NWConnection?
    private var parser = MessageParser()
    private var target: Phone?
    private var lastReceive = Date()
    private var watchdog: DispatchSourceTimer?
    private var state: State = .idle {
        didSet { if state != oldValue { onState?(state) } }
    }

    /// When set, the link reconnects to whatever it last talked to and
    /// connects to the first phone it sees if it never had one.
    var autoConnect = true

    func start() {
        queue.async { [self] in
            let params = NWParameters()
            params.includePeerToPeer = true
            let b = NWBrowser(for: .bonjour(type: ProCamWire.bonjourType, domain: nil), using: params)
            b.browseResultsChangedHandler = { [weak self] results, _ in
                self?.handleResults(results)
            }
            b.stateUpdateHandler = { [weak self] st in
                if case .failed = st {
                    self?.queue.asyncAfter(deadline: .now() + 2) { self?.restartBrowser() }
                }
            }
            b.start(queue: queue)
            browser = b

            let t = DispatchSource.makeTimerSource(queue: queue)
            t.schedule(deadline: .now() + 1, repeating: 1)
            t.setEventHandler { [weak self] in self?.checkAlive() }
            t.resume()
            watchdog = t
        }
    }

    private func restartBrowser() {
        browser?.cancel()
        browser = nil
        watchdog?.cancel()
        watchdog = nil
        start()
    }

    private var phones: [Phone] = []

    private func handleResults(_ results: Set<NWBrowser.Result>) {
        phones = results.compactMap { r in
            if case let .service(name, _, _, _) = r.endpoint {
                return Phone(name: name, endpoint: r.endpoint)
            }
            return nil
        }.sorted { $0.name < $1.name }
        onPhones?(phones)

        guard autoConnect, connection == nil else { return }
        if let t = target, t != Self.usb, let match = phones.first(where: { $0.name == t.name }) {
            open(match)
        } else if target == nil, let first = phones.first {
            open(first)
        }
    }

    func connect(_ phone: Phone) {
        queue.async { [self] in open(phone) }
    }

    func connect(host: String) {
        let endpoint = NWEndpoint.hostPort(host: NWEndpoint.Host(host),
                                           port: NWEndpoint.Port(rawValue: ProCamWire.defaultPort)!)
        connect(Phone(name: host, endpoint: endpoint))
    }

    func disconnect() {
        queue.async { [self] in
            target = nil
            autoConnect = false
            close()
        }
    }

    private func open(_ phone: Phone) {
        close()
        target = phone
        autoConnect = true
        let tcp = NWProtocolTCP.Options()
        tcp.noDelay = true
        let params = NWParameters(tls: nil, tcp: tcp)
        params.includePeerToPeer = true
        // Video arrives on this connection; mark it so the OS schedules it
        // like a call rather than a download.
        params.serviceClass = .interactiveVideo
        tunnelReady = false
        let c = NWConnection(to: phone.endpoint, using: phone == Self.usb ? .tcp : params)
        connection = c
        parser = MessageParser()
        lastReceive = Date()
        state = .connecting(phone.name)

        c.stateUpdateHandler = { [weak self, weak c] st in
            guard let self, let c, self.connection === c else { return }
            switch st {
            case .ready:
                self.lastReceive = Date()
                if phone == Self.usb { self.usbRequest(c, tag: 1) }
                else { self.beginStream(c) }
            case .failed, .cancelled:
                self.close()
            case .waiting:
                // Unreachable (phone asleep, wrong network): give up quickly
                // and let the browser bring it back.
                self.close()
            default:
                break
            }
        }
        c.start(queue: queue)
    }

    private func beginStream(_ c: NWConnection) {
        tunnelReady = true
        send(.json(.hello, Hello(role: "studio", name: Host.current().localizedName ?? "Mac")))
        receive(on: c)
    }

    // usbmuxd uses little-endian headers but expects the port in network order.
    private func usbRequest(_ c: NWConnection, tag: UInt32, device: Int? = nil) {
        var request: [String: Any] = ["ProgName": "ProCamStudio", "kLibUSBMuxVersion": 3,
                                      "MessageType": device == nil ? "ListDevices" : "Connect"]
        if let device {
            request["DeviceID"] = device
            request["PortNumber"] = Int(ProCamWire.defaultPort.bigEndian)
        }
        guard let body = try? PropertyListSerialization.data(fromPropertyList: request, format: .xml, options: 0)
        else { close(); return }
        var packet = [UInt32(body.count + 16), 1, 8, tag].withUnsafeBytes { Data($0) }
        packet.append(body)
        c.send(content: packet, completion: .contentProcessed { [weak self] error in
            guard let self, self.connection === c else { return }
            if error != nil { self.close() }
        })
        c.receive(minimumIncompleteLength: 16, maximumLength: 16) { [weak self] data, _, _, _ in
            guard let self, self.connection === c else { return }
            guard let data, data.count == 16 else { self.close(); return }
            func word(_ i: Int) -> UInt32 {
                data.withUnsafeBytes { $0.loadUnaligned(fromByteOffset: i * 4, as: UInt32.self) }
            }
            guard (17...1048576).contains(word(0)), word(1) == 1, word(2) == 8, word(3) == tag
            else { self.close(); return }
            let n = Int(word(0)) - 16
            c.receive(minimumIncompleteLength: n, maximumLength: n) { [weak self] data, _, _, _ in
                guard let self, self.connection === c else { return }
                guard let data, data.count == n,
                      let reply = try? PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any]
                else { self.close(); return }
                if tag == 2 {
                    guard reply["Number"] as? Int == 0 else { self.close(); return }
                    self.beginStream(c)
                    return
                }
                let devices = (reply["DeviceList"] as? [[String: Any]] ?? []).filter {
                    ($0["Properties"] as? [String: Any])?["ConnectionType"] as? String == "USB"
                }
                guard devices.count == 1, let id = devices[0]["DeviceID"] as? Int else { self.close(); return }
                self.usbRequest(c, tag: 2, device: id)
            }
        }
    }

    private func close() {
        tunnelReady = false
        connection?.stateUpdateHandler = nil
        connection?.cancel()
        connection = nil
        state = .idle
    }

    private func checkAlive() {
        guard connection != nil else {
            // Retry the last phone by name once it is visible again.
            if autoConnect, let t = target {
                if t == Self.usb { open(t) } else if let match = phones.first(where: { $0.name == t.name }) {
                    open(match)
                } else if case .hostPort = t.endpoint {
                    open(t)
                }
            }
            return
        }
        // The phone sends status five times a second; silence means the link
        // is dead even if TCP has not noticed yet.
        if Date().timeIntervalSince(lastReceive) > 4 {
            close()
        } else if case .connected = state {
            send(WireMessage(type: .ping, payload: Data()))
        }
    }

    private func receive(on c: NWConnection) {
        c.receive(minimumIncompleteLength: 1, maximumLength: 4 << 20) { [weak self] data, _, done, error in
            guard let self, self.connection === c else { return }
            if let data, !data.isEmpty {
                self.lastReceive = Date()
                do {
                    for m in try self.parser.feed(data) { self.handle(m) }
                } catch {
                    self.close()
                    return
                }
            }
            if done || error != nil {
                self.close()
                return
            }
            self.receive(on: c)
        }
    }

    private func handle(_ m: WireMessage) {
        switch m.type {
        case .hello:
            if let h = m.decode(Hello.self) { state = .connected(h.name + (target == Self.usb ? " · USB" : "")) }
        case .status:
            if let s = m.decode(CameraStatus.self) { onStatus?(s) }
        case .videoFormat:
            if let f = m.decode(VideoFormat.self) { onFormat?(f) }
        case .videoFrame:
            if let f = VideoFramePayload.decode(m.payload) { onFrame?(f.sample, f.ptsUs, f.keyframe) }
        default:
            break
        }
    }

    private func send(_ m: WireMessage) {
        guard tunnelReady else { return }
        connection?.send(content: m.encoded(), completion: .contentProcessed { _ in })
    }

    func send(_ command: Command) {
        queue.async { [self] in send(.json(.command, command)) }
    }
}
