import Observation
import SanjayaCrypto
import SanjayaProtocol
import SanjayaTransport
import UIKit

struct SavedMac: Codable, Identifiable, Equatable {
    var id: Fingerprint { key }
    let key: Fingerprint
    let name: String
    let port: UInt16
    let addresses: [String]
}

/// The paired Macs, and the one on the screen.
@MainActor @Observable
final class ClientModel {
    enum State: Equatable { case connecting, connected, waiting }

    private(set) var macs: [SavedMac]
    private(set) var current: SavedMac?
    private(set) var state = State.connecting
    private(set) var apps: [OpenApp] = []
    private(set) var icons: [Int32: UIImage] = [:]
    /// Voice is optional: the Mac needs Skyfall for it.
    private(set) var hasVoice = false
    /// Whether the lower half shows its keys or is a bare trackpad.
    private(set) var showsKeys = false
    /// Whether the trackpad stays when there are no keys. Folded like a laptop it is always there.
    private var keepsPad = UserDefaults.standard.object(forKey: "keepsPad") as? Bool ?? true {
        didSet { UserDefaults.standard.set(keepsPad, forKey: "keepsPad") }
    }
    var showsPad: Bool { keepsPad || showsKeys }
    /// How large the Mac shows everything while this device is connected.
    var textSize = TextSize(rawValue: UInt8(clamping: UserDefaults.standard.integer(forKey: ClientModel.textSizeKey))) ?? .normal {
        didSet {
            guard textSize != oldValue else { return }
            UserDefaults.standard.set(Int(textSize.rawValue), forKey: Self.textSizeKey)
            send(.textSize(textSize))
        }
    }
    /// Finding the Mac takes so long that something is probably off.
    private(set) var isStuck = false
    /// A pairing code that came from outside the app, waiting for a yes.
    var offered: PairingPayload?
    var problem: String?

    let voice = Voice()
    @ObservationIgnored let video = VideoSink()
    @ObservationIgnored let pointer = Pointer()
    /// The picture zooms itself when the fingers are on the lower half.
    @ObservationIgnored var onZoom: ((CGFloat) -> Void)?
    /// A finger is on the lower half.
    @ObservationIgnored var isTouched = false { didSet { if isTouched { keysSoon?.cancel() } } }
    @ObservationIgnored private var keysWait = ContinuousClock.now
    @ObservationIgnored private var keysSoon: Task<Void, Never>?
    @ObservationIgnored private var space: Message?
    @ObservationIgnored private var link: Link?
    /// Instead of a link, while the pretend Mac is on the screen.
    private(set) var isDemo = false
    @ObservationIgnored private var demo: DemoScreen?
    @ObservationIgnored private var attempt: Attempt?
    @ObservationIgnored private var retry: Task<Void, Never>?
    @ObservationIgnored private var code: Data?
    @ObservationIgnored private var failures = 0
    /// Until the app is in front and unlocked.
    @ObservationIgnored private var isPaused = true
    /// Events of an earlier try are ignored.
    @ObservationIgnored private var tries = 0
    private static let macsKey = "macs"
    private static let textSizeKey = "textSize"

    init() {
        macs = UserDefaults.standard.data(forKey: Self.macsKey)
            .flatMap { try? JSONDecoder().decode([SavedMac].self, from: $0) } ?? []
        #if DEBUG
        if UserDefaults.standard.bool(forKey: "demo") {
            openDemo()
            return
        }
        // A simulator has no camera to scan with.
        if let text = UserDefaults.standard.string(forKey: "pair"), pair(text) { return }
        #endif
        // With one Mac there is nothing to choose.
        if macs.count == 1 { open(macs[0]) }
    }

    /// From the Camera app. Any app or web page can open such a link, so the user has to say yes.
    func offer(_ url: URL) {
        offered = PairingPayload(url.absoluteString)
        if offered == nil { problem = "That is not a Sanjaya code. Make a new one on the Mac and scan it." }
    }

    /// False when `text` is not a pairing code.
    func pair(_ text: String) -> Bool {
        guard let payload = PairingPayload(text) else { return false }
        code = payload.code
        open(SavedMac(key: payload.host, name: payload.name, port: payload.port, addresses: payload.addresses))
        return true
    }

    /// A pretend Mac on this device. It is never saved, and nothing goes over the network.
    func openDemo() {
        guard let key = Fingerprint(Data(count: 32)) else { return }
        close()
        pointer.reset()
        icons = [:]
        hasVoice = false
        showsKeys = false
        let demo = DemoScreen(video)
        self.demo = demo
        isDemo = true
        current = SavedMac(key: key, name: "Demo Mac", port: 0, addresses: [])
        state = .connected
        demo.greeting.forEach(take)
    }

    func open(_ mac: SavedMac) {
        demo = nil
        isDemo = false
        if current?.key != mac.key { hasVoice = false }
        current = mac
        failures = 0
        isStuck = false
        connect()
    }

    func close() {
        stop()
        demo = nil
        isDemo = false
        current = nil
        code = nil
    }

    func forget(_ mac: SavedMac) {
        macs.removeAll { $0.key == mac.key }
        save()
    }

    func pause() {
        isPaused = true
        stop()
    }

    func resume() {
        guard isPaused else { return }
        isPaused = false
        failures = 0
        if current != nil { connect() }
    }

    func send(_ message: Message) {
        if let demo {
            pointer.sending(message)
            return demo.take(message).forEach(take)
        }
        guard let link else { return }
        link.send(message)
        pointer.sending(message)
    }

