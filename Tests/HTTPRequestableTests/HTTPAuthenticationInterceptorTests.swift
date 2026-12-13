//
//  HTTPAuthenticationInterceptorTests.swift
//
//  Created by Waqar Malik on 12/13/26.
//

import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
@testable import HTTPRequestable
import HTTPTypes
import MockURLProtocol
import Synchronization
import Testing

/// A token provider that counts its calls, starting with `old` and refreshing to `new`.
private actor TestTokens: HTTPTokenProvider {
  private(set) var currentCalls = 0
  private(set) var refreshCalls = 0
  private var token = "old"
  private let refreshDelay: Duration
  private let refreshError: (any Error)?

  init(refreshDelay: Duration = .zero, refreshError: (any Error)? = nil) {
    self.refreshDelay = refreshDelay
    self.refreshError = refreshError
  }

  func currentToken() async throws -> String {
    currentCalls += 1
    return token
  }

  func refreshToken() async throws -> String {
    refreshCalls += 1
    if refreshDelay > .zero {
      try await Task.sleep(for: refreshDelay)
    }
    if let refreshError {
      throw refreshError
    }
    token = "new"
    return token
  }
}

private struct SignedOut: Error, Equatable {}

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

/// Stands in for the server: answers each request by the token it carries, and records the field values.
private final class TestServer: Sendable {
  let received = Mutex<[String?]>([])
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

struct HTTPAuthenticationInterceptorTests {
  private func request(_ url: String) throws -> HTTPRequest {
    HTTPRequest(method: .get, url: try #require(URL(string: url)))
  }

  // MARK: Which requests get the token

  @Test("The token is sent only to allowed hosts over https, or to a loopback host over http", arguments: [
    ("https://api.example.com/items", true),
    ("https://API.example.com./items", true),
    ("https://api.example.com:8443/items", true),
    ("http://api.example.com/items", false),
    ("https://evil.example.org/items", false),
    ("https://api.example.com.evil.org/items", false),
    ("http://localhost:8080/items", true),
    ("http://127.0.0.1/items", true)
  ])
  func sendsTokenOnlyWhereAllowed(url: String, sendsToken: Bool) async throws {
    let server = TestServer(accepting: ["Bearer old"])
    let interceptor = HTTPAuthenticationInterceptor(tokenProvider: TestTokens(),
                                                    allowedHosts: ["api.example.com", "localhost", "127.0.0.1"])
    _ = try await interceptor.intercept(request(url), next: server.next, delegate: nil)
    #expect(server.values == [sendsToken ? "Bearer old" : nil])
  }

  @Test("A request that doesn't get the token is never refreshed or retried")
  func otherHostsPassThrough() async throws {
    let tokens = TestTokens()
    let server = TestServer()
    let interceptor = HTTPAuthenticationInterceptor(tokenProvider: tokens, allowedHosts: ["api.example.com"])
    let response = try await interceptor.intercept(request("https://other.example.org/"), next: server.next, delegate: nil)
    #expect(response.status == .unauthorized)
    #expect(server.values == [nil])
    #expect(await tokens.currentCalls == 0)
    #expect(await tokens.refreshCalls == 0)
  }

  // MARK: Refreshing

  @Test("An accepted token is sent as it is, without a refresh")
  func acceptedToken() async throws {
    let tokens = TestTokens()
    let server = TestServer(accepting: ["Bearer old"])
    let interceptor = HTTPAuthenticationInterceptor(tokenProvider: tokens, allowedHosts: ["api.example.com"])
    for _ in 0 ..< 3 {
      #expect(try await interceptor.intercept(request("https://api.example.com/"), next: server.next, delegate: nil).status == .ok)
    }
    #expect(await tokens.currentCalls == 1)
    #expect(await tokens.refreshCalls == 0)
  }

  @Test("A rejected token is refreshed once and the request sent again with the new one")
  func refreshesOnce() async throws {
    let tokens = TestTokens()
    let server = TestServer()
    let interceptor = HTTPAuthenticationInterceptor(tokenProvider: tokens, allowedHosts: ["api.example.com"])

    let response = try await interceptor.intercept(request("https://api.example.com/"), next: server.next, delegate: nil)
    #expect(response.status == .ok)
    #expect(server.values == ["Bearer old", "Bearer new"])
    #expect(await tokens.refreshCalls == 1)

    // Later requests use the new token straight away.
    _ = try await interceptor.intercept(request("https://api.example.com/"), next: server.next, delegate: nil)
    #expect(server.values.last == "Bearer new")
    #expect(await tokens.currentCalls == 1)
  }

  @Test("A token rejected again after the refresh is returned, not retried in a loop")
  func noLoop() async throws {
    let tokens = TestTokens()
    let server = TestServer(accepting: [])
    let interceptor = HTTPAuthenticationInterceptor(tokenProvider: tokens, allowedHosts: ["api.example.com"])
    let response = try await interceptor.intercept(request("https://api.example.com/"), next: server.next, delegate: nil)
    #expect(response.status == .unauthorized)
    #expect(server.values.count == 2)
    #expect(await tokens.refreshCalls == 1)
  }

  @Test("Statuses outside refreshStatuses are returned without a refresh")
  func otherStatuses() async throws {
    let tokens = TestTokens()
    let interceptor = HTTPAuthenticationInterceptor(tokenProvider: tokens, allowedHosts: ["api.example.com"])
    let forbidden: HTTPInterceptor.NextHandler = { request, _ in
      HTTPClientResponse(request: request, response: HTTPResponse(status: .forbidden), responseData: Data())
    }
    let response = try await interceptor.intercept(request("https://api.example.com/"), next: forbidden, delegate: nil)
    #expect(response.status == .forbidden)
    #expect(await tokens.refreshCalls == 0)
  }

  @Test("Requests rejected at the same time share one refresh")
  func concurrentRefresh() async throws {
    let tokens = TestTokens(refreshDelay: .milliseconds(50))
    let server = TestServer()
    let interceptor = HTTPAuthenticationInterceptor(tokenProvider: tokens, allowedHosts: ["api.example.com"])
    let request = try request("https://api.example.com/")

    let statuses = try await withThrowingTaskGroup(of: HTTPResponse.Status.self) { group in
      for _ in 0 ..< 20 {
        group.addTask {
          try await interceptor.intercept(request, next: server.next, delegate: nil).status
        }
      }
      return try await group.reduce(into: []) { $0.append($1) }
    }
    #expect(statuses.count == 20)
    #expect(statuses.allSatisfy { $0 == .ok })
    #expect(await tokens.refreshCalls == 1)
  }

  @Test("A failed refresh is thrown, and the next request asks for the current token again")
  func failedRefresh() async throws {
    let tokens = TestTokens(refreshError: SignedOut())
    let server = TestServer()
    let interceptor = HTTPAuthenticationInterceptor(tokenProvider: tokens, allowedHosts: ["api.example.com"])

    await #expect(throws: SignedOut()) {
      _ = try await interceptor.intercept(request("https://api.example.com/"), next: server.next, delegate: nil)
    }
    #expect(server.values == ["Bearer old"])
    await #expect(throws: SignedOut()) {
      _ = try await interceptor.intercept(request("https://api.example.com/"), next: server.next, delegate: nil)
    }
    #expect(await tokens.currentCalls == 2)
    #expect(await tokens.refreshCalls == 2)
  }

