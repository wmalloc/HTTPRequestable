//
//  HTTPPublicKeyPinning.swift
//
//  Created by Waqar Malik on 11/21/26.
//

#if canImport(Security) && canImport(CryptoKit)
import Foundation
@preconcurrency import Security

/// Public key pins for a set of hosts.
///
/// A pin is the base64 encoded SHA-256 hash of a certificate's DER encoded `SubjectPublicKeyInfo`, the
/// format used by HPKP and most pinning tools. To compute one from a certificate:
///
/// ```sh
/// openssl x509 -in cert.pem -pubkey -noout | openssl pkey -pubin -outform der \
///   | openssl dgst -sha256 -binary | base64
/// ```
///
/// The system validates the certificate chain first (expiry, hostname and a trusted root). The
/// connection is then accepted only when the public key of at least one certificate in the validated
/// chain matches a pin. Include a backup pin, for example the key of your next certificate or of an
/// intermediate CA, so you can rotate certificates without shipping an update first.
///
/// Supported key types are RSA (2048, 3072 and 4096 bits) and EC (P-256, P-384 and P-521). A certificate
/// with any other key never matches.
///
/// Deprecated: write each pin as an ``HTTPPublicKeyPin`` in an ``HTTPPinningPolicy``, which pins by host
/// and is passed with ``HTTPSecurityDelegate/init(redirectPolicy:pinningPolicy:maxResponseSize:delegate:reporter:)``.
@available(*, deprecated, message: "Write pins as HTTPPublicKeyPin values in an HTTPPinningPolicy")
public struct HTTPPublicKeyPinning: Sendable, Hashable {
  /// The pins, as base64 encoded SHA-256 hashes of `SubjectPublicKeyInfo`.
  public let publicKeyHashes: Set<String>

  /// Hosts the pins apply to, or `nil` for every host. Matching is case-insensitive.
  public let hosts: Set<String>?

  /// Whether a pinned host also covers its subdomains, so `example.com` covers `api.example.com`.
  public let includesSubdomains: Bool

  /// - Parameters:
  ///   - publicKeyHashes: The pins. An empty set rejects every connection the pins apply to.
  ///   - hosts: Hosts the pins apply to, or `nil` for every host. Defaults to `nil`.
  ///   - includesSubdomains: Whether pinned hosts cover their subdomains. Defaults to `false`.
  public init(publicKeyHashes: some Sequence<String>, hosts: Set<String>? = nil, includesSubdomains: Bool = false) {
    self.publicKeyHashes = Set(publicKeyHashes)
    self.hosts = hosts.map { Set($0.map { $0.lowercased() }) }
    self.includesSubdomains = includesSubdomains
  }

  /// Pins the public keys of `certificates`, for example ones loaded with `Bundle.certificates`.
  ///
  /// - Parameters:
  ///   - certificates: Certificates whose public keys are pinned.
  ///   - additionalPublicKeyHashes: Further pins, such as backup keys. Defaults to none.
  ///   - hosts: Hosts the pins apply to, or `nil` for every host. Defaults to `nil`.
  ///   - includesSubdomains: Whether pinned hosts cover their subdomains. Defaults to `false`.
  public init(certificates: some Sequence<SecCertificate>, additionalPublicKeyHashes: some Sequence<String> = [String](),
              hosts: Set<String>? = nil, includesSubdomains: Bool = false) {
    let hashes = certificates.compactMap(Self.publicKeyHash(for:))
    self.init(publicKeyHashes: hashes + Array(additionalPublicKeyHashes), hosts: hosts, includesSubdomains: includesSubdomains)
  }

  /// Whether the pins apply to connections to `host`. Hosts are compared ignoring case and a trailing
  /// dot, so `api.example.com.` is `api.example.com`.
  public func applies(toHost host: String) -> Bool {
    guard let hosts else {
      return true
    }
    let host = HTTPPinningPolicy.normalizedHost(host)
    let pinned = hosts.map(HTTPPinningPolicy.normalizedHost)
    if pinned.contains(host) {
      return true
    }
    return includesSubdomains && pinned.contains { host.hasSuffix("." + $0) }
  }

  /// Validates `trust` with the system, then checks that its chain contains a pinned public key.
  ///
  /// - Throws: `.evaluationFailed` when the system rejects the chain, `.certificateNotFound` when the
  ///   chain is empty, and `.certificatesDoNotMatch` when no public key in it is pinned.
  @available(*, deprecated, message: "Use HTTPPinningPolicy(pinning).evaluate(_:forHost:), which returns an HTTPTrustResult")
  public func evaluate(_ trust: SecTrust) throws(TrustError) {
    var evaluationError: CFError?
    guard SecTrustEvaluateWithError(trust, &evaluationError) else {
      throw .evaluationFailed
    }
    guard let chain = trust.certificates, !chain.isEmpty else {
      throw .certificateNotFound
    }
    guard chain.contains(where: { Self.publicKeyHash(for: $0).map(publicKeyHashes.contains) ?? false }) else {
      throw .certificatesDoNotMatch
    }
  }
}

@available(*, deprecated, message: "Write pins as HTTPPublicKeyPin values in an HTTPPinningPolicy")
public extension HTTPPublicKeyPinning {
  /// The pin for `certificate`: the base64 encoded SHA-256 hash of its `SubjectPublicKeyInfo`, or `nil`
  /// when its key type is not supported.
  static func publicKeyHash(for certificate: SecCertificate) -> String? {
    HTTPPublicKeyPin(certificate: certificate)?.base64EncodedHash
  }

  /// The pin for `key`, or `nil` when its type is not supported.
  static func publicKeyHash(for key: SecKey) -> String? {
    HTTPPublicKeyPin(publicKey: key)?.base64EncodedHash
  }
}
#endif