    /// While the key is held.
    func talk() {
        guard state == .connected else { return }
        let language = voice.language.spoken
        if let language { send(.talking(language)) }
        voice.press(hints: apps.map(\.name)) { [weak self] said in
            // The Mac types it in a field there, which is no reason to show the keys here.
            self?.keysWait = .now + .seconds(4)
            self?.send(language.map { .spoken($0, said) } ?? .request(said))
        }
    }

    // MARK: Keys or trackpad

    func toggleKeys() {
        keysSoon?.cancel()
        showsKeys.toggle()
    }

    func togglePad() {
        keysSoon?.cancel()
        keepsPad = !showsPad
        showsKeys = false
    }

    func isPointing() {
        guard showsKeys else { return }
        // The pad must not go from under the finger that points.
        if !keepsPad { keepsPad = true }
        showsKeys = false
    }

    /// The click that led here may be the first of two, and the second must not land on a key.
    private func textFocused() {
        guard !isTouched, !showsKeys, .now >= keysWait else { return }
        keysSoon?.cancel()
        keysSoon = Task {
            try? await Task.sleep(for: .milliseconds(280))
            if !Task.isCancelled { showsKeys = true }
        }
    }

    private func take(_ message: Message) {
        switch message {
        case .cursorShape(let shape): pointer.take(shape)
        case .cursorPlace(let place): pointer.take(place)
        case .textFocused: textFocused()
        case .addresses(let new): keep(new)
        case .requestResult(let result): voice.answered(result)
        case .understood(let english): voice.understood(english)
        case .assistant(let offer):
            hasVoice = offer.isOn
            voice.offer(offer.languages)
        case .apps(let new):
            apps = new
            icons = icons.filter { icon in new.contains { $0.id == icon.key } }
        case .appIcon(let app, let png): icons[app] = UIImage(data: png)
        default: break
        }
    }

    private func keep(_ addresses: [String]) {
        guard let mac = current, !addresses.isEmpty, addresses != mac.addresses else { return }
        let new = SavedMac(key: mac.key, name: mac.name, port: mac.port, addresses: addresses)
        current = new
        macs = macs.map { $0.key == new.key ? new : $0 }
        save()
    }

    /// The pixels there are for the picture.
    func setSpace(_ size: CGSize) {
        let new = Message.pictureSpace(width: UInt16(clamping: Int(size.width)), height: UInt16(clamping: Int(size.height)))
        guard new != space else { return }
        space = new
        send(new)
    }

    /// Text of any length, in pieces that fit a message.
    func type(_ text: String) {
        var rest = text[...]
        while !rest.isEmpty {
            // A character is rarely over 32 bytes, so this stays under the 4096 of one message.
            send(.text(String(rest.prefix(120))))
            rest = rest.dropFirst(120)
        }
    }

    private func stop() {
        tries += 1
        retry?.cancel()
        attempt?.cancel()
        attempt = nil
        link = nil
        voice.cancel()
        keysSoon?.cancel()
        UIApplication.shared.isIdleTimerDisabled = false
    }

    private func connect() {
        guard let mac = current, !isPaused, demo == nil else { return }
        stop()
        pointer.reset()
        apps = []
        icons = [:]
        state = .connecting
        let number = tries
        var events = HostConnector.Events()
        let video = video
        events.connected = { link in
            video.begin(link)
            Task { @MainActor in if self.tries == number { self.connected(link, mac) } }
        }
        events.message = { message in
            switch message {
            case .cursorShape, .cursorPlace, .textFocused, .apps, .appIcon, .addresses, .requestResult, .assistant,
                .understood:
                Task { @MainActor in if self.tries == number { self.take(message) } }
            default: video.take(message)
            }
        }
        events.ended = { reason in Task { @MainActor in if self.tries == number { self.ended(reason) } } }
        do {
            let identity = try DeviceIdentity.stored(in: KeychainItem(service: "com.shrshk.sanjaya", account: "identity"))
            attempt = try HostConnector.connect(
                to: [HostConnector.nearby(mac.name)] + mac.addresses.map { HostConnector.address($0, port: mac.port) },
                host: mac.key, as: identity, name: UIDevice.current.name, code: code, events: events)
        } catch {
            close()
            problem = "This device's key could not be read. Unlock the device and try again."
        }
    }

    private func connected(_ link: Link, _ mac: SavedMac) {
        self.link = link
        if let space { send(space) }
        send(.textSize(textSize))
        state = .connected
        failures = 0
        isStuck = false
        code = nil
        macs = macs.filter { $0.key != mac.key } + [mac]
        save()
        UIApplication.shared.isIdleTimerDisabled = true
    }

    private func ended(_ reason: LinkEnd) {
        let wasPairing = code != nil
        link = nil
        voice.cancel()
        switch reason {
        case .bye(.ended) where wasPairing, .lost("refused") where wasPairing:
            close()
            problem = "The Mac did not accept this code. Make a new one there and scan it."
        case .bye(.ended): close()
        case .bye(.replaced):
            close()
            problem = "Another device took over."
        case .bye(.version), .bye(.protocolError):
            close()
            problem = "The two apps do not understand each other. Update both."
        case .lost("refused"):
            close()
            problem = "The Mac refused this device. If it was removed there, pair it again."
        case .bye(.hostSleeping), .lost:
            // On the first try iOS may still be asking about the local network, so going on matters while pairing too.
            state = .waiting
            failures += 1
            isStuck = failures >= 4
            let delay = min(0.5 * pow(2, Double(failures - 1)), 5)
            retry = Task {
                try? await Task.sleep(for: .seconds(delay))
                if !Task.isCancelled { connect() }
            }
        }
    }

    private func save() { UserDefaults.standard.set(try? JSONEncoder().encode(macs), forKey: Self.macsKey) }
}
