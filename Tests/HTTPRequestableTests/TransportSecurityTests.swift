//
//  TransportSecurityTests.swift
//
//  Created by Waqar Malik on 12/12/26.
//

import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
@testable import HTTPRequestable
import Testing

private struct PlainRequest: HTTPRequestConfigurable {
  typealias ResultType = Data
  let environment: HTTPEnvironment
  var queryItems: [URLQueryItem] = []
  var headerFields: HTTPFields = [:]
  var allowsInsecureHTTP = false
}

struct TransportSecurityTests {
  private func url(_ string: String) throws -> URL {
    try #require(URL(string: string))
  }

  private func isRefused(_ string: String, allowsInsecureHTTP: Bool = false) throws -> Bool {
    let url = try url(string)
    do {
      try TransportSecurity.check(url, allowsInsecureHTTP: allowsInsecureHTTP)
      return false
    } catch let error as URLError {
      #expect(error.code == .appTransportSecurityRequiresSecureConnection)
      return true
    }
  }

  @Test("Plain http to another machine is refused", arguments: [
    "http://api.example.com/v1", "HTTP://api.example.com", "http://10.0.2.2:8080/", "http://192.168.1.5/",
    "http://127.0.0.1.evil.example/", "http://localhost.evil.example/", "http://notlocalhost/",
    "http://128.0.0.1/", "http://127.1/", "http://127.0.0.256/", "http://127.00.0.1/", "http://[::2]/"
  ])
  func refusesPlainHTTP(_ string: String) throws {
    #expect(try isRefused(string))
  }

  @Test("https, and plain http to this machine, are allowed", arguments: [
    "https://api.example.com/v1", "http://localhost:8080/", "http://LOCALHOST/", "http://localhost./",
    "http://api.localhost/", "http://127.0.0.1:3000/", "http://127.255.0.9/", "http://[::1]:8080/"
  ])
  func allowsSecureAndLoopback(_ string: String) throws {
    #expect(try !isRefused(string))
  }

  @Test("A request that allows insecure http is not refused")
  func optOut() throws {
    #expect(try !isRefused("http://api.example.com/", allowsInsecureHTTP: true))
  }

  @Test("A request's url applies the check, and allowsInsecureHTTP opts out")
  func requestURL() throws {
    let plain = PlainRequest(environment: HTTPEnvironment(authority: "api.example.com", scheme: "http"))
    #expect(throws: URLError(.appTransportSecurityRequiresSecureConnection)) {
      _ = try plain.url
    }

    var allowed = plain
    allowed.allowsInsecureHTTP = true
    #expect(try allowed.url.absoluteString == "http://api.example.com")

    let local = PlainRequest(environment: HTTPEnvironment(authority: "localhost:8080", scheme: "http"))
    #expect(try local.url.absoluteString == "http://localhost:8080")
  }

  @Test("Requests default to refusing insecure http")
  func defaultsToSecure() {
    struct DefaultRequest: HTTPRequestConfigurable {
      typealias ResultType = Data
      let environment = HTTPEnvironment(authority: "api.example.com")
      var queryItems: [URLQueryItem] = []
      var headerFields: HTTPFields = [:]
    }
    #expect(!DefaultRequest().allowsInsecureHTTP)
  }
}
