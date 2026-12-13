//
//  HTTPTrustResult.swift
//
//  Created by Waqar Malik on 12/12/26.
//

#if canImport(Security) && canImport(CryptoKit)
import Foundation
@preconcurrency import Security

/// The result of checking a server's certificate chain against an ``HTTPPinningPolicy``.
///
/// ```swift
/// let result = policy.evaluate(trust, forHost: "api.example.com")
/// guard result.isAccepted else {
///   log("\(result)")  // "api.example.com: no matching pin; presented sha256/…, sha256/…"
///   return
/// }
/// ```
///
/// It holds no secrets: hosts and public key pins can be logged as they are.
public struct HTTPTrustResult: Sendable, Hashable {
  /// How the check ended.
  public enum Outcome: Sendable, Hashable {
    /// The system validated the chain. For a pinned host, `matchedPin` is the first pin in the chain,
    /// from the leaf, that matched; for a host under ``HTTPPinningPolicy/Rule/systemValidation`` it is `nil`.
    case accepted(matchedPin: HTTPPublicKeyPin?)

    /// The host's rule is ``HTTPPinningPolicy/Rule/reject``. The chain was not validated.
    case hostRejected

    /// The system rejected the chain, for example because a certificate expired, the host name does
    /// not match, or the root is not trusted. `code` is the Security framework's `OSStatus`, such as
    /// `errSecCertificateExpired`.
    case systemValidationFailed(code: Int)

    /// The server presented no certificates.
    case emptyChain

    /// The system validated the chain, but no public key in it matches the host's pins. The server's
    /// key changed, or the connection is being intercepted; ``HTTPTrustResult/presentedPins`` shows
    /// which keys it presented.
    case noMatchingPin
  }

  /// The host checked, lowercased and without a trailing dot.
  public let host: String

  /// The rule the policy applied to ``host``.
  public let rule: HTTPPinningPolicy.Rule

  /// How the check ended.
  public let outcome: Outcome

  /// The pins of the certificates in the chain, leaf first. Certificates whose key type is not
  /// supported are left out. Empty for ``Outcome/emptyChain``.
  public let presentedPins: [HTTPPublicKeyPin]

  /// Whether the connection may go ahead.
  public var isAccepted: Bool {
    if case .accepted = outcome {
      return true
    }
    return false
  }
}

extension HTTPTrustResult: CustomStringConvertible {
  /// A line for logs, such as `api.example.com: accepted, matched sha256/…` or
  /// `api.example.com: no matching pin; presented sha256/…, sha256/…`.
  public var description: String {
    let summary = switch outcome {
    case .accepted(let pin?):
      "accepted, matched \(pin)"
    case .accepted(nil):
      "accepted by system validation"
    case .hostRejected:
      "host not allowed"
    case .systemValidationFailed(let code):
      "system validation failed (OSStatus \(code))"
    case .emptyChain:
      "no certificates presented"
    case .noMatchingPin:
      "no matching pin"
    }
    guard !isAccepted, !presentedPins.isEmpty else {
      return "\(host): \(summary)"
    }
    return "\(host): \(summary); presented \(presentedPins.map(\.description).joined(separator: ", "))"
  }
}
/// The error ``HTTPPinningPolicy/validate(_:forHost:)`` throws when a connection must be refused.
///
/// Its ``result`` says why, and its description is the result's log line, such as
/// `api.example.com: no matching pin; presented sha256/…`. It holds no secrets.
public struct HTTPTrustError: LocalizedError, Hashable, Sendable {
  /// The refused check: the host, the rule applied, how it ended and the pins presented.
  public let result: HTTPTrustResult

  /// Creates an error for a refused check.
  /// - Parameter result: The refused check.
  public init(result: HTTPTrustResult) {
    self.result = result
  }

  public var errorDescription: String? {
    description
  }
}

extension HTTPTrustError: CustomStringConvertible {
  /// The result's log line, such as `api.example.com: no matching pin; presented sha256/…`.
  public var description: String {
    result.description
  }
}
#endif
