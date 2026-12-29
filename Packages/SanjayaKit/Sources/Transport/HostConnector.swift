import Foundation
import Network
import SanjayaCrypto
import SanjayaProtocol

/// The phone's side. The Mac's key must be the one from the QR code.
public enum HostConnector {
    public struct Events: Sendable {
        /// The Mac has let this device in.
        public var connected: @Sendable (Link) -> Void = { _ in }
        public var message: @Sendable (Message) -> Void = { _ in }
        public var ended: @Sendable (LinkEnd) -> Void = { _ in }
        public init() {}
    }

    /// The Mac on the local network, by its Bonjour name.
    public static func nearby(_ name: String) -> NWEndpoint {
        .service(name: name, type: HostServer.service, domain: "local.", interface: nil)
    }

    public static func address(_ host: String, port: UInt16) -> NWEndpoint {
        .hostPort(host: NWEndpoint.Host(host), port: NWEndpoint.Port(rawValue: port) ?? 1)
    }

    /// Tries every address at once and says hello only to the first that answers. `code` is only for a first pairing.
    public static func connect(
        to endpoints: [NWEndpoint], host: Fingerprint, as identity: DeviceIdentity, name: String, code: Data? = nil, events: Events
    ) throws -> Attempt {
        let queue = DispatchQueue(label: "sanjaya.client", qos: .userInteractive)
        let links = try endpoints.map { endpoint in
            Link(NWConnection(to: endpoint, using: try tlsParameters(identity, queue: queue) { $0 == host }), queue: queue)
        }
        let attempt = Attempt(links, queue: queue, events: events)
        attempt.start(name: name, code: code)
        return attempt
    }
}

/// One try to reach the Mac, and the session that came out of it.
public final class Attempt: @unchecked Sendable {
    private static let seconds = 8.0
    private let queue: DispatchQueue
    private let events: HostConnector.Events
    // Only touched on `queue`.
    private var links: [Link]
    private var chosen: Link?
    private var isIn = false
    private var isOver = false

    init(_ links: [Link], queue: DispatchQueue, events: HostConnector.Events) {
        self.links = links
        self.queue = queue
        self.events = events
    }

    func start(name: String, code: Data?) {
        queue.async { [self] in
            for link in links {
                link.onReady = { [weak self] link in self?.answered(link, name: name, code: code) }
                link.onMessage = { [weak self, weak link] message in
                    if let self, let link { take(message, from: link) }
                }
                link.onEnd = { [weak self, weak link] reason in
                    if let self, let link { ended(link, reason) }
                }
            }
            links.forEach { $0.start() }
        }
        queue.asyncAfter(deadline: .now() + Self.seconds) { [weak self] in
            if let self, !isIn { finish(.lost("no answer")) }
        }
    }

    /// Ends the session, or the try. `ended` is not called for it.
    public func cancel() {
        queue.async { [self] in
            isOver = true
            for link in links { link === chosen ? link.close(.ended) : link.end(.lost("cancelled")) }
        }
    }

    private func answered(_ link: Link, name: String, code: Data?) {
        guard chosen == nil, !isOver else { return link.end(.lost("another address was quicker")) }
        chosen = link
        for other in links where other !== link { other.end(.lost("another address was quicker")) }
        link.send(.hello(version: protocolVersion, role: .client, name: name))
        if let code { link.send(.pair(code: code)) }
    }

    private func take(_ message: Message, from link: Link) {
        guard link === chosen, !isOver else { return }
        if isIn { return events.message(message) }
        if case .hello(_, .host, _) = message {
            isIn = true
            events.connected(link)
        }
    }

    private func ended(_ link: Link, _ reason: LinkEnd) {
        links.removeAll { $0 === link }
        if link === chosen || (chosen == nil && links.isEmpty) { finish(reason) }
    }

    private func finish(_ reason: LinkEnd) {
        guard !isOver else { return }
        isOver = true
        links.forEach { $0.end(reason) }
        events.ended(reason)
    }
}
