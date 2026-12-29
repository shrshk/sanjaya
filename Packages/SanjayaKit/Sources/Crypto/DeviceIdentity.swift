import CryptoKit
import Foundation
import Security

/// The SHA-256 of a device's public key. This is what gets pinned.
public struct Fingerprint: Hashable, Codable, Sendable {
    public let bytes: Data

    public init?(_ bytes: Data) {
        guard bytes.count == 32 else { return nil }
        self.bytes = bytes
    }

    init(publicKey: P256.Signing.PublicKey) { bytes = Data(SHA256.hash(data: publicKey.x963Representation)) }

    /// Nil unless the certificate holds a P-256 key.
    public init?(_ certificate: SecCertificate) {
        guard let key = SecCertificateCopyKey(certificate),
              let raw = SecKeyCopyExternalRepresentation(key, nil) as Data?,
              let parsed = try? P256.Signing.PublicKey(x963Representation: raw) else { return nil }
        self.init(publicKey: parsed)
    }

    /// Four groups for a person to compare.
    public var short: String {
        let hex = bytes.prefix(8).map { String(format: "%02x", $0) }.joined()
        return stride(from: 0, to: 16, by: 4).map { String(hex.dropFirst($0).prefix(4)) }.joined(separator: " ")
    }
}

public struct IdentityError: Error {
    public let step: String
    public init(step: String) { self.step = step }
}

/// This device's own key, wrapped in a self-signed certificate because TLS carries keys that way.
/// Nothing in the certificate is trusted except the key, which the other device has pinned.
public struct DeviceIdentity: @unchecked Sendable {
    public let fingerprint: Fingerprint
    public let identity: SecIdentity

    public init() throws { try self.init(privateKey: P256.Signing.PrivateKey()) }

    init(privateKey: P256.Signing.PrivateKey) throws {
        fingerprint = Fingerprint(publicKey: privateKey.publicKey)
        let attributes: [CFString: Any] = [
            kSecAttrKeyType: kSecAttrKeyTypeECSECPrimeRandom, kSecAttrKeyClass: kSecAttrKeyClassPrivate,
            kSecAttrKeySizeInBits: 256,
        ]
        guard let key = SecKeyCreateWithData(privateKey.x963Representation as CFData, attributes as CFDictionary, nil) else {
            throw IdentityError(step: "key")
        }
        guard let certificate = SecCertificateCreateWithData(nil, try SelfSigned.certificate(for: privateKey) as CFData) else {
            throw IdentityError(step: "certificate")
        }
        guard let identity = SecIdentityCreate(nil, certificate, key) else { throw IdentityError(step: "identity") }
        self.identity = identity
    }

    /// The key kept in this device's keychain, made on first use. It is never synced.
    public static func stored(in keychain: KeychainItem) throws -> DeviceIdentity {
        if let saved = try keychain.read() {
            return try DeviceIdentity(privateKey: P256.Signing.PrivateKey(rawRepresentation: saved))
        }
        let key = P256.Signing.PrivateKey()
        try keychain.write(key.rawRepresentation)
        return try DeviceIdentity(privateKey: key)
    }
}

/// The smallest X.509 certificate that holds a P-256 key.
private enum SelfSigned {
    static func certificate(for key: P256.Signing.PrivateKey) throws -> Data {
        let ecdsaWithSHA256 = sequence(tag(0x06, [0x2A, 0x86, 0x48, 0xCE, 0x3D, 0x04, 0x03, 0x02]))
        let commonName = tag(0x06, [0x55, 0x04, 0x03])
        let name = sequence(tag(0x31, sequence(commonName + tag(0x0C, Array("Sanjaya".utf8)))))
        let validity = sequence(tag(0x17, Array("200101000000Z".utf8)) + tag(0x17, Array("491231235959Z".utf8)))
        let body = sequence(
            tag(0xA0, tag(0x02, [2])) + tag(0x02, [1]) + ecdsaWithSHA256 + name + validity + name
                + Array(key.publicKey.derRepresentation))
        let signature = try key.signature(for: Data(body)).derRepresentation
        return Data(sequence(body + ecdsaWithSHA256 + tag(0x03, [0] + Array(signature))))
    }

    private static func sequence(_ content: [UInt8]) -> [UInt8] { tag(0x30, content) }

    private static func tag(_ tag: UInt8, _ content: [UInt8]) -> [UInt8] {
        let count = content.count
        let length: [UInt8] = count < 128 ? [UInt8(count)]
            : count < 256 ? [0x81, UInt8(count)] : [0x82, UInt8(count >> 8), UInt8(count & 0xFF)]
        return [tag] + length + content
    }
}
