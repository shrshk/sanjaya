import Foundation
import Network
import SanjayaCrypto
import SanjayaProtocol
@testable import SanjayaTransport
import Testing

@Test func theQRTextComesBackTheSame() throws {
    let payload = PairingPayload(
        host: try DeviceIdentity().fingerprint, code: Data(repeating: 0xFB, count: 16), name: "Desk + Mac & Co", port: 47800,
        addresses: ["100.64.0.1", "fd7a::1"])
    #expect(PairingPayload(payload.text) == payload)
}

@Test func damagedQRTextIsRefused() throws {
    let good = PairingPayload(
        host: try DeviceIdentity().fingerprint, code: Data(count: 16), name: "Mac", port: 47800, addresses: []).text
    let bad = [
        "", "https://example.com", good.replacing("sanjaya:", with: "https:"), good.replacing("v=0", with: "v=1"),
        good.replacing("p=47800", with: "p=99999"), good.replacing("n=Mac", with: "n="), good.replacing("k=", with: "k=AAAA"),
        good.replacing("c=AAAA", with: "c="),
    ]
    for text in bad { #expect(PairingPayload(text) == nil, "\(text)") }
}

@Test func aCodeWorksOnceAndNotLate() {
    let start = Date(timeIntervalSince1970: 1000)
    var offer = PairingOffer(now: start)
    let late = offer.accept(offer.code, now: start + PairingOffer.lifetime)
    let inTime = offer.accept(offer.code, now: start + PairingOffer.lifetime - 1)
    let again = offer.accept(offer.code, now: start + 1)
    #expect([late, inTime, again] == [false, true, false])
}

@Test func wrongCodesCloseTheOffer() {
    var offer = PairingOffer()
    let short = offer.accept(offer.code.dropLast())
    let wrong = (0..<4).map { _ in offer.accept(Data(count: 16)) }
    let right = offer.accept(offer.code)
    #expect([short, right] + wrong == Array(repeating: false, count: 6))
}

@Test func tailscaleAddressesAreRecognized() {
    #expect(["100.64.0.1", "100.127.255.254"].allSatisfy(LocalAddresses.isTailscale))
    #expect(!["100.63.0.1", "100.128.0.1", "192.0.2.1", "10.100.64.1", "fd7a::1", "100.64.0"].contains(where: LocalAddresses.isTailscale))
}

/// Everything below runs a real listener and real connections on this machine.
private final class TestHost: Sendable {
    let identity: DeviceIdentity
    let server: HostServer
    let port: UInt16
    let messages: AsyncStream<Message>
    let links: AsyncStream<Link>
    let ends: AsyncStream<LinkEnd>

    init(paired: [DeviceIdentity] = []) async throws {
        identity = try DeviceIdentity()
        let (ports, portFound) = AsyncStream.makeStream(of: UInt16.self)
        let (messages, gotMessage) = AsyncStream.makeStream(of: Message.self)
        let (links, gotLink) = AsyncStream.makeStream(of: Link.self)
        let (ends, gotEnd) = AsyncStream.makeStream(of: LinkEnd.self)
        (self.messages, self.links, self.ends) = (messages, links, ends)
        var events = HostServer.Events()
        events.listening = { portFound.yield($0) }
        events.message = { gotMessage.yield($0) }
        events.started = { link, _ in gotLink.yield(link) }
        events.ended = { gotEnd.yield($0) }
        server = HostServer(
            identity: identity, name: "Test Mac", devices: paired.map { PairedDevice(key: $0.fingerprint, name: "p") }, events: events)
        try server.start(port: 0, advertise: false)
        port = await ports.first { _ in true } ?? 0
    }

    deinit { server.stop() }

    /// The open link when the host lets `client` in, else nil. Keep the attempt: it holds the connection.
    func connect(
        _ client: DeviceIdentity, expecting: Fingerprint? = nil, code: Data? = nil, alsoTrying: [NWEndpoint] = [],
        at address: String = "127.0.0.1"
    ) async throws -> (Link?, Attempt) {
        let (outcomes, outcome) = AsyncStream.makeStream(of: Link?.self)
        var events = HostConnector.Events()
        events.connected = { outcome.yield($0) }
        events.ended = { _ in outcome.yield(nil) }
        let attempt = try HostConnector.connect(
            to: alsoTrying + [HostConnector.address(address, port: port)], host: expecting ?? identity.fingerprint, as: client, name: "Phone",
            code: code, events: events)
        return (await outcomes.first { _ in true } ?? nil, attempt)
    }
}

@Suite(.timeLimit(.minutes(1))) struct Connections {
    @Test func aPairedDeviceGetsInAndIsHeard() async throws {
        let phone = try DeviceIdentity()
        let host = try await TestHost(paired: [phone])
        let (link, attempt) = try await host.connect(phone)
        try #require(link).send(.pointerMove(dx: 3, dy: 4))
        #expect(await host.messages.first { _ in true } == .pointerMove(dx: 3, dy: 4))
        attempt.cancel()
        #expect(await host.ends.first { _ in true } == .bye(.ended))
    }

    /// With Tailscale on, its address is one of them. There a listener for both kinds of address never answers.
    @Test(arguments: LocalAddresses.all() + ["127.0.0.1"])
    func everyAddressLetsThePhoneIn(address: String) async throws {
        let phone = try DeviceIdentity()
        let host = try await TestHost(paired: [phone])
        let answer = try await host.connect(phone, at: address)
        #expect(answer.0 != nil, "\(LocalAddresses.isTailscale(address) ? "the Tailscale address" : "another address")")
    }

    @Test func anUnpairedDeviceIsRefused() async throws {
        let host = try await TestHost(paired: [try DeviceIdentity()])
        #expect(try await host.connect(DeviceIdentity()).0 == nil)
    }

    @Test func aRevokedDeviceIsCutOffAndRefused() async throws {
        let phone = try DeviceIdentity()
        let host = try await TestHost(paired: [phone])
        let first = try await host.connect(phone)
        #expect(first.0 != nil)
        host.server.revoke(phone.fingerprint)
        #expect(await host.ends.first { _ in true } == .bye(.ended))
        #expect(try await host.connect(phone).0 == nil)
    }

    @Test func aMacWithAnotherKeyIsRefused() async throws {
        let phone = try DeviceIdentity()
        let host = try await TestHost(paired: [phone])
        #expect(try await host.connect(phone, expecting: DeviceIdentity().fingerprint).0 == nil)
    }

    @Test func theCodePairsOnePhoneOnce() async throws {
        let host = try await TestHost()
        let offer = host.server.openPairing()
        let phone = try DeviceIdentity()
        #expect(try await host.connect(phone, code: offer.code).0 != nil)
        #expect(try await host.connect(DeviceIdentity(), code: offer.code).0 == nil)
        #expect(try await host.connect(phone).0 != nil)
    }

    @Test func pairingNeedsTheRightCode() async throws {
        let host = try await TestHost()
        _ = host.server.openPairing()
        let phone = try DeviceIdentity()
        #expect(try await host.connect(phone, code: Data(count: 16)).0 == nil)
        host.server.closePairing()
        #expect(try await host.connect(phone).0 == nil)
    }

    /// While pairing is open a stranger passes TLS, so the host itself has to ignore what it sends.
    @Test func aStrangersInputNeverArrives() async throws {
        let phone = try DeviceIdentity(), stranger = try DeviceIdentity()
        let host = try await TestHost(paired: [phone])
        _ = host.server.openPairing()
        let queue = DispatchQueue(label: "stranger")
        let key = host.identity.fingerprint
        let link = Link(
            NWConnection(
                to: HostConnector.address("127.0.0.1", port: host.port), using: try tlsParameters(stranger, queue: queue) { $0 == key }),
            queue: queue)
        let (ends, end) = AsyncStream.makeStream(of: LinkEnd.self)
        link.onEnd = { end.yield($0) }
        link.onReady = {
            $0.send(.hello(version: 0, role: .client, name: "Stranger"))
            $0.send(.text("rm"))
        }
        link.start()
        #expect(await ends.first { _ in true } == .bye(.protocolError))
        // The first message the host passes on is the paired phone's, not the stranger's.
        let paired = try await host.connect(phone)
        try #require(paired.0).send(.key(usage: 4, state: .down))
        #expect(await host.messages.first { _ in true } == .key(usage: 4, state: .down))
    }

    @Test func aNewSessionReplacesTheOld() async throws {
        let phone = try DeviceIdentity()
        let host = try await TestHost(paired: [phone])
        let old = try await host.connect(phone)
        let new = try await host.connect(phone)
        old.0?.send(.text("old"))
        try #require(new.0).send(.text("new"))
        #expect(await host.messages.first { _ in true } == .text("new"))
    }

    /// A dead address beside a good one must not end the try, and two good ones must not become two sessions.
    @Test func theFirstAddressToAnswerIsUsedOnce() async throws {
        let phone = try DeviceIdentity()
        let host = try await TestHost(paired: [phone])
        let here = HostConnector.address("127.0.0.1", port: host.port)
        let (link, attempt) = try await host.connect(phone, alsoTrying: [HostConnector.address("127.0.0.1", port: 1), here])
        try #require(link).send(.text("one"))
        #expect(await host.messages.first { _ in true } == .text("one"))
        #expect(await host.links.first { _ in true } != nil)
        attempt.cancel()
        // A second session would have ended as replaced, not by the phone.
        #expect(await host.ends.first { _ in true } == .bye(.ended))
    }

    @Test func largeFramesArriveWhole() async throws {
        let phone = try DeviceIdentity()
        let host = try await TestHost(paired: [phone])
        let open = try await host.connect(phone)
        let units = Data((0..<3_000_000).map { UInt8(truncatingIfNeeded: $0 &* 31) })
        let frame = Message.videoFrame(VideoFrame(stream: 1, number: 1, captured: 1, isKeyframe: true, units: units))
        try #require(open.0).send(frame)
        #expect(await host.messages.first { _ in true } == frame)
    }
}

@Test func theClockOffsetComesFromTheQuickestPing() throws {
    var clock = ClockOffset()
    let ms: UInt64 = 1_000_000
    // The other clock is 1000 ms ahead. The first ping was held up 80 ms on the way back only.
    clock.add(sent: 0, received: 1002 * ms, replied: 1002 * ms, arrived: 84 * ms)
    clock.add(sent: 100 * ms, received: 1102 * ms, replied: 1103 * ms, arrived: 105 * ms)
    #expect(abs(try #require(clock.roundTripMilliseconds) - 4) < 0.001)
    #expect(abs(try #require(clock.age(of: 1200 * ms, now: 230 * ms)) - 30) < 0.001)
}
