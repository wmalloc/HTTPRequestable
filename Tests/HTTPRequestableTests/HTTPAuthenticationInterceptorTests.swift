//
//  HTTPAuthenticationInterceptorTests.swift
//
//  Created by Waqar Malik on 12/13/26.
//

import Foundation
@testable import HTTPRequestable
import HTTPTypes
import MockURLProtocol
import Synchronization
import Testing
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

/// A bearer token provider that counts its calls, starting with `old` and refreshing to `new`.
private actor TestCredentials: HTTPCredentialProvider {
  private(set) var fieldCalls = 0
  private(set) var refreshCalls = 0
  private var token = "old"
  private let refreshDelay: Duration
  private let refreshError: (any Error)?
  private let fieldsError: (any Error)?

  init(refreshDelay: Duration = .zero, refreshError: (any Error)? = nil, fieldsError: (any Error)? = nil) {
    self.refreshDelay = refreshDelay
    self.refreshError = refreshError
    self.fieldsError = fieldsError
  }

  func headerFields(for request: HTTPRequest) async throws -> HTTPFields {
    fieldCalls += 1
    if let fieldsError {
      throw fieldsError
    }
    return [.authorization: "Bearer \(token)"]
  }

  func refresh(after response: HTTPClientResponse) async throws {
    refreshCalls += 1
    if refreshDelay > .zero {
      try await Task.sleep(for: refreshDelay)
    }
    if let refreshError {
      throw refreshError
    }
    token = "new"
  }
}

private struct SignedOut: Error, Equatable {}

/// Stands in for the server: answers each request by the value of `field` it carries, and records them.
private final class TestServer: Sendable {
  private let received = Mutex<[String?]>([])
  private let accepted: Set<String>
  private let field: HTTPField.Name

  init(accepting accepted: Set<String> = ["Bearer new"], field: HTTPField.Name = .authorization) {
    self.accepted = accepted
    self.field = field
  }

  var next: HTTPInterceptor.NextHandler {
    { request, _ in
      let value = request.headerFields[self.field]
      self.received.withLock { $0.append(value) }
      let status: HTTPResponse.Status = value.map(self.accepted.contains) == true ? .ok : .unauthorized
      return HTTPClientResponse(request: request, response: HTTPResponse(status: status), responseData: Data("\(status.code)".utf8))
    }
  }

  var values: [String?] {
    received.withLock { $0 }
  }
}

/// Records every request a stand-in server receives.
private final class RequestRecorder: Sendable {
  private let storage = Mutex<[HTTPRequest]>([])

  func record(_ request: HTTPRequest) {
    storage.withLock { $0.append(request) }
  }

  var requests: [HTTPRequest] {
    storage.withLock { $0 }
  }
}

/// Collects the Authorization values the mock server receives.
private final class FieldRecorder: Sendable {
  private let storage = Mutex<[String?]>([])

  func record(_ value: String?) {
    storage.withLock { $0.append(value) }
  }

  var values: [String?] {
    storage.withLock { $0 }
  }
}

/// Makes a stand-in DPoP proof for each request, numbered so each one is different, and stores the server's
/// nonce when challenged instead of refreshing the token.
private actor DPoPCredentials: HTTPCredentialProvider {
  private(set) var tokenRefreshes = 0
  private var nonce: String?
  private var proofs = 0

  func headerFields(for request: HTTPRequest) async throws -> HTTPFields {
    proofs += 1
    var proof = "proof-\(proofs) \(request.method.rawValue) \(request.url?.absoluteString ?? "")"
    if let nonce {
      proof += " nonce=\(nonce)"
    }
    return [.authorization: "DPoP token", .dpop: proof]
  }

  func refresh(after response: HTTPClientResponse) async throws {
    let challenge = response.headerFields[.wwwAuthenticate] ?? ""
    if challenge.contains("use_dpop_nonce"), let nonce = response.headerFields[HTTPField.Name("DPoP-Nonce")!] {
      self.nonce = nonce
    } else {
      tokenRefreshes += 1
    }
  }
}

