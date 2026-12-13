//
//  HTTPPinningPolicy.swift
//
//  Created by Waqar Malik on 12/12/26.
//

#if canImport(Security) && canImport(CryptoKit)
import Foundation
@preconcurrency import Security

/// Public key pins by host, so each server can have its own keys.
///
/// ```swift
/// let policy = HTTPPinningPolicy([
///   "api.example.com": ["<primary pin>", "<backup pin>"],
///   "upload.example.com": ["<upload pin>", "<backup pin>"]
/// ], includingSubdomainsOf: [
///   "cdn.example.net": ["<cdn pin>", "<cdn backup pin>"]
/// ])
/// let delegate = HTTPSecurityDelegate(pinningPolicy: policy)
/// ```
///
/// For a connection, the most specific entry for its host applies: an exact host in `hostPins`, then the
/// longest domain in `domainPins` the host is or is under, then ``otherHosts``. The system validates the
/// certificate chain first (expiry, hostname and a trusted root); a pinned host is then accepted only
/// when the public key of at least one certificate in the validated chain matches one of its pins.
///
/// Hosts are compared ignoring case and a trailing dot, so `API.example.com.` is `api.example.com`.
/// Give every host a backup pin, such as the key of the next certificate or of an intermediate CA, so a
/// certificate can be replaced without shipping an update first.
public struct HTTPPinningPolicy: Sendable, Hashable {
  /// What a connection to a host must satisfy.
  public enum Rule: Sendable, Hashable {
    /// The system's validation only, with no pins.
    case systemValidation
    /// The connection is refused.
    case reject
    /// The system's validation, and a public key in the chain must match one of the pins. An empty set
    /// refuses every connection.
    case pinned(Set<HTTPPublicKeyPin>)
  }

  /// Pins for exact hosts, with hosts lowercased and without a trailing dot.
  public let hostPins: [String: Set<HTTPPublicKeyPin>]

  /// Pins for domains and all their subdomains, with domains lowercased and without a trailing dot.
  public let domainPins: [String: Set<HTTPPublicKeyPin>]

  /// The rule for hosts in neither `hostPins` nor `domainPins`.
  public let otherHosts: Rule

  /// Creates a policy.
  ///
  /// - Parameters:
  ///   - hostPins: Pins for exact hosts. `api.example.com` does not cover `www.api.example.com`.
  ///   - domainPins: Pins for domains and all their subdomains: `example.com` covers `example.com`
  ///     and `api.example.com`, but not `badexample.com`. Defaults to none.
  ///   - otherHosts: The rule for hosts not listed. Defaults to ``Rule/systemValidation``; use
  ///     ``Rule/reject`` when the app must only connect to pinned hosts.
  public init(_ hostPins: [String: Set<HTTPPublicKeyPin>],
              includingSubdomainsOf domainPins: [String: Set<HTTPPublicKeyPin>] = [:],
              otherHosts: Rule = .systemValidation) {
    self.hostPins = Self.normalized(hostPins)
    self.domainPins = Self.normalized(domainPins)
    self.otherHosts = otherHosts
  }

  /// Creates the policy that applies `pinning`'s pins to its hosts, or to every host when it names none.
  ///
  /// Pins that are not valid base64 SHA-256 hashes are left out. They could never match, so a host
  /// left with no valid pins refuses every connection, as before.
  public init(_ pinning: HTTPPublicKeyPinning) {
    let pins = Set(pinning.publicKeyHashes.compactMap(HTTPPublicKeyPin.init))
    guard let hosts = pinning.hosts else {
      self.init([:], otherHosts: .pinned(pins))
      return
    }
    let table = Dictionary(hosts.map { ($0, pins) }, uniquingKeysWith: { $0.union($1) })
    if pinning.includesSubdomains {
      self.init([:], includingSubdomainsOf: table)
    } else {
      self.init(table)
    }
  }

  /// The rule for connections to `host`.
  public func rule(forHost host: String) -> Rule {
    let host = Self.normalizedHost(host)
    if let pins = hostPins[host] {
      return .pinned(pins)
    }
    let domain = domainPins.keys
      .filter { host == $0 || host.hasSuffix("." + $0) }
      .max { $0.count < $1.count }
    if let domain, let pins = domainPins[domain] {
      return .pinned(pins)
    }
    return otherHosts
  }

  /// Validates `trust` for a connection to `host` under the host's rule.
  ///
  /// - Throws: `.evaluationFailed` when the system rejects the chain, `.certificateNotFound` when the
  ///   chain is empty, and `.certificatesDoNotMatch` when no public key in it matches the host's pins or
  ///   the host's rule is ``Rule/reject``.
  public func evaluate(_ trust: SecTrust, forHost host: String) throws(TrustError) {
    let rule = rule(forHost: host)
    if rule == .reject {
      throw .certificatesDoNotMatch
    }
    var evaluationError: CFError?
    guard SecTrustEvaluateWithError(trust, &evaluationError) else {
      throw .evaluationFailed
    }
    guard case .pinned(let pins) = rule else {
      return
    }
    guard let chain = trust.certificates, !chain.isEmpty else {
      throw .certificateNotFound
    }
    guard chain.contains(where: { HTTPPublicKeyPin(certificate: $0).map(pins.contains) ?? false }) else {
      throw .certificatesDoNotMatch
    }
  }

  /// `host` lowercased and without a trailing dot.
  static func normalizedHost(_ host: String) -> String {
    var host = host.lowercased()
    if host.hasSuffix(".") {
      host.removeLast()
    }
    return host
  }

  private static func normalized(_ pins: [String: Set<HTTPPublicKeyPin>]) -> [String: Set<HTTPPublicKeyPin>] {
    Dictionary(pins.map { (normalizedHost($0.key), $0.value) }, uniquingKeysWith: { $0.union($1) })
  }
}
#endif
