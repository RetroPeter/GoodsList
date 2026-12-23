import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
#if canImport(CryptoKit)
import CryptoKit
#endif

/// A certificate iOS does not trust (e.g. self-signed) that a server presented.
struct ServerCert: Equatable {
    /// `host:port`; trust is kept per endpoint.
    let endpoint: String
    /// SHA-256 of the certificate, uppercase hex with `:`.
    let fingerprint: String
    let subject: String
    /// The fingerprint trusted for `endpoint` so far: the certificate changed.
    let previous: String?
}

/// Trust on first use for self-signed servers in the local network, as in the Android app:
/// a certificate the system trusts is always accepted, any other one only when its
/// fingerprint is the one the user trusted for that endpoint. Never trusts everything.
final class CertTrust: @unchecked Sendable {
    static let shared = CertTrust()

    /// How the system reports a certificate it does not trust.
    static let failures: Set<URLError.Code> = [
        .serverCertificateUntrusted, .serverCertificateHasBadDate,
        .serverCertificateHasUnknownRoot, .serverCertificateNotYetValid,
    ]

    private let defaults: UserDefaults
    private let lock = NSLock()
    private var refused: [String: ServerCert] = [:]

    init(defaults: UserDefaults = .standard) { self.defaults = defaults }

    static func endpoint(host: String, port: Int) -> String { "\(host.lowercased()):\(port)" }

    private static func key(_ endpoint: String) -> String { "cert:" + endpoint }

    /// Whether the user trusted this certificate; otherwise it is kept for the question.
    func accepts(endpoint: String, fingerprint: String, subject: String) -> Bool {
        let trusted = defaults.string(forKey: Self.key(endpoint))
        let accepted = trusted == fingerprint
        lock.withLock {
            refused[endpoint] = accepted ? nil
                : ServerCert(endpoint: endpoint, fingerprint: fingerprint, subject: subject, previous: trusted)
        }
        return accepted
    }

    /// The certificate last refused for this address.
    func refusedCert(for url: URL?) -> ServerCert? {
        guard let url, let host = url.host else { return nil }
        let endpoint = Self.endpoint(host: host, port: url.port ?? 443)
        return lock.withLock { refused[endpoint] }
    }

    func trust(_ cert: ServerCert) { defaults.set(cert.fingerprint, forKey: Self.key(cert.endpoint)) }

    #if canImport(CryptoKit)
    static func fingerprint(_ certificate: Data) -> String {
        SHA256.hash(data: certificate).map { String(format: "%02X", $0) }.joined(separator: ":")
    }
    #endif
}
