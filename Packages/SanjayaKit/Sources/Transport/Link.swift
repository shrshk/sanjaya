import Foundation
import Network
import SanjayaCrypto
import SanjayaProtocol

public enum LinkEnd: Equatable, Sendable {
    case bye(ByeReason)
    case lost(String)
}

/// One encrypted connection that carries whole messages. Safe to use from any thread; the callbacks run on its queue.
public final class Link: @unchecked Sendable {
    let connection: NWConnection
    let queue: DispatchQueue
    public private(set) var peer: Fingerprint?
    var onReady: (@Sendable (Link) -> Void)?
    var onMessage: (@Sendable (Message) -> Void)?
    var onEnd: (@Sendable (LinkEnd) -> Void)?

    private let lock = NSLock()
    private var unsent = 0
    private var ended = false
    private var heard = DispatchTime.now()
    private var watch: DispatchSourceTimer?

    /// Silence for this long means the other side is gone. Both sides ping every second.
    static let silence = 5.0

    init(_ connection: NWConnection, queue: DispatchQueue) {
        self.connection = connection
        self.queue = queue
    }

    func start() {
        connection.stateUpdateHandler = { [weak self] state in
            guard let self else { return }
            switch state {
            case .ready:
                peer = connection.peerFingerprint
                heard = .now()
                watchForSilence()
                onReady?(self)
                receive()
            case .failed(let error), .waiting(let error): end(.lost(Self.describe(error)))
            case .cancelled: end(.lost("closed"))
            default: break
            }
        }
        connection.start(queue: queue)
    }

    /// Bytes handed over that the system has not taken yet. When it grows, the network is slower than the stream.
    public var backlog: Int { lock.withLock { unsent } }

    public func send(_ message: Message) {
        let bytes = message.encoded()
        lock.withLock { unsent += bytes.count }
        connection.send(content: bytes, completion: .contentProcessed { [weak self] error in
            guard let self else { return }
            lock.withLock { self.unsent -= bytes.count }
            if let error { end(.lost(Self.describe(error))) }
        })
    }

    /// Says why, then closes.
    public func close(_ reason: ByeReason) {
        connection.send(content: Message.bye(reason).encoded(), completion: .contentProcessed { [weak self, queue] _ in
            queue.async { [weak self] in self?.end(.bye(reason)) }
        })
    }

    func end(_ reason: LinkEnd) {
        let first = lock.withLock {
            defer { ended = true }
            return !ended
        }
        guard first else { return }
        watch?.cancel()
        connection.cancel()
        onEnd?(reason)
        onReady = nil
        onMessage = nil
        onEnd = nil
    }

    private func watchForSilence() {
        let timer = DispatchSource.makeTimerSource(queue: queue)
        timer.schedule(deadline: .now() + 1, repeating: 1)
        timer.setEventHandler { [weak self] in
            guard let self else { return }
            if heard.distance(to: .now()).seconds > Self.silence { return end(.lost("no answer")) }
            let now = DispatchTime.now().uptimeNanoseconds
            send(.ping(id: UInt32(truncatingIfNeeded: now), sent: now))
        }
        watch = timer
        timer.resume()
    }

    private func receive() {
        connection.receive(minimumIncompleteLength: Header.size, maximumLength: Header.size) { [weak self] data, _, isDone, error in
            guard let self else { return }
            guard let data, data.count == Header.size else {
                return end(.lost(error.map(Self.describe) ?? (isDone ? "closed by the other side" : "cut off")))
            }
            guard let header = try? Header(data) else { return close(.protocolError) }
            if header.length == 0 { return take(header, Data()) }
            connection.receive(minimumIncompleteLength: header.length, maximumLength: header.length) { [weak self] data, _, _, _ in
                guard let self else { return }
                guard let data, data.count == header.length else { return end(.lost("cut off")) }
                take(header, data)
            }
        }
    }

    private func take(_ header: Header, _ payload: Data) {
        let received = DispatchTime.now()
        heard = received
        do {
            switch try Message(type: header.type, payload: payload) {
            case nil: break
            case .bye(let reason): return end(.bye(reason))
            case .ping(let id, let sent):
                send(.pong(
                    id: id, sent: sent, received: received.uptimeNanoseconds, replied: DispatchTime.now().uptimeNanoseconds))
            case .some(let message): onMessage?(message)
            }
        } catch {
            return close(.protocolError)
        }
        receive()
    }

    private static func describe(_ error: NWError) -> String {
        switch error {
        case .tls: "refused"
        case .posix(let code): "network error \(code.rawValue)"
        default: "network error"
        }
    }
}

private extension DispatchTimeInterval {
    var seconds: Double {
        switch self {
        case .nanoseconds(let n): Double(n) / 1e9
        case .microseconds(let n): Double(n) / 1e6
        case .milliseconds(let n): Double(n) / 1e3
        case .seconds(let n): Double(n)
        default: 0
        }
    }
}
