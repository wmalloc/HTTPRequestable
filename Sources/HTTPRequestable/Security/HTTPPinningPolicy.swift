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

  /// Checks `trust` for a connection to `host` under the host's rule.
  ///
  /// The host's rule is applied first: a host under ``Rule/reject`` is refused without validating the
  /// chain. Otherwise the system validates the chain, and for a pinned host a public key in the validated
  /// chain must then match one of its pins.
  ///
  /// - Important: Allow the connection only when the result's ``HTTPTrustResult/isAccepted`` is `true`.
  ///   ``HTTPSecurityDelegate`` does this for you; call this yourself only in your own trust handling, and
  ///   prefer ``validate(_:forHost:)``, which throws instead, so a forgotten check cannot let a
  ///   connection through.
  /// - Parameters:
  ///   - trust: The server's trust, from the challenge's `protectionSpace.serverTrust`.
  ///   - host: The host connected to.
  /// - Returns: The rule applied, how the check ended, and the pins the server presented.
  public func evaluate(_ trust: SecTrust, forHost host: String) -> HTTPTrustResult {
    let rule = rule(forHost: host)
    let host = Self.normalizedHost(host)
    func result(_ outcome: HTTPTrustResult.Outcome, _ chain: [SecCertificate]) -> HTTPTrustResult {
      HTTPTrustResult(host: host, rule: rule, outcome: outcome,
                      presentedPins: chain.compactMap(HTTPPublicKeyPin.init(certificate:)))
    }

    if rule == .reject {
      return result(.hostRejected, trust.certificates ?? [])
    }
    var evaluationError: CFError?
    let isValid = SecTrustEvaluateWithError(trust, &evaluationError)
    let chain = trust.certificates ?? []
    guard isValid else {
      return result(.systemValidationFailed(code: evaluationError.map(CFErrorGetCode) ?? Int(errSecNotTrusted)), chain)
    }
    guard case .pinned(let pins) = rule else {
      return result(.accepted(matchedPin: nil), chain)
    }
    guard !chain.isEmpty else {
      return result(.emptyChain, chain)
    }
    let presented = chain.compactMap(HTTPPublicKeyPin.init(certificate:))
    guard let match = presented.first(where: pins.contains) else {
      return result(.noMatchingPin, chain)
    }
    return result(.accepted(matchedPin: match), chain)
  }

  /// The result for a challenge to `host` that carries no server trust: refused, as ``HTTPTrustResult/Outcome/hostRejected``
  /// when the host's rule is ``Rule/reject`` and ``HTTPTrustResult/Outcome/emptyChain`` otherwise.
  func evaluateMissingTrust(forHost host: String) -> HTTPTrustResult {
    let rule = rule(forHost: host)
    return HTTPTrustResult(host: Self.normalizedHost(host), rule: rule,
                           outcome: rule == .reject ? .hostRejected : .emptyChain, presentedPins: [])
  }

  /// Checks `trust` for a connection to `host`, and throws unless the connection may go ahead.
  ///
  /// The same check as ``evaluate(_:forHost:)``, for your own trust handling where refusing must not depend
  /// on remembering to read a result:
  ///
  /// ```swift
  /// do {
  ///   try policy.validate(trust, forHost: host)
  ///   completionHandler(.useCredential, URLCredential(trust: trust))
  /// } catch {
  ///   logger.error("\(error, privacy: .public)")  // api.example.com: no matching pin; presented sha256/…
  ///   completionHandler(.cancelAuthenticationChallenge, nil)
  /// }
  /// ```
  ///
  /// - Parameters:
  ///   - trust: The server's trust, from the challenge's `protectionSpace.serverTrust`.
  ///   - host: The host connected to.
  /// - Returns: The result, whose ``HTTPTrustResult/outcome`` is ``HTTPTrustResult/Outcome/accepted(matchedPin:)``.
  /// - Throws: ``HTTPTrustError``, carrying the full result, when the connection must be refused.
  @discardableResult
  public func validate(_ trust: SecTrust, forHost host: String) throws(HTTPTrustError) -> HTTPTrustResult {
    let result = evaluate(trust, forHost: host)
    guard result.isAccepted else {
      throw HTTPTrustError(result: result)
    }
    return result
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
