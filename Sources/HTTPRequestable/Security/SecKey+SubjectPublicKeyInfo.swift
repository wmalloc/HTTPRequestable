//
//  SecKey+SubjectPublicKeyInfo.swift
//
//  Created by Waqar Malik on 12/12/26.
//

#if canImport(Security) && canImport(CryptoKit)
import CryptoKit
import Foundation
@preconcurrency import Security

extension SecKey {
  /// The smallest RSA key, in bits, that has a `subjectPublicKeyInfo`. Smaller keys never match a pin.
  static let minimumRSAKeySize = 2048

  /// The DER encoded `SubjectPublicKeyInfo` of the key's public part, as
  /// `openssl pkey -pubin -outform der` writes it, which a public key pin is the SHA-256 hash of.
  ///
  /// EC keys on P-256, P-384 and P-521 are encoded by CryptoKit. RSA keys of ``minimumRSAKeySize`` bits
  /// or more are encoded here, as `rsaEncryption` with the key's PKCS #1 `RSAPublicKey`. A private key
  /// gives the encoding of its public key. `nil` for any other key.
  var subjectPublicKeyInfo: Data? {
    guard let publicKey = SecKeyCopyPublicKey(self),
          let attributes = SecKeyCopyAttributes(publicKey) as? [CFString: Any],
          let keyType = attributes[kSecAttrKeyType] as? String,
          let keySize = attributes[kSecAttrKeySizeInBits] as? Int,
          let external = SecKeyCopyExternalRepresentation(publicKey, nil) as Data?
    else {
      return nil
    }
    // External representations: ANSI X9.63 (04 || X || Y) for EC keys, PKCS #1 RSAPublicKey for RSA keys.
    if keyType == (kSecAttrKeyTypeECSECPrimeRandom as String) {
      return switch keySize {
      case 256: try? P256.Signing.PublicKey(x963Representation: external).derRepresentation
      case 384: try? P384.Signing.PublicKey(x963Representation: external).derRepresentation
      case 521: try? P521.Signing.PublicKey(x963Representation: external).derRepresentation
      default: nil
      }
    }
    if keyType == (kSecAttrKeyTypeRSA as String), keySize >= Self.minimumRSAKeySize {
      return DER.rsaSubjectPublicKeyInfo(rsaPublicKey: external)
    }
    return nil
  }
}

/// The few DER (ITU-T X.690) encodings a `SubjectPublicKeyInfo` needs.
enum DER {
  /// `AlgorithmIdentifier { rsaEncryption (1.2.840.113549.1.1.1), NULL }`.
  static let rsaEncryptionAlgorithm = Data([0x30, 0x0D, 0x06, 0x09, 0x2A, 0x86, 0x48, 0x86, 0xF7, 0x0D, 0x01, 0x01,
                                            0x01, 0x05, 0x00])

  /// `SEQUENCE { rsaEncryption, BIT STRING { RSAPublicKey } }` (RFC 8017 appendix A.1).
  static func rsaSubjectPublicKeyInfo(rsaPublicKey: Data) -> Data {
    // A BIT STRING starts with the number of unused bits in its last byte, none here.
    element(tag: 0x30, rsaEncryptionAlgorithm + element(tag: 0x03, Data([0x00]) + rsaPublicKey))
  }

  /// A tag, the definite length of `contents`, and `contents`.
  static func element(tag: UInt8, _ contents: Data) -> Data {
    Data([tag]) + length(contents.count) + contents
  }

  /// A definite length: one byte below 128, otherwise `0x80` plus the number of length bytes, followed
  /// by the length in big-endian order with no leading zeros.
  static func length(_ count: Int) -> Data {
    guard count >= 0x80 else {
      return Data([UInt8(count)])
    }
    var bytes: [UInt8] = []
    var remaining = count
    while remaining > 0 {
      bytes.insert(UInt8(remaining & 0xFF), at: 0)
      remaining >>= 8
    }
    return Data([0x80 | UInt8(bytes.count)] + bytes)
  }
}
#endif
