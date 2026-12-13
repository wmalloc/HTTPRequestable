//
//  HTTPServerTrustEvaluating.swift
//
//  Created by Waqar Malik on 8/29/25.
//

import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

#if canImport(Security)
@preconcurrency import Security

/// Evaluates server trust challenges against a set of certificates.
///
/// Deprecated: use ``HTTPSecurityDelegate`` with an ``HTTPPinningPolicy``, which pins public keys by host
/// and reports each check as an ``HTTPTrustResult``.
@available(*, deprecated, message: "Use HTTPSecurityDelegate(pinningPolicy:) with an HTTPPinningPolicy")
public protocol HTTPServerTrustEvaluating {
  /// Evaluates a server trust challenge using the specified certificates.
  ///
  /// - Parameters:
  ///   - challenge: The server trust challenge to evaluate.
  ///   - certificates: The set of certificates to use for evaluation.
  /// - Returns: A tuple containing the disposition and credential for the challenge.
  func evaluate(challenge: URLAuthenticationChallenge, certificates: Set<SecCertificate>) -> (URLSession.AuthChallengeDisposition, URLCredential?)

  /// Evaluates a server trust challenge asynchronously using the specified certificates.
  ///
  /// - Parameters:
  ///   - challenge: The server trust challenge to evaluate.
  ///   - certificates: The set of certificates to use for evaluation.
  ///   - completion: A closure to call with the disposition and credential for the challenge.
  func evaluate(challenge: URLAuthenticationChallenge, certificates: Set<SecCertificate>, completion: @escaping (URLSession.AuthChallengeDisposition, URLCredential?) -> Void)

  /// Accepts a server trust challenge without validation.
  ///
  /// - Warning: This disables TLS validation for the connection and exposes it to man-in-the-middle
  ///   attacks. Do not use it outside of local debugging.
  ///
  /// - Parameters:
  ///   - challenge: The server trust challenge to accept.
  ///   - certificates: The set of certificates to use for evaluation.
  /// - Returns: A tuple containing the disposition and credential for the challenge.
  @available(*, deprecated, message: "Accepts any server trust without validation, which allows man-in-the-middle attacks. Use evaluate(challenge:certificates:) instead.")
  func accept(challenge: URLAuthenticationChallenge, certificates: Set<SecCertificate>) -> (URLSession.AuthChallengeDisposition, URLCredential?)

  /// Evaluates a server trust object using the specified certificates.
  ///
  /// - Parameters:
  ///   - trust: The server trust object to evaluate.
  ///   - certificates: The set of certificates to use for evaluation.
  /// - Throws: A `TrustError` if the evaluation fails.
  func evaluate(trust: SecTrust, certificates: Set<SecCertificate>) throws(TrustError)
}

@available(*, deprecated, message: "Use HTTPSecurityDelegate(pinningPolicy:) with an HTTPPinningPolicy")
public extension HTTPServerTrustEvaluating {
  /// Default implementation for evaluating a server trust challenge.
  func evaluate(challenge: URLAuthenticationChallenge, certificates: Set<SecCertificate>) -> (URLSession.AuthChallengeDisposition, URLCredential?) {
    guard let trust = challenge.protectionSpace.serverTrust else {
      return (.cancelAuthenticationChallenge, nil)
    }
    do {
      try evaluate(trust: trust, certificates: certificates)
      return (.useCredential, URLCredential(trust: trust))
    } catch {
      return (.cancelAuthenticationChallenge, nil)
    }
  }

  /// Default implementation for evaluating a server trust challenge asynchronously.
  func evaluate(challenge: URLAuthenticationChallenge, certificates: Set<SecCertificate>, completion: @escaping (URLSession.AuthChallengeDisposition, URLCredential?) -> Void) {
    let result = evaluate(challenge: challenge, certificates: certificates)
    completion(result.0, result.1)
  }

  /// Default implementation for accepting a server trust challenge without validation.
  @available(*, deprecated, message: "Accepts any server trust without validation, which allows man-in-the-middle attacks. Use evaluate(challenge:certificates:) instead.")
  func accept(challenge: URLAuthenticationChallenge, certificates: Set<SecCertificate>) -> (URLSession.AuthChallengeDisposition, URLCredential?) {
    guard let trust = challenge.protectionSpace.serverTrust else {
      return (.cancelAuthenticationChallenge, nil)
    }
    let exceptions = SecTrustCopyExceptions(trust)
    SecTrustSetExceptions(trust, exceptions)
    let credential = URLCredential(trust: trust)
    return (.useCredential, credential)
  }

  /// Default implementation for evaluating a server trust object.
  ///
  /// This method validates that the public keys from the server's trust object
  /// match at least one of the provided certificate public keys.
  ///
  /// - Parameters:
  ///   - trust: The server trust object to evaluate.
  ///   - certificates: The set of certificates to use for evaluation.
  /// - Throws: A `TrustError` if the evaluation fails:
  ///   - `.certificateNotFound` if the trust object contains no certificates
  ///   - `.certificatesDoNotMatch` if none of the public keys match
  func evaluate(trust: SecTrust, certificates: Set<SecCertificate>) throws(TrustError) {
    // Validate the chain with the system first (expiry, hostname, trusted root). Pinning alone is not
    // enough: public keys are public, so an attacker can include a pinned certificate in the chain
    // they present. After evaluation the chain is the one the system built and validated.
    var evaluationError: CFError?
    guard SecTrustEvaluateWithError(trust, &evaluationError) else {
      throw .evaluationFailed
    }

    guard let trustCertificates = trust.certificates else {
      throw .certificateNotFound
    }

    let certificateKeys = Set(certificates.publicKeysData)
    let trustCertificateKeys = Set(trustCertificates.publicKeysData)

    // Validate that at least one public key matches
    guard !trustCertificateKeys.isDisjoint(with: certificateKeys) else {
      throw .certificatesDoNotMatch
    }
  }
}
#endif
