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
    /// What was chosen in the setup or the menu.
    var voice = VoiceOffer(bits: UInt8(truncatingIfNeeded: UserDefaults.standard.integer(forKey: "voice"))) {
        didSet {
            guard voice != oldValue else { return }
            UserDefaults.standard.set(Int(voice.bits), forKey: "voice")
            offerVoice()
        }
    }

    @ObservationIgnored let name = Host.current().localizedName ?? "Mac"
    @ObservationIgnored private let stream: ScreenStream
    @ObservationIgnored private let injector = InputInjector()
    @ObservationIgnored private var identity: DeviceIdentity?
    @ObservationIgnored private var server: HostServer?
    @ObservationIgnored private var isPairing = false
    @ObservationIgnored private var awake: NSObjectProtocol?
    @ObservationIgnored private var link: Link?
    @ObservationIgnored private var cursor: CursorWatcher?
    @ObservationIgnored private var apps: AppWatcher?
    @ObservationIgnored private let focus = TextFocusWatcher()
    @ObservationIgnored private let sizer = TextSizer()
    @ObservationIgnored private let requests = SkyfallRequests()
    private let gate = OSAllocatedUnfairLock<FrameGate?>(initialState: nil)
    private let more = SharedCallback()
    /// What the phone may use now. Checked here too, because the choice is made on this Mac.
    private let allowed = OSAllocatedUnfairLock(initialState: VoiceOffer())
    @ObservationIgnored private let log = Logger(subsystem: "com.shrshk.sanjaya", category: "session")
    private static let devicesKey = "pairedDevices"

    init(stream: ScreenStream) {
        self.stream = stream
        devices = UserDefaults.standard.data(forKey: Self.devicesKey)
            .flatMap { try? JSONDecoder().decode([PairedDevice].self, from: $0) } ?? []
    }

    /// With nobody to let in, the Mac neither listens nor announces itself.
    func start() {
        guard server == nil, isPairing || !devices.isEmpty else { return }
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

    private func stopListening() {
        port = nil
        server?.stop()
        server = nil
    }

    private func failed(_ message: String) {
        problem = message
        stopListening()
        Task {
            try? await Task.sleep(for: .seconds(5))
            if server == nil { start() }
        }
    }

    private func events() -> HostServer.Events {
        var events = HostServer.Events()
        let injector = injector
        let focus = focus
        let requests = requests
        let gate = gate
        let more = more
        let allowed = allowed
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
            gate.withLock { $0 = video.gate }
            Task { @MainActor in self.began(device, video, link) }
        }
        events.message = { message in
            switch message {
            case .keyframeRequest: Task { @MainActor in self.stream.requestKeyframe() }
            case .frameArrived(let number):
                gate.withLock { $0 }?.arrived(number, now: DispatchTime.now().uptimeNanoseconds)
                more()
            case .pictureSpace(let width, let height):
                Task { @MainActor in self.fit(width: Int(width), height: Int(height)) }
            case .bringForward(let app): Task { @MainActor in AppWatcher.bringForward(app) }
            case .showAllApps: Task { @MainActor in AppWatcher.showAll() }
            case .request(let text):
                guard allowed.withLock({ $0.isOn }) else { return self.refuse() }
                requests.take(text) { result in Task { @MainActor in self.link?.send(.requestResult(result)) } }
            case .talking(let language): if allowed.withLock({ $0.languages.contains(language) }) { requests.getReady() }
            case .spoken(let language, let text):
                guard allowed.withLock({ $0.languages.contains(language) }) else { return self.refuse() }
                requests.take(text, in: language) { english in
                    Task { @MainActor in self.link?.send(.understood(english)) }
                } answer: { result in
                    Task { @MainActor in self.link?.send(.requestResult(result)) }
                }
            case .textSize(let size): Task { @MainActor in self.sizer.set(size) }
            default:
                injector.take(message)
                if case .button(.left, isDown: false, _) = message { focus.clicked() }
            }
        }
        events.ended = { reason in
            injector.releaseAll()
            Task { @MainActor in self.finished(reason) }
        }
        return events
    }

    private func began(_ device: PairedDevice, _ video: SessionVideo, _ link: Link) {
        log.info("session started")
        current = device
        self.link = link
        cursor?.stop()
        cursor = nil
        apps?.stop()
        apps = AppWatcher(link)
        focus.start(link)
        // They may have changed since the phone was paired, for example because Tailscale is new here.
        link.send(.addresses(Reach.addresses))
        offerVoice()
        if awake == nil {
            // Keeps the display on, because this Mac may lock as soon as it goes dark.
            awake = ProcessInfo.processInfo.beginActivity(
                options: [.userInitiated, .idleDisplaySleepDisabled, .latencyCritical], reason: "A phone is showing this screen")
        }
        var assertion: IOPMAssertionID = 0
        IOPMAssertionDeclareUserActivity("A phone connected" as CFString, kIOPMUserActiveLocal, &assertion)
        // Straight from the connection to the capture queue, because every hop is delay.
        let stream = stream
        let more = more
        stream.onOutput = { ready in more.set(ready) }
        stream.start(gate: video.gate) { video.send($0) }
    }

    private func offerVoice() {
        let offer = voice.possible(hasAssistant: SkyfallRequests.isInstalled, canTranslate: SkyfallRequests.canTranslate)
        allowed.withLock { $0 = offer }
        if offer.languages.isEmpty { requests.letGo() }
        link?.send(.assistant(offer))
    }

    nonisolated private func refuse() {
        Task { @MainActor in self.link?.send(.requestResult(.refused)) }
    }

    private func fit(width: Int, height: Int) {
        guard let link else { return }
        // Without a system cursor to copy, it stays in the picture.
        if cursor == nil { cursor = CursorWatcher(link, injector) }
        stream.fit((width, height), viewerDrawsCursor: cursor != nil)
    }

    private func finished(_ reason: LinkEnd) {
        log.info("session ended: \(String(describing: reason), privacy: .public)")
        current = nil
        stream.stop()
        link = nil
        cursor?.stop()
        cursor = nil
        apps?.stop()
        apps = nil
        focus.stop()
        // A phone that lost the network is usually back within seconds, and changing the display twice would only flicker.
        if case .lost = reason { sizer.end(after: .seconds(10)) } else { sizer.end(after: .zero) }
        if let awake { ProcessInfo.processInfo.endActivity(awake) }
        awake = nil
    }

    func disconnect() { server?.disconnect() }

    func forget(_ device: PairedDevice) {
        devices.removeAll { $0.key == device.key }
        save()
        server?.revoke(device.key)
        if devices.isEmpty, !isPairing { stopListening() }
    }

    private func save() { UserDefaults.standard.set(try? JSONEncoder().encode(devices), forKey: Self.devicesKey) }

    // MARK: Pairing

    /// The text for a new QR code. An older code stops working. Nil until `port` is known, when it is worth another try.
    func openPairing() -> String? {
        isPairing = true
        start()
        guard let server, let identity, let port else { return nil }
        let offer = server.openPairing()
        self.offer = offer
        return PairingPayload(
            host: identity.fingerprint, code: offer.code, name: name, port: port, addresses: Reach.addresses).text
    }

    func closePairing() {
        server?.closePairing()
        offer = nil
        isPairing = false
        if devices.isEmpty { stopListening() }
    }
}

/// One session's frames, on their way out. Called on the encoder's thread.
private final class SessionVideo: @unchecked Sendable {
    let gate = FrameGate()
    private let link: Link
    private let lock = NSLock()
    private var sender = VideoSender()

    init(_ link: Link) { self.link = link }

    func send(_ frame: EncodedFrame) {
        lock.withLock {
            for message in sender.messages(for: frame, framesPerSecond: 60) {
                if case .videoFrame(let frame) = message {
                    gate.sent(frame.number, captured: frame.captured, now: DispatchTime.now().uptimeNanoseconds)
                }
                link.send(message)
            }
        }
    }
}
