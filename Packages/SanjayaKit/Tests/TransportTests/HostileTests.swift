import Foundation
import Network
import Testing
import SanjayaCrypto
import SanjayaProtocol
@testable import SanjayaTransport

/// A paired device that goes on sending but never reads what the Mac says.
@Test func aRemovedDeviceThatDoesNotReadIsCutOff() async throws {
    let mac = try DeviceIdentity(), phone = try DeviceIdentity(), box = Box()
    var events = HostServer.Events()
    events.listening = { port in box.set { $0.port = port } }
    events.started = { link, _ in box.set { $0.link = link } }
    events.message = { if case .key = $0 { box.set { $0.keys += 1 } } }
    let server = HostServer(identity: mac, name: "Mac", devices: [PairedDevice(key: phone.fingerprint, name: "Phone")], events: events)
    try server.start(port: 0, advertise: false)
    defer { server.stop() }
    try await until { box.get.port != 0 }
    let queue = DispatchQueue(label: "hostile")
    let raw = NWConnection(
        to: HostConnector.address("127.0.0.1", port: box.get.port), using: try tlsParameters(phone, queue: queue) { $0 == mac.fingerprint })
    raw.start(queue: queue)
    defer { raw.cancel() }
    raw.send(content: Message.hello(version: protocolVersion, role: .client, name: "Phone").encoded(), completion: .idempotent)
    try await until { box.get.link != nil }
    // The picture the phone never reads fills every buffer on the way.
    for number in 0..<40 {
        box.get.link?.send(.videoFrame(VideoFrame(stream: 1, number: UInt32(number), captured: 0, isKeyframe: true, units: Data(count: 1 << 20))))
    }
    try await Task.sleep(for: .milliseconds(500))
    server.revoke(phone.fingerprint)
    try await Task.sleep(for: .milliseconds(1500))
    let before = box.get.keys
    for _ in 0..<20 {
        raw.send(content: Message.key(usage: 4, state: .down).encoded(), completion: .idempotent)
        try await Task.sleep(for: .milliseconds(50))
    }
    #expect(box.get.keys == before, "\(box.get.keys - before) keys were still taken after the removal")
}

private final class Box: @unchecked Sendable {
    struct State { var port: UInt16 = 0, link: Link?, keys = 0 }
    private let lock = NSLock()
    private var state = State()
    var get: State { lock.withLock { state } }
    func set(_ change: (inout State) -> Void) { lock.withLock { change(&state) } }
}

private func until(_ isTrue: () -> Bool) async throws {
    for _ in 0..<500 where !isTrue() { try await Task.sleep(for: .milliseconds(10)) }
    try #require(isTrue())
}
