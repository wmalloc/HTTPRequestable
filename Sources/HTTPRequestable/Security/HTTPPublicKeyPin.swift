//
//  HTTPPublicKeyPin.swift
//
//  Created by Waqar Malik on 12/12/26.
//

#if canImport(Security) && canImport(CryptoKit)
import CryptoKit
import Foundation
@preconcurrency import Security

/// One public key pin: the SHA-256 hash of a certificate's DER encoded `SubjectPublicKeyInfo`.
///
/// Create one from the base64 encoded hash that `openssl` and most pinning tools print, with or without
/// a `sha256/` prefix. Pins are written as hashes, so the app ships no certificates:
///
/// ```sh
/// openssl x509 -in cert.pem -pubkey -noout | openssl pkey -pubin -outform der \
///   | openssl dgst -sha256 -binary | base64
/// ```
///
/// ```swift
/// let pin = HTTPPublicKeyPin(configuration.pin)  // nil when it isn't a valid pin
/// let literal: HTTPPublicKeyPin = "sha256/LxpGyHQz+lJx1MwgSvOeNq/n1gW/kPEqMibyLAvUOiM="
/// ```
///
/// A pin is checked when it is created, so a typo fails there instead of silently matching nothing.
///
/// Supported key types are RSA of 2048 bits or more and EC on P-256, P-384 and P-521. A certificate with
/// any other key, including a smaller RSA key, never matches a pin.
public struct HTTPPublicKeyPin: Hashable, Sendable {
  /// The 32-byte SHA-256 hash of the `SubjectPublicKeyInfo`.
  public let sha256: Data

  /// Creates a pin from its base64 encoded SHA-256 hash.
  ///
  /// - Parameter base64EncodedHash: The hash, such as `LxpGyHQz+lJx1MwgSvOeNq/n1gW/kPEqMibyLAvUOiM=`.
  ///   A `sha256/` prefix, in any case, and surrounding whitespace are ignored.
  /// - Returns: `nil` when the string is not base64 or does not decode to 32 bytes.
  public init?(_ base64EncodedHash: String) {
    var value = base64EncodedHash.trimmingCharacters(in: .whitespacesAndNewlines)
    if value.lowercased().hasPrefix("sha256/") {
      value.removeFirst("sha256/".count)
    }
    guard let hash = Data(base64Encoded: value), hash.count == 32 else {
      return nil
    }
    self.sha256 = hash
  }

  /// The pin for a certificate's public key, used to check the chain a server presents.
  /// `nil` when the key type is not supported.
  init?(certificate: SecCertificate) {
    guard let key = SecCertificateCopyKey(certificate) else {
      return nil
    }
    self.init(publicKey: key)
  }

  /// The pin for `publicKey`: the SHA-256 of its `SubjectPublicKeyInfo`, or `nil` when its type is not
  /// supported; see `SecKey.subjectPublicKeyInfo`.
  init?(publicKey: SecKey) {
    guard let subjectPublicKeyInfo = publicKey.subjectPublicKeyInfo else {
      return nil
    }
    self.sha256 = Data(SHA256.hash(data: subjectPublicKeyInfo))
  }

  /// The base64 encoded hash, as `openssl` prints it.
  public var base64EncodedHash: String {
    sha256.base64EncodedString()
  }
}

extension HTTPPublicKeyPin: CustomStringConvertible {
  /// `sha256/` followed by the base64 encoded hash.
  public var description: String {
    "sha256/\(base64EncodedHash)"
  }
}

extension HTTPPublicKeyPin: ExpressibleByStringLiteral {
  /// Creates a pin from a base64 encoded hash written in source.
  ///
  /// - Important: Traps when the literal is not a valid pin, so a typo is caught the first time the
  ///   code runs. Use ``init(_:)`` for pins that are not literals, such as ones from configuration.
  public init(stringLiteral value: String) {
    guard let pin = Self(value) else {
      preconditionFailure("Invalid public key pin \"\(value)\": expected a base64 encoded SHA-256 hash (44 characters)")
    }
    self = pin
  }
}
#endif
