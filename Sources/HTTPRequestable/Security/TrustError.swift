//
//  TrustError.swift
//
//  Created by Waqar Malik on 9/6/25.
//

import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

/// An enumeration representing errors that can occur during trust evaluation.
///
/// `TrustError` is used to indicate specific issues encountered when working with
/// certificates and trust validation. These errors can be used to diagnose and handle
/// trust-related failures in a secure communication process.
///
/// Deprecated: ``HTTPPinningPolicy/evaluate(_:forHost:)`` returns an ``HTTPTrustResult`` instead, whose
/// ``HTTPTrustResult/Outcome`` tells a refused host from a key that doesn't match and keeps the system's
/// reason for rejecting a chain.
@available(*, deprecated, message: "Use HTTPPinningPolicy.evaluate(_:forHost:), which returns an HTTPTrustResult")
public enum TrustError: Error {
  /// Indicates that a required certificate could not be found.
  ///
  /// This error may occur when attempting to locate a certificate in a bundle or
  /// during a trust evaluation process.
  case certificateNotFound

  /// The system could not validate the server's certificate chain.
  case evaluationFailed

  /// Indicates that the provided certificates do not match the expected values.
  ///
  /// This error may occur when validating a certificate chain or comparing certificates
  /// for equality.
  case certificatesDoNotMatch
}