struct HTTPAuthenticationInterceptorTests {
  private func request(_ url: String, method: HTTPRequest.Method = .get) throws -> HTTPRequest {
    try HTTPRequest(method: method, url: #require(URL(string: url)))
  }

  private func interceptor(_ provider: some HTTPCredentialProvider,
                           hosts: Set<String> = ["api.example.com"]) -> HTTPAuthenticationInterceptor {
    HTTPAuthenticationInterceptor(credentialProvider: provider, allowedHosts: hosts)
  }

  // MARK: Which requests get credentials

  @Test("Credentials are sent only to allowed hosts over https, or to a loopback host over http", arguments: [
    ("https://api.example.com/items", true),
    ("https://API.example.com./items", true),
    ("https://api.example.com:8443/items", true),
    ("http://api.example.com/items", false),
    ("https://evil.example.org/items", false),
    ("https://api.example.com.evil.org/items", false),
    ("http://localhost:8080/items", true),
    ("http://127.0.0.1/items", true)
  ])
  func sendsCredentialsOnlyWhereAllowed(url: String, sendsCredentials: Bool) async throws {
    let server = TestServer(accepting: ["Bearer old"])
    let interceptor = interceptor(TestCredentials(), hosts: ["api.example.com", "localhost", "127.0.0.1"])
    _ = try await interceptor.intercept(request(url), body: .empty, next: server.next, delegate: nil)
    #expect(server.values == [sendsCredentials ? "Bearer old" : nil])
  }

  @Test("A request that doesn't get credentials never asks the provider and is never retried")
  func otherHostsPassThrough() async throws {
    let credentials = TestCredentials()
    let server = TestServer()
    let response = try await interceptor(credentials).intercept(request("https://other.example.org/"), body: .empty, next: server.next, delegate: nil)
    #expect(response.status == .unauthorized)
    #expect(server.values == [nil])
    #expect(await credentials.fieldCalls == 0)
    #expect(await credentials.refreshCalls == 0)
  }

  // MARK: Several fields

  @Test("Every field the provider returns is sent, replacing fields of the same name")
  func severalFields() async throws {
    actor CookieAndProof: HTTPCredentialProvider {
      func headerFields(for request: HTTPRequest) async throws -> HTTPFields {
        [.authorization: "DPoP token", .dpop: "proof", .cookie: "session=abc"]
      }

      func refresh(after response: HTTPClientResponse) async throws {}
    }
    let recorder = RequestRecorder()
    let next: HTTPInterceptor.NextHandler = { request, _ in
      recorder.record(request)
      return HTTPClientResponse(request: request, response: HTTPResponse(status: .ok), responseData: Data())
    }
    var original = try request("https://api.example.com/items")
    original.headerFields[.cookie] = "theme=dark"
    original.headerFields[.accept] = "application/json"

    _ = try await interceptor(CookieAndProof()).intercept(original, body: .empty, next: next, delegate: nil)
    let sent = try #require(recorder.requests.first?.headerFields)
    #expect(sent[.authorization] == "DPoP token")
    #expect(sent[.dpop] == "proof")
    #expect(sent[fields: .cookie].map(\.value) == ["session=abc"])
    #expect(sent[.accept] == "application/json")
  }

  // MARK: Refreshing

  @Test("Accepted credentials are sent without a refresh, asking the provider for each request")
  func acceptedCredentials() async throws {
    let credentials = TestCredentials()
    let server = TestServer(accepting: ["Bearer old"])
    let interceptor = interceptor(credentials)
    for _ in 0 ..< 3 {
      #expect(try await interceptor.intercept(request("https://api.example.com/"), body: .empty, next: server.next, delegate: nil).status == .ok)
    }
    #expect(await credentials.fieldCalls == 3)
    #expect(await credentials.refreshCalls == 0)
  }

  @Test("Rejected credentials are refreshed once and the request sent again with new fields")
  func refreshesOnce() async throws {
    let credentials = TestCredentials()
    let server = TestServer()
    let interceptor = interceptor(credentials)

    let response = try await interceptor.intercept(request("https://api.example.com/"), body: .empty, next: server.next, delegate: nil)
    #expect(response.status == .ok)
    #expect(server.values == ["Bearer old", "Bearer new"])
    #expect(await credentials.refreshCalls == 1)

    _ = try await interceptor.intercept(request("https://api.example.com/"), body: .empty, next: server.next, delegate: nil)
    #expect(server.values.last == "Bearer new")
    #expect(await credentials.refreshCalls == 1)
  }

  @Test("Credentials rejected again after the refresh are returned, not retried in a loop")
  func noLoop() async throws {
    let credentials = TestCredentials()
    let server = TestServer(accepting: [])
    let response = try await interceptor(credentials).intercept(request("https://api.example.com/"), body: .empty, next: server.next, delegate: nil)
    #expect(response.status == .unauthorized)
    #expect(server.values.count == 2)
    #expect(await credentials.refreshCalls == 1)
  }

  @Test("Statuses outside refreshStatuses are returned without a refresh")
  func otherStatuses() async throws {
    let credentials = TestCredentials()
    let forbidden: HTTPInterceptor.NextHandler = { request, _ in
      HTTPClientResponse(request: request, response: HTTPResponse(status: .forbidden), responseData: Data())
    }
    let response = try await interceptor(credentials).intercept(request("https://api.example.com/"), body: .empty, next: forbidden, delegate: nil)
    #expect(response.status == .forbidden)
    #expect(await credentials.refreshCalls == 0)
  }

  @Test("Requests rejected at the same time share one refresh")
  func concurrentRefresh() async throws {
    let credentials = TestCredentials(refreshDelay: .milliseconds(50))
    let server = TestServer()
    let interceptor = interceptor(credentials)
    let request = try request("https://api.example.com/")

    let statuses = try await withThrowingTaskGroup(of: HTTPResponse.Status.self) { group in
      for _ in 0 ..< 20 {
        group.addTask {
          try await interceptor.intercept(request, body: .empty, next: server.next, delegate: nil).status
        }
      }
      return try await group.reduce(into: []) { $0.append($1) }
    }
    #expect(statuses.count == 20)
    #expect(statuses.allSatisfy { $0 == .ok })
    #expect(await credentials.refreshCalls == 1)
  }

  @Test("A failed refresh is thrown, and the next request tries again")
  func failedRefresh() async {
    let credentials = TestCredentials(refreshError: SignedOut())
    let server = TestServer()
    let interceptor = interceptor(credentials)

    await #expect(throws: SignedOut()) {
      _ = try await interceptor.intercept(request("https://api.example.com/"), body: .empty, next: server.next, delegate: nil)
    }
    #expect(server.values == ["Bearer old"])
    await #expect(throws: SignedOut()) {
      _ = try await interceptor.intercept(request("https://api.example.com/"), body: .empty, next: server.next, delegate: nil)
    }
    #expect(await credentials.refreshCalls == 2)
  }

  @Test("A provider with no credentials fails the request before it is sent")
  func noCredentials() async {
    let server = TestServer()
    await #expect(throws: SignedOut()) {
      _ = try await interceptor(TestCredentials(fieldsError: SignedOut()))
        .intercept(request("https://api.example.com/"), body: .empty, next: server.next, delegate: nil)
    }
    #expect(server.values.isEmpty)
  }

  // MARK: DPoP

  @Test("A DPoP nonce challenge stores the nonce, and the retry carries a new proof that includes it")
  func dpopNonceChallenge() async throws {
    let credentials = DPoPCredentials()
    let recorder = RequestRecorder()
    let next: HTTPInterceptor.NextHandler = { request, _ in
      recorder.record(request)
      var response = HTTPResponse(status: .ok)
      if request.headerFields[.dpop]?.contains("nonce=n1") != true {
        response = HTTPResponse(status: .unauthorized)
        response.headerFields[.wwwAuthenticate] = #"DPoP error="use_dpop_nonce""#
        response.headerFields[HTTPField.Name("DPoP-Nonce")!] = "n1"
      }
      return HTTPClientResponse(request: request, response: response, responseData: Data())
    }

    let response = try await interceptor(credentials)
      .intercept(request("https://api.example.com/orders", method: .post), body: .empty, next: next, delegate: nil)
    #expect(response.status == .ok)
    let proofs = recorder.requests.compactMap { $0.headerFields[.dpop] }
    #expect(proofs == ["proof-1 POST https://api.example.com/orders",
                       "proof-2 POST https://api.example.com/orders nonce=n1"])
    #expect(recorder.requests.allSatisfy { $0.headerFields[.authorization] == "DPoP token" })
    #expect(await credentials.tokenRefreshes == 0)
  }

  // MARK: Through a client

  private struct Item: Decodable, Equatable {
    let id: Int
  }

  private struct ItemRequest: HTTPRequestConfigurable {
    typealias ResultType = Item
    let environment = HTTPEnvironment(authority: "api.example.com")
    let path: String
    var queryItems: [URLQueryItem] = []
    var headerFields: HTTPFields = [:]
  }

  private final class Client: HTTPTransferable, Sendable {
    let environment = HTTPEnvironment(authority: "api.example.com")
    let session: URLSession
    let requestModifiers: [any HTTPRequestModifier] = []
    let interceptors: [any HTTPInterceptor]

    init(session: URLSession, interceptors: [any HTTPInterceptor]) {
      self.session = session
      self.interceptors = interceptors
    }
  }

  /// Stubs `url` to answer with `answers` in turn, one per request: each handler registers the next,
  /// because `MockURLProtocol` removes a handler once it has answered. Records the values of `field`.
  private func stub(_ url: URL, answers: [(Int, String)], received: FieldRecorder, field: String = "Authorization") async throws {
    guard let (status, body) = answers.first else { return }
    let remaining = Array(answers.dropFirst())
    try await MockURLProtocol.setRequestHandler({ request in
      received.record(request.value(forHTTPHeaderField: field))
      try await stub(url, answers: remaining, received: received, field: field)
      return (Data(body.utf8), HTTPURLResponse(url: url, statusCode: status, httpVersion: "HTTP/1.1", headerFields: nil)!)
    }, forIdentifier: url)
  }

  @Test("A client refreshes the credentials and decodes the retried response")
  func throughClient() async throws {
    let configuration = URLSessionConfiguration.ephemeral
    configuration.protocolClasses = [MockURLProtocol.self]
    let credentials = TestCredentials()
    let client = Client(session: URLSession(configuration: configuration), interceptors: [interceptor(credentials)])

    let request = ItemRequest(path: "/items/\(UUID().uuidString)")
    let received = FieldRecorder()
    try await stub(request.url, answers: [(401, "expired"), (200, #"{"id":7}"#)], received: received)

    #expect(try await client.object(for: request) == Item(id: 7))
    #expect(received.values == ["Bearer old", "Bearer new"])
    #expect(await credentials.refreshCalls == 1)
  }

  @Test("A retry after a 503 carries a new DPoP proof")
  func retryMakesNewProof() async throws {
    let configuration = URLSessionConfiguration.ephemeral
    configuration.protocolClasses = [MockURLProtocol.self]
    let credentials = DPoPCredentials()
    let client = Client(session: URLSession(configuration: configuration), interceptors: [interceptor(credentials)])

    let request = ItemRequest(path: "/items/\(UUID().uuidString)")
    let received = FieldRecorder()
    try await stub(request.url, answers: [(503, ""), (200, "{}")], received: received, field: "DPoP")

    let response = try await client.performRequest(request, retryPolicy: RetryPolicy(maxRetries: 1, initialDelay: 0.001))
    #expect(response.status == .ok)
    #expect(received.values.map { $0?.prefix(7) } == ["proof-1", "proof-2"])
    #expect(await credentials.tokenRefreshes == 0)
  }
}
