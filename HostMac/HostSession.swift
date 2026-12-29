import AppKit
import IOKit.pwr_mgt
import Observation
import SanjayaCrypto
import SanjayaProtocol
import SanjayaTransport
import SanjayaVideo
import os

/// Lets the phone in, sends it the screen and passes its input on.
@MainActor @Observable
final class HostSession {
    private(set) var devices: [PairedDevice]
    /// Who is connected now.
    private(set) var current: PairedDevice?
    private(set) var problem: String?
    private(set) var offer: PairingOffer?
    private(set) var port: UInt16?

    @ObservationIgnored let name = Host.current().localizedName ?? "Mac"
    @ObservationIgnored private let stream: ScreenStream
    @ObservationIgnored private let injector = InputInjector()
    @ObservationIgnored private var identity: DeviceIdentity?
    @ObservationIgnored private var server: HostServer?
    @ObservationIgnored private var awake: NSObjectProtocol?
    @ObservationIgnored private let log = Logger(subsystem: "com.shrshk.sanjaya", category: "session")
    private static let devicesKey = "pairedDevices"

    init(stream: ScreenStream) {
        self.stream = stream
        devices = UserDefaults.standard.data(forKey: Self.devicesKey)
            .flatMap { try? JSONDecoder().decode([PairedDevice].self, from: $0) } ?? []
    }

    func start() {
        do {
            let identity = try DeviceIdentity.stored(in: KeychainItem(service: "com.shrshk.sanjaya.host", account: "identity"))
            self.identity = identity
            let server = HostServer(identity: identity, name: name, devices: devices, events: events())
            try server.start()
            self.server = server
            problem = nil
        } catch {
            log.error("could not listen: \(error, privacy: .public)")
            failed("Sanjaya could not start listening")
        }
    }

    private func failed(_ message: String) {
        problem = message
        port = nil
        server?.stop()
        server = nil
        Task {
            try? await Task.sleep(for: .seconds(5))
            if server == nil { start() }
        }
    }

    private func events() -> HostServer.Events {
        var events = HostServer.Events()
        let injector = injector
        events.listening = { port in Task { @MainActor in self.port = port } }
        events.failed = { reason in
            Task { @MainActor in
                self.log.error("listener failed: \(reason, privacy: .public)")
                self.failed("Another program uses Sanjaya's port")
            }
        }
        events.paired = { device in
            Task { @MainActor in
                self.offer = nil
                self.devices = self.devices.filter { $0.key != device.key } + [device]
                self.save()
            }
        }
        events.started = { link, device in
            // A new session can take over from an old one that still held a key.
            injector.releaseAll()
            let video = SessionVideo(link)
            Task { @MainActor in self.began(device, video) }
        }
        events.message = { message in
            if case .keyframeRequest = message {
                Task { @MainActor in self.stream.requestKeyframe() }
            } else {
                injector.take(message)
            }
        }
        events.ended = { reason in
            injector.releaseAll()
            Task { @MainActor in self.finished(reason) }
        }
        return events
    }

    private func began(_ device: PairedDevice, _ video: SessionVideo) {
        log.info("session started")
        current = device
        if awake == nil {
            // Keeps the display on, because this Mac may lock as soon as it goes dark.
            awake = ProcessInfo.processInfo.beginActivity(
                options: [.userInitiated, .idleDisplaySleepDisabled, .latencyCritical], reason: "A phone is showing this screen")
        }
        var assertion: IOPMAssertionID = 0
        IOPMAssertionDeclareUserActivity("A phone connected" as CFString, kIOPMUserActiveLocal, &assertion)
        stream.start { [weak stream] frame in
            if video.send(frame) { Task { @MainActor in stream?.requestKeyframe() } }
        }
    }

    private func finished(_ reason: LinkEnd) {
        log.info("session ended: \(String(describing: reason), privacy: .public)")
        current = nil
        stream.stop()
        if let awake { ProcessInfo.processInfo.endActivity(awake) }
        awake = nil
    }

    func disconnect() { server?.disconnect() }

    func forget(_ device: PairedDevice) {
        devices.removeAll { $0.key == device.key }
        save()
        server?.revoke(device.key)
    }

    private func save() { UserDefaults.standard.set(try? JSONEncoder().encode(devices), forKey: Self.devicesKey) }

    // MARK: Pairing

    /// The text for a new QR code. An older code stops working.
    func openPairing() -> String? {
        guard let server, let identity, let port else { return nil }
        let offer = server.openPairing()
        self.offer = offer
        return PairingPayload(
            host: identity.fingerprint, code: offer.code, name: name, port: port, addresses: LocalAddresses.all()).text
    }

    func closePairing() {
        server?.closePairing()
        offer = nil
    }
}

/// One session's frames, on their way out. Called on the encoder's thread.
private final class SessionVideo: @unchecked Sendable {
    private let link: Link
    private let lock = NSLock()
    private var sender = VideoSender()
    private var pacer = VideoPacer()

    init(_ link: Link) { self.link = link }

    /// True when a keyframe is needed to go on.
    func send(_ frame: EncodedFrame) -> Bool {
        lock.withLock {
            let choice = pacer.choose(isKeyframe: frame.isKeyframe, backlog: link.backlog)
            if choice == .send { sender.messages(for: frame, framesPerSecond: 60).forEach(link.send) }
            return choice == .skipAndAskForKeyframe
        }
    }
}

enum LocalAddresses {
    /// This Mac's own IPv4 addresses, Tailscale's included, for when Bonjour does not work.
    static func all() -> [String] {
        var first: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&first) == 0 else { return [] }
        defer { freeifaddrs(first) }
        var found: [String] = []
        for entry in sequence(first: first, next: { $0?.pointee.ifa_next }) {
            guard let entry = entry?.pointee, let address = entry.ifa_addr, address.pointee.sa_family == UInt8(AF_INET),
                  Int32(entry.ifa_flags) & (IFF_UP | IFF_LOOPBACK) == IFF_UP else { continue }
            var text = [CChar](repeating: 0, count: Int(NI_MAXHOST))
            guard getnameinfo(address, socklen_t(address.pointee.sa_len), &text, socklen_t(text.count), nil, 0, NI_NUMERICHOST) == 0
            else { continue }
            let name = String(decoding: text.prefix { $0 != 0 }.map(UInt8.init(bitPattern:)), as: UTF8.self)
            if !name.hasPrefix("169.254."), !found.contains(name) { found.append(name) }
        }
        return Array(found.prefix(6))
    }
}
