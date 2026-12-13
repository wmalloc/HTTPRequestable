//
//  SubjectPublicKeyInfoTests.swift
//
//  Created by Waqar Malik on 12/12/26.
//

#if canImport(Security) && canImport(CryptoKit)
import Foundation
@testable import HTTPRequestable
import Security
import Testing

struct SubjectPublicKeyInfoTests {
  /// `openssl x509 -inform der -pubkey -noout | openssl pkey -pubin -outform der | base64` of the test certificates.
  private static let ecSubjectPublicKeyInfo =
    "MFkwEwYHKoZIzj0CAQYIKoZIzj0DAQcDQgAEjF3N58UhD2B+3bR9hUCzHTYC4xD0lKbThVfPMfAhFXCF2dFjdwxC/lWBzY7YIEqUnYv7UGhSeF+7RONAZihvKQ=="
  private static let rsaSubjectPublicKeyInfo =
    "MIIBIjANBgkqhkiG9w0BAQEFAAOCAQ8AMIIBCgKCAQEApkRK0KtkDYERcbQhWOgqDnLthEBU+rZrCWc3m7EQlMoFKHDqlUk4v8r8YmZu2/tbxTUY7KCuPQ/BdeXAYCYHeWcJoVOTM4/8GtnWKgHZxT8Flf/txpDyo53s8UICxQ6n/0U5YwPzkgkuJbpeBjLAb8pjyV6279q2a2EM5wcjTflswQxppuKhIN+Fua80SOpY41mm3xGckFrHTCbzmpNRkbwGMVrvCGk33c7f0ZhkCBlz6bhAr6i4pHC3TgYffytEbVfPntytK7esV8DZvgv5cMnyDO+rOuFMAQad2E+xr45TEGsU/avhb84W1sBhdgbuggT4g4ItdmDfiOs5IbhGSQIDAQAB"

  /// The fixed prefixes the library used before, kept here to show that every key it supported still gets
  /// the same encoding, and so the same pin.
  private static let previousHeaders: [String: [UInt8]] = [
    "RSA2048": [0x30, 0x82, 0x01, 0x22, 0x30, 0x0D, 0x06, 0x09, 0x2A, 0x86, 0x48, 0x86, 0xF7, 0x0D, 0x01, 0x01,
                0x01, 0x05, 0x00, 0x03, 0x82, 0x01, 0x0F, 0x00],
    "RSA3072": [0x30, 0x82, 0x01, 0xA2, 0x30, 0x0D, 0x06, 0x09, 0x2A, 0x86, 0x48, 0x86, 0xF7, 0x0D, 0x01, 0x01,
                0x01, 0x05, 0x00, 0x03, 0x82, 0x01, 0x8F, 0x00],
    "RSA4096": [0x30, 0x82, 0x02, 0x22, 0x30, 0x0D, 0x06, 0x09, 0x2A, 0x86, 0x48, 0x86, 0xF7, 0x0D, 0x01, 0x01,
                0x01, 0x05, 0x00, 0x03, 0x82, 0x02, 0x0F, 0x00],
    "EC256": [0x30, 0x59, 0x30, 0x13, 0x06, 0x07, 0x2A, 0x86, 0x48, 0xCE, 0x3D, 0x02, 0x01, 0x06, 0x08, 0x2A,
              0x86, 0x48, 0xCE, 0x3D, 0x03, 0x01, 0x07, 0x03, 0x42, 0x00],
    "EC384": [0x30, 0x76, 0x30, 0x10, 0x06, 0x07, 0x2A, 0x86, 0x48, 0xCE, 0x3D, 0x02, 0x01, 0x06, 0x05, 0x2B,
              0x81, 0x04, 0x00, 0x22, 0x03, 0x62, 0x00],
    "EC521": [0x30, 0x81, 0x9B, 0x30, 0x10, 0x06, 0x07, 0x2A, 0x86, 0x48, 0xCE, 0x3D, 0x02, 0x01, 0x06, 0x05,
              0x2B, 0x81, 0x04, 0x00, 0x23, 0x03, 0x81, 0x86, 0x00]
  ]

  private func privateKey(_ type: CFString, bits: Int) throws -> SecKey {
    let attributes: [CFString: Any] = [kSecAttrKeyType: type, kSecAttrKeySizeInBits: bits]
    var error: Unmanaged<CFError>?
    return try #require(SecKeyCreateRandomKey(attributes as CFDictionary, &error), "\(String(describing: error))")
  }

  private func publicKey(_ type: CFString, bits: Int) throws -> SecKey {
    try #require(SecKeyCopyPublicKey(privateKey(type, bits: bits)))
  }

  @Test("Certificate keys are encoded exactly as openssl encodes them")
  func matchesOpenSSL() throws {
    for (der, expected) in [(TestCertificates.ecDER, Self.ecSubjectPublicKeyInfo), (TestCertificates.rsaDER, Self.rsaSubjectPublicKeyInfo)] {
      let key = try #require(SecCertificateCopyKey(TestCertificates.certificate(der)))
      #expect(key.subjectPublicKeyInfo == Data(base64Encoded: expected))
    }
  }

