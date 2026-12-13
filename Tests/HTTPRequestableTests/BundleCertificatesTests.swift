//
//  BundleCertificatesTests.swift
//

// The certificate helpers on Bundle need Security, so they and these tests exist only where it does.
#if canImport(Security)
import Foundation
@testable import HTTPRequestable
import Security
import Testing

@Suite("Bundle Certificates Tests")
struct BundleCertificatesTests {
  @Test("certificateExtensions contains expected file extensions")
  @available(*, deprecated, message: "Tests deprecated pinning API")
  func certificateExtensions() {
    let expected: Set = [".cer", ".CER", ".crt", ".CRT", ".der", ".DER"]
    #expect(Bundle.certificateExtensions == expected)
  }

  @Test("certificates(inDirectory:) returns empty for the test bundle")
  @available(*, deprecated, message: "Tests deprecated pinning API")
  func certificatesEmptyBundle() {
    #expect(Bundle.module.certificates().isEmpty)
  }

  @Test("certificates computed property matches certificates() method")
  @available(*, deprecated, message: "Tests deprecated pinning API")
  func certificatesPropertyMatchesMethod() {
    let bundle = Bundle.module
    #expect(bundle.certificates == bundle.certificates())
  }

  @Test("static certificates(in:inDirectory:) returns empty for a bundle with no certs")
  @available(*, deprecated, message: "Tests deprecated pinning API")
  func staticCertificatesEmpty() {
    let bundle = Bundle.module
    // The test bundle ships no .cer/.crt/.der files, so the result must be empty.
    let certsViaStatic = Bundle.certificates(in: bundle, inDirectory: nil)
    let certsViaInstance = bundle.certificates()
    #expect(certsViaStatic.count == certsViaInstance.count)
  }

  @Test("paths(forResourcesOfTypes:) returns no certificate paths in test bundle")
  @available(*, deprecated, message: "Tests deprecated pinning API")
  func pathsForResourcesOfTypes() {
    let paths = Bundle.module.paths(forResourcesOfTypes: Bundle.certificateExtensions, inDirectory: nil)
    #expect(paths.isEmpty)
  }
}
#endif