  @Test("A provider with no token fails the request before it is sent")
  func noToken() async throws {
    actor NoTokens: HTTPTokenProvider {
      func currentToken() async throws -> String { throw SignedOut() }
      func refreshToken() async throws -> String { throw SignedOut() }
    }
    let server = TestServer()
    let interceptor = HTTPAuthenticationInterceptor(tokenProvider: NoTokens(), allowedHosts: ["api.example.com"])
    await #expect(throws: SignedOut()) {
      _ = try await interceptor.intercept(request("https://api.example.com/"), next: server.next, delegate: nil)
    }
    #expect(server.values.isEmpty)
  }

  @Test("The field and its value can be changed")
  func customField() async throws {
    let server = TestServer(accepting: ["new"], field: .xAPIKey)
    let interceptor = HTTPAuthenticationInterceptor(tokenProvider: TestTokens(), allowedHosts: ["api.example.com"],
                                                    headerField: .xAPIKey, fieldValue: { $0 })
    let response = try await interceptor.intercept(request("https://api.example.com/"), next: server.next, delegate: nil)
    #expect(response.status == .ok)
    #expect(server.values == ["old", "new"])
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
  /// because `MockURLProtocol` removes a handler once it has answered. Records the Authorization values.
  private func stub(_ url: URL, answers: [(Int, String)], received: FieldRecorder) async throws {
    guard let (status, body) = answers.first else { return }
    let remaining = Array(answers.dropFirst())
    try await MockURLProtocol.setRequestHandler({ request in
      received.record(request.value(forHTTPHeaderField: "Authorization"))
      try await stub(url, answers: remaining, received: received)
      return (Data(body.utf8), HTTPURLResponse(url: url, statusCode: status, httpVersion: "HTTP/1.1", headerFields: nil)!)
    }, forIdentifier: url)
  }

  @Test("A client refreshes the token and decodes the retried response")
  func throughClient() async throws {
    let configuration = URLSessionConfiguration.ephemeral
    configuration.protocolClasses = [MockURLProtocol.self]
    let tokens = TestTokens()
    let interceptor = HTTPAuthenticationInterceptor(tokenProvider: tokens, allowedHosts: ["api.example.com"])
    let client = Client(session: URLSession(configuration: configuration), interceptors: [interceptor])

    let request = ItemRequest(path: "/items/\(UUID().uuidString)")
    let received = FieldRecorder()
    try await stub(request.url, answers: [(401, "expired"), (200, #"{"id":7}"#)], received: received)

    #expect(try await client.object(for: request) == Item(id: 7))
    #expect(received.values == ["Bearer old", "Bearer new"])
    #expect(await tokens.refreshCalls == 1)
  }
}
