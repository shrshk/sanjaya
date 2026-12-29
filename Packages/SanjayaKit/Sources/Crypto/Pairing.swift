import Foundation

/// What the Mac's QR code says: who the Mac is, how to reach it, and a code that works once.
public struct PairingPayload: Equatable, Sendable {
    public let host: Fingerprint
    public let code: Data
    public let name: String
    public let port: UInt16
    /// Addresses to try when Bonjour does not find the Mac, such as its Tailscale one.
    public let addresses: [String]

    public init(host: Fingerprint, code: Data, name: String, port: UInt16, addresses: [String]) {
        self.host = host
        self.code = code
        self.name = name
        self.port = port
        self.addresses = addresses
    }

    public var text: String {
        var parts = URLComponents()
        parts.scheme = "sanjaya"
        parts.host = "pair"
        parts.queryItems = [
            URLQueryItem(name: "v", value: "0"), URLQueryItem(name: "k", value: host.bytes.base64EncodedString()),
            URLQueryItem(name: "c", value: code.base64EncodedString()), URLQueryItem(name: "n", value: name),
            URLQueryItem(name: "p", value: String(port)),
        ] + addresses.map { URLQueryItem(name: "a", value: $0) }
        // A bare + in a query is left alone here but read as a space by some parsers.
        return (parts.string ?? "").replacing("+", with: "%2B")
    }

    public init?(_ text: String) {
        guard text.utf8.count < 2000, let parts = URLComponents(string: text), parts.scheme == "sanjaya", parts.host == "pair",
              let items = parts.queryItems else { return nil }
        func value(_ name: String) -> String? { items.first { $0.name == name }?.value }
        guard value("v") == "0",
              let key = value("k").flatMap({ Data(base64Encoded: $0) }), let host = Fingerprint(key),
              let code = value("c").flatMap({ Data(base64Encoded: $0) }), code.count == PairingOffer.codeLength,
              let name = value("n"), !name.isEmpty, let port = value("p").flatMap(UInt16.init), port > 0
        else { return nil }
        self.init(host: host, code: code, name: name, port: port, addresses: items.filter { $0.name == "a" }.compactMap(\.value))
    }
}

/// A code the Mac accepts once, for a short time, and not after a few wrong tries.
public struct PairingOffer: Sendable {
    public static let codeLength = 16
    public static let lifetime: TimeInterval = 300
    static let mostWrongTries = 5

    public let code: Data
    public let expires: Date
    private var wrongTries = 0
    private var used = false

    public init(now: Date = .now) {
        var generator = SystemRandomNumberGenerator()
        code = Data((0..<Self.codeLength).map { _ in UInt8.random(in: .min ... .max, using: &generator) })
        expires = now + Self.lifetime
    }

    public func isOpen(now: Date = .now) -> Bool { !used && wrongTries < Self.mostWrongTries && now < expires }

    /// True once, for the right code while the offer is open.
    public mutating func accept(_ attempt: Data, now: Date = .now) -> Bool {
        guard isOpen(now: now) else { return false }
        // Looks at every byte, so the time taken says nothing about where a guess went wrong.
        let same = attempt.count == code.count && zip(attempt, code).reduce(0) { $0 | ($1.0 ^ $1.1) } == 0
        if same { used = true } else { wrongTries += 1 }
        return same
    }
}

public struct PairedDevice: Codable, Equatable, Identifiable, Sendable {
    public var id: Fingerprint { key }
    public let key: Fingerprint
    public var name: String
    public let added: Date

    public init(key: Fingerprint, name: String, added: Date = .now) {
        self.key = key
        self.name = name
        self.added = added
    }
}
