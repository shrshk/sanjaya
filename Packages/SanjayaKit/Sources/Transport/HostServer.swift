import Foundation
import Network
import SanjayaCrypto
import SanjayaProtocol

/// The Mac's side: lets paired devices in, pairs a new one while an offer is open, and keeps one session at a time.
public final class HostServer: @unchecked Sendable {
    public static let service = "_sanjaya._tcp"
    public static let port: UInt16 = 47_800
    /// Connections that have not proved themselves yet. More are turned away, and each has this long.
    private static let mostStrangers = 8
    private static let strangerSeconds = 10.0

    public struct Events: Sendable {
        public var listening: @Sendable (_ port: UInt16) -> Void = { _ in }
        public var failed: @Sendable (String) -> Void = { _ in }
        public var paired: @Sendable (PairedDevice) -> Void = { _ in }
        public var started: @Sendable (Link, PairedDevice) -> Void = { _, _ in }
        public var message: @Sendable (Message) -> Void = { _ in }
        public var ended: @Sendable (LinkEnd) -> Void = { _ in }
        public init() {}
    }

    private let identity: DeviceIdentity
    private let name: String
    private let events: Events
    private let queue = DispatchQueue(label: "sanjaya.host", qos: .userInteractive)
    private let lock = NSLock()
    private var devices: [Fingerprint: PairedDevice]
    private var offer: PairingOffer?
    // Only touched on `queue`.
    private var listener: NWListener?
    private var strangers: [ObjectIdentifier: Link] = [:]
    private var session: Link?

    public init(identity: DeviceIdentity, name: String, devices: [PairedDevice], events: Events) {
        self.identity = identity
        self.name = name
        self.devices = Dictionary(devices.map { ($0.key, $0) }) { $1 }
        self.events = events
    }

    /// Only on IPv4. A listener for both kinds of address never answers on Tailscale's, and macOS refuses a second one on the
    /// same port. Home networks and Tailscale both give every device an IPv4 address.
    public func start(port: UInt16 = HostServer.port, advertise: Bool = true) throws {
        let parameters = try tlsParameters(identity, queue: queue) { [weak self] key in self?.mayConnect(key) ?? false }
        parameters.allowLocalEndpointReuse = true
        (parameters.defaultProtocolStack.internetProtocol as? NWProtocolIP.Options)?.version = .v4
        let listener = try NWListener(using: parameters, on: NWEndpoint.Port(rawValue: port) ?? .any)
        if advertise { listener.service = NWListener.Service(name: name, type: Self.service) }
        listener.newConnectionHandler = { [weak self] in self?.arrived($0) }
        listener.stateUpdateHandler = { [weak self, weak listener] state in
            guard let self else { return }
            switch state {
            case .ready: events.listening(listener?.port?.rawValue ?? 0)
            case .failed(let error):
                listener?.cancel()
                events.failed("\(error)")
            default: break
            }
        }
        queue.sync { self.listener = listener }
        listener.start(queue: queue)
    }

    public func stop() {
        queue.sync {
            listener?.cancel()
            listener = nil
            strangers.values.forEach { $0.end(.lost("stopped")) }
            session?.close(.ended)
        }
    }

    /// Opens pairing and returns the code for the QR.
    public func openPairing(_ new: PairingOffer = PairingOffer()) -> PairingOffer {
        lock.withLock { offer = new }
        return new
    }

    public func closePairing() { lock.withLock { offer = nil } }

    /// Forgets a device and ends its session if it is the one connected.
    public func revoke(_ key: Fingerprint) {
        lock.withLock { devices[key] = nil }
        queue.async { [self] in if session?.peer == key { session?.close(.ended) } }
    }

    public func disconnect() { queue.async { [self] in session?.close(.ended) } }

    private func mayConnect(_ key: Fingerprint) -> Bool {
        lock.withLock { devices[key] != nil || offer?.isOpen() == true }
    }

    private func arrived(_ connection: NWConnection) {
        guard strangers.count < Self.mostStrangers else { return connection.cancel() }
        let link = Link(connection, queue: queue)
        let id = ObjectIdentifier(link)
        strangers[id] = link
        link.onEnd = { [weak self] _ in self?.strangers[id] = nil }
        link.onReady = { [weak self] link in self?.greet(link) }
        link.start()
        queue.asyncAfter(deadline: .now() + Self.strangerSeconds) { [weak self] in
            self?.strangers[id]?.end(.lost("took too long"))
        }
    }

    /// Waits for `hello`, and from a new device for the pairing code too. Nothing else is listened to before that.
    private func greet(_ link: Link) {
        nonisolated(unsafe) var theirName: String?
        link.onMessage = { [weak self, weak link] message in
            guard let self, let link, let key = link.peer else { return }
            switch message {
            case .hello(_, .client, let name) where theirName == nil:
                theirName = name
                if let device = lock.withLock({ devices[key] }) { begin(link, device) }
            case .pair(let code):
                guard let theirName, lock.withLock({ offer?.accept(code) ?? false }) else { return link.close(.ended) }
                let device = PairedDevice(key: key, name: theirName)
                lock.withLock {
                    devices[key] = device
                    offer = nil
                }
                events.paired(device)
                link.send(.paired)
                begin(link, device)
            default: link.close(.protocolError)
            }
        }
    }

    private func begin(_ link: Link, _ device: PairedDevice) {
        strangers[ObjectIdentifier(link)] = nil
        // The newest wins: usually it is the same phone, back on another network.
        let old = session
        session = link
        old?.close(.replaced)
        link.onMessage = { [weak self, weak link] message in
            guard let self, let link, session === link else { return }
            events.message(message)
        }
        link.onEnd = { [weak self, weak link] reason in
            guard let self, session === link || session == nil else { return }
            session = nil
            events.ended(reason)
        }
        link.send(.hello(version: protocolVersion, role: .host, name: name))
        events.started(link, device)
    }
}
