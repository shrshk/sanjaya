import Foundation
import Network
import SanjayaCrypto
import Security

/// TLS 1.3 where each side shows its own key and `accepts` alone decides about the other's. No certificate authority, no
/// host name and no date has a say.
func tlsParameters(
    _ identity: DeviceIdentity, queue: DispatchQueue, accepts: @escaping @Sendable (Fingerprint) -> Bool
) throws -> NWParameters {
    let tls = NWProtocolTLS.Options()
    let options = tls.securityProtocolOptions
    guard let local = sec_identity_create(identity.identity) else { throw IdentityError(step: "sec_identity") }
    sec_protocol_options_set_local_identity(options, local)
    sec_protocol_options_set_min_tls_protocol_version(options, .TLSv13)
    sec_protocol_options_set_max_tls_protocol_version(options, .TLSv13)
    sec_protocol_options_set_peer_authentication_required(options, true)
    // A resumed session would skip the check below, and a revoked phone could come back with one.
    sec_protocol_options_set_tls_resumption_enabled(options, false)
    sec_protocol_options_set_tls_tickets_enabled(options, false)
    sec_protocol_options_set_verify_block(options, { _, trust, complete in
        let chain = SecTrustCopyCertificateChain(sec_trust_copy_ref(trust).takeRetainedValue()) as? [SecCertificate]
        complete(chain?.first.flatMap { Fingerprint($0) }.map(accepts) ?? false)
    }, queue)
    let tcp = NWProtocolTCP.Options()
    tcp.noDelay = true
    tcp.connectionTimeout = 5
    tcp.enableKeepalive = true
    tcp.keepaliveIdle = 5
    let parameters = NWParameters(tls: tls, tcp: tcp)
    parameters.serviceClass = .interactiveVideo
    return parameters
}

extension NWConnection {
    /// The key the other side proved it holds. Only set once the connection is ready.
    var peerFingerprint: Fingerprint? {
        guard let metadata = metadata(definition: NWProtocolTLS.definition) as? NWProtocolTLS.Metadata else { return nil }
        var found: Fingerprint?
        _ = sec_protocol_metadata_access_peer_certificate_chain(metadata.securityProtocolMetadata) { certificate in
            if found == nil { found = Fingerprint(sec_certificate_copy_ref(certificate).takeRetainedValue()) }
        }
        return found
    }
}