  @Test("Every key type supported before gets the same encoding, and so the same pin", arguments: [
    ("RSA", 2048), ("RSA", 3072), ("RSA", 4096), ("EC", 256), ("EC", 384), ("EC", 521)
  ])
  func matchesPreviousEncoding(family: String, bits: Int) throws {
    let type = family == "RSA" ? kSecAttrKeyTypeRSA : kSecAttrKeyTypeECSECPrimeRandom
    let key = try publicKey(type, bits: bits)
    let external = try #require(SecKeyCopyExternalRepresentation(key, nil) as Data?)
    let header = try #require(Self.previousHeaders["\(family)\(bits)"])
    #expect(key.subjectPublicKeyInfo == Data(header) + external)
  }

  @Test("RSA keys of other sizes from 2048 bits are encoded with lengths that fit them", arguments: [2304, 2560])
  func otherRSASizes(bits: Int) throws {
    let key = try publicKey(kSecAttrKeyTypeRSA, bits: bits)
    let external = try #require(SecKeyCopyExternalRepresentation(key, nil) as Data?)
    let info = try #require(key.subjectPublicKeyInfo)
    // SEQUENCE, with a two-byte length (0x82) covering everything after its four-byte header.
    #expect(Array(info.prefix(2)) == [0x30, 0x82])
    #expect(Int(info[2]) << 8 | Int(info[3]) == info.count - 4)
    // Then the algorithm, then a BIT STRING with no unused bits holding the RSAPublicKey.
    #expect(info.dropFirst(4).prefix(DER.rsaEncryptionAlgorithm.count) == DER.rsaEncryptionAlgorithm)
    #expect(info.suffix(external.count) == external)
    #expect(info.count == 4 + DER.rsaEncryptionAlgorithm.count + 4 + 1 + external.count)
  }

  @Test("Larger RSA keys get longer length fields", arguments: [
    // RSAPublicKey sizes for roughly 8192-bit keys and for a key large enough to need a three-byte length.
    (1_038, [0x30, 0x82, 0x04, 0x22] as [UInt8], [0x03, 0x82, 0x04, 0x0F, 0x00] as [UInt8]),
    (70_000, [0x30, 0x83, 0x01, 0x11, 0x85] as [UInt8], [0x03, 0x83, 0x01, 0x11, 0x71, 0x00] as [UInt8])
  ])
  func largeRSAEncodings(keyLength: Int, sequenceHeader: [UInt8], bitStringHeader: [UInt8]) {
    let rsaPublicKey = Data(repeating: 0xAB, count: keyLength)
    let info = DER.rsaSubjectPublicKeyInfo(rsaPublicKey: rsaPublicKey)
    #expect(Array(info.prefix(sequenceHeader.count)) == sequenceHeader)
    let bitString = info.dropFirst(sequenceHeader.count + DER.rsaEncryptionAlgorithm.count)
    #expect(Array(bitString.prefix(bitStringHeader.count)) == bitStringHeader)
    #expect(info.suffix(keyLength) == rsaPublicKey)
  }

  @Test("RSA keys below 2048 bits have no encoding, so they never match a pin")
  func smallRSAKeys() throws {
    let key = try publicKey(kSecAttrKeyTypeRSA, bits: 1024)
    #expect(key.subjectPublicKeyInfo == nil)
    #expect(HTTPPublicKeyPin(publicKey: key) == nil)
  }

  @Test("A private key gives the encoding of its public key", arguments: [("RSA", 2048), ("EC", 256)])
  func privateKeys(family: String, bits: Int) throws {
    let key = try privateKey(family == "RSA" ? kSecAttrKeyTypeRSA : kSecAttrKeyTypeECSECPrimeRandom, bits: bits)
    let publicKey = try #require(SecKeyCopyPublicKey(key))
    #expect(key.subjectPublicKeyInfo != nil)
    #expect(key.subjectPublicKeyInfo == publicKey.subjectPublicKeyInfo)
  }

  @Test("A pin is the SHA-256 of the encoding")
  func pinIsHashOfEncoding() throws {
    let key = try #require(SecCertificateCopyKey(TestCertificates.certificate(TestCertificates.ecDER)))
    #expect(HTTPPublicKeyPin(publicKey: key)?.base64EncodedHash == TestCertificates.ecPin)
  }

  @Test("DER lengths use the short form below 128 and the shortest long form above", arguments: [
    (0, [0x00]), (127, [0x7F]), (128, [0x81, 0x80]), (255, [0x81, 0xFF]), (256, [0x82, 0x01, 0x00]),
    (65_535, [0x82, 0xFF, 0xFF]), (65_536, [0x83, 0x01, 0x00, 0x00])
  ] as [(Int, [UInt8])])
  func derLengths(count: Int, expected: [UInt8]) {
    #expect(DER.length(count) == Data(expected))
  }
}
#endif
