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
/// Supported key types are RSA (2048, 3072 and 4096 bits) and EC (P-256, P-384 and P-521). A certificate
/// with any other key never matches a pin.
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

  /// The pin for `publicKey`, or `nil` when its type is not supported.
  init?(publicKey: SecKey) {
    guard let attributes = SecKeyCopyAttributes(publicKey) as? [CFString: Any],
          let keyType = attributes[kSecAttrKeyType] as? String,
          let keySize = attributes[kSecAttrKeySizeInBits] as? Int,
          let header = Self.subjectPublicKeyInfoHeader(keyType: keyType, keySize: keySize),
          let keyData = SecKeyCopyExternalRepresentation(publicKey, nil) as Data?
    else {
      return nil
    }
    self.sha256 = Data(SHA256.hash(data: header + keyData))
  }

  /// The base64 encoded hash, as `openssl` prints it.
  public var base64EncodedHash: String {
    sha256.base64EncodedString()
  }
}

extension HTTPPublicKeyPin {
  /// The DER prefix that turns the key's external representation (PKCS #1 for RSA, X9.63 for EC) into
  /// a `SubjectPublicKeyInfo`.
  static func subjectPublicKeyInfoHeader(keyType: String, keySize: Int) -> Data? {
    let family = if keyType == (kSecAttrKeyTypeRSA as String) {
      "RSA"
    } else if keyType == (kSecAttrKeyTypeECSECPrimeRandom as String) {
      "EC"
    } else {
      ""
    }
    return switch (family, keySize) {
    case ("RSA", 2048):
      Data([0x30, 0x82, 0x01, 0x22, 0x30, 0x0D, 0x06, 0x09, 0x2A, 0x86, 0x48, 0x86, 0xF7, 0x0D, 0x01, 0x01,
            0x01, 0x05, 0x00, 0x03, 0x82, 0x01, 0x0F, 0x00])
    case ("RSA", 3072):
      Data([0x30, 0x82, 0x01, 0xA2, 0x30, 0x0D, 0x06, 0x09, 0x2A, 0x86, 0x48, 0x86, 0xF7, 0x0D, 0x01, 0x01,
            0x01, 0x05, 0x00, 0x03, 0x82, 0x01, 0x8F, 0x00])
    case ("RSA", 4096):
      Data([0x30, 0x82, 0x02, 0x22, 0x30, 0x0D, 0x06, 0x09, 0x2A, 0x86, 0x48, 0x86, 0xF7, 0x0D, 0x01, 0x01,
            0x01, 0x05, 0x00, 0x03, 0x82, 0x02, 0x0F, 0x00])
    case ("EC", 256):
      Data([0x30, 0x59, 0x30, 0x13, 0x06, 0x07, 0x2A, 0x86, 0x48, 0xCE, 0x3D, 0x02, 0x01, 0x06, 0x08, 0x2A,
            0x86, 0x48, 0xCE, 0x3D, 0x03, 0x01, 0x07, 0x03, 0x42, 0x00])
    case ("EC", 384):
      Data([0x30, 0x76, 0x30, 0x10, 0x06, 0x07, 0x2A, 0x86, 0x48, 0xCE, 0x3D, 0x02, 0x01, 0x06, 0x05, 0x2B,
            0x81, 0x04, 0x00, 0x22, 0x03, 0x62, 0x00])
    case ("EC", 521):
      Data([0x30, 0x81, 0x9B, 0x30, 0x10, 0x06, 0x07, 0x2A, 0x86, 0x48, 0xCE, 0x3D, 0x02, 0x01, 0x06, 0x05,
            0x2B, 0x81, 0x04, 0x00, 0x23, 0x03, 0x81, 0x86, 0x00])
    default:
      nil
    }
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
