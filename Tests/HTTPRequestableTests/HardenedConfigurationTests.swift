//
//  HardenedConfigurationTests.swift
//
//  Created by Waqar Malik on 12/13/26.
//

import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
@testable import HTTPRequestable
import MockURLProtocol
import Testing

// Cookies and the cache are applied by URLSession's own HTTP loading, which a custom URLProtocol such as
// MockURLProtocol bypasses even for a plain .ephemeral session, so these tests check the settings.
struct HardenedConfigurationTests {
  @Test("hardened() turns off cookies and the response cache", arguments: ["ephemeral", "default"])
  func cookiesAndCache(base: String) {
    let original: URLSessionConfiguration = base == "ephemeral" ? .ephemeral : .default
    let hardened = original.hardened()
    #expect(!hardened.httpShouldSetCookies)
    #expect(hardened.httpCookieAcceptPolicy == .never)
    #expect(hardened.httpCookieStorage == nil)
    #expect(hardened.urlCache == nil)
    #expect(hardened.requestCachePolicy == .reloadIgnoringLocalCacheData)
  }

  #if canImport(Darwin)
  @Test("hardened() requires TLS 1.3 on Apple platforms")
  func tlsMinimum() {
    #expect(URLSessionConfiguration.ephemeral.hardened().tlsMinimumSupportedProtocolVersion == .TLSv13)
  }
  #endif

  @Test("hardened() returns a copy and leaves the original unchanged")
  func leavesOriginal() {
    let original = URLSessionConfiguration.ephemeral
    let hardened = original.hardened()
    #expect(hardened !== original)
    #expect(original.httpShouldSetCookies)
    #expect(original.httpCookieAcceptPolicy != .never)
    #expect(original.httpCookieStorage != nil)
    #expect(original.requestCachePolicy == .useProtocolCachePolicy)
  }

  @Test("hardened() keeps every other setting")
  func keepsOtherSettings() {
    let original = URLSessionConfiguration.ephemeral
    original.timeoutIntervalForRequest = 12
    original.timeoutIntervalForResource = 34
    original.httpAdditionalHeaders = ["Accept": "application/json"]
    original.protocolClasses = [MockURLProtocol.self]
    #if canImport(Darwin)
    original.waitsForConnectivity = true  // Apple platforms only
    #endif

    let hardened = original.hardened()
    #expect(hardened.timeoutIntervalForRequest == 12)
    #expect(hardened.timeoutIntervalForResource == 34)
    #expect(hardened.httpAdditionalHeaders?["Accept"] as? String == "application/json")
    #expect(hardened.protocolClasses?.first == MockURLProtocol.self)
    #if canImport(Darwin)
    #expect(hardened.waitsForConnectivity)
    #endif
  }

  @Test("A hardened session still sends requests")
  func sessionWorks() async throws {
    let configuration = URLSessionConfiguration.ephemeral.hardened()
    configuration.protocolClasses = [MockURLProtocol.self]
    let session = URLSession(configuration: configuration)
    let url = try #require(URL(string: "https://api.example.com/hardened/\(UUID().uuidString)"))
    try await MockURLProtocol.setRequestHandler({ _ in
      (Data("ok".utf8), HTTPURLResponse(url: url, statusCode: 200, httpVersion: "HTTP/1.1", headerFields: nil)!)
    }, forIdentifier: url)

    let response = try await session.performRequest(HTTPRequest(method: .get, url: url))
    #expect(response.status == .ok)
    #expect(response.responseData == Data("ok".utf8))
  }
}
