//
//  IdempotencyKeyTests.swift
//
//  Created by Waqar Malik on 12/18/26.
//

import Foundation
import HTTPRequestable
import HTTPTypes
import MockURLProtocol
import Synchronization
import Testing
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

/// Sets the `Idempotency-Key` of each attempt to what `key` returns for the attempt number.
private final class KeyInterceptor: HTTPInterceptor {
  let count = Mutex(0)
  let key: @Sendable (Int) -> String?

  init(key: @escaping @Sendable (Int) -> String?) {
    self.key = key
  }

  func intercept(_ request: HTTPRequest, body: HTTPClientResponse.Body, next: @escaping NextHandler,
                 delegate: (any URLSessionTaskDelegate)?) async throws -> HTTPClientResponse {
    var request = request
    request.headerFields[.idempotencyKey] = key(count.withLock { $0 += 1; return $0 })
    return try await next(request, delegate)
  }
}

private struct Client: HTTPTransferable {
  let session: URLSession
  var requestModifiers: [any HTTPRequestModifier] = [HTTPIdempotencyKeyModifier()]
  var interceptors: [any HTTPInterceptor] = []
  var retryPolicy: RetryPolicy? = .keyed
}

private extension RetryPolicy {
  static let keyed = RetryPolicy(maxRetries: 2, initialDelay: 0.001, maxDelay: 0.01, retriesRequestsWithIdempotencyKey: true)
}

struct IdempotencyKeyTests {
  /// The `Idempotency-Key` of every request that reached the server, in order.
  private actor Received {
    var keys: [String?] = []

    func append(_ key: String?) {
      keys.append(key)
    }
  }

  private let received = Received()
  private let session: URLSession = {
    let configuration = URLSessionConfiguration.ephemeral
    configuration.protocolClasses = [MockURLProtocol.self]
    return URLSession(configuration: configuration)
  }()

  private func request(_ method: HTTPRequest.Method = .post, key: String? = nil) -> HTTPRequest {
    var request = HTTPRequest(method: method, scheme: "https", authority: "api.example.com", path: "/pay/\(UUID().uuidString)")
    request.headerFields[.idempotencyKey] = key
    return request
  }

  /// Answers requests to `url` with `statuses` in turn. `MockURLProtocol` removes a handler once it has
  /// answered, so each registers the next.
  private func stub(_ url: URL, statuses: [Int] = [503, 503, 200]) async throws {
    guard let status = statuses.first else { return }
    let received = received
    try await MockURLProtocol.setRequestHandler({ request in
      await received.append(request.value(forHTTPHeaderField: "Idempotency-Key"))
      try await stub(url, statuses: Array(statuses.dropFirst()))
      return (Data(), HTTPURLResponse(url: url, statusCode: status, httpVersion: "HTTP/1.1", headerFields: nil)!)
    }, forIdentifier: url)
  }

  // MARK: Modifier

  @Test("A key is added to POST and PATCH only", arguments: [
    (HTTPRequest.Method.post, true), (.patch, true), (.get, false), (.put, false), (.delete, false)
  ])
  func addsKey(method: HTTPRequest.Method, isAdded: Bool) async throws {
    let modified = try await request(method).modify([HTTPIdempotencyKeyModifier()], for: nil)
    #expect((modified.headerFields[.idempotencyKey].flatMap(UUID.init(uuidString:)) != nil) == isAdded)
  }

  @Test("A key the request already has is kept")
  func keepsKey() async throws {
    let modified = try await request(key: "order-1").modify([HTTPIdempotencyKeyModifier()], for: nil)
    #expect(modified.headerFields[.idempotencyKey] == "order-1")
  }

  @Test("Each request gets its own key")
  func uniqueKeys() async throws {
    let modifier = HTTPIdempotencyKeyModifier()
    let first = try await request().modify([modifier], for: nil)
    let second = try await request().modify([modifier], for: nil)
    #expect(first.headerFields[.idempotencyKey] != second.headerFields[.idempotencyKey])
  }

  @Test("No key is added for a host that is not allowed")
  func allowedHosts() async throws {
    let modified = try await request().modify([HTTPIdempotencyKeyModifier(allowedHosts: ["other.example.com"])], for: nil)
    #expect(modified.headerFields[.idempotencyKey] == nil)
  }

  // MARK: Policy

  @Test("A POST may be retried only with a key and the option")
  func policy() {
    #expect(RetryPolicy.keyed.allowsRetry(for: request(key: "a")))
    #expect(!RetryPolicy.keyed.allowsRetry(for: request()))
    #expect(!RetryPolicy.keyed.allowsRetry(for: request(key: "")))
    #expect(!RetryPolicy.keyed.allowsRetry(for: .post))
    #expect(!RetryPolicy.default.allowsRetry(for: request(key: "a")))
    #expect(RetryPolicy.default.allowsRetry(for: request(.get)))
    #expect(RetryPolicy(retriesNonIdempotentRequests: true).allowsRetry(for: request()))
  }

  // MARK: Retries

  @Test("A client retries a POST with the same key")
  func clientRetries() async throws {
    let request = request()
    try await stub(#require(request.url))
    let response = try await Client(session: session).performRequest(request, httpBody: Data("x".utf8))
    #expect(response.status == .ok)
    let keys = await received.keys
    #expect(keys.count == 3)
    #expect(Set(keys).count == 1)
    #expect(keys.first != .some(nil))
  }

  @Test("A session retries a POST with a key, and not one without", arguments: [("order-1", 3), (nil, 1)])
  func sessionRetries(key: String?, attempts: Int) async throws {
    let request = request(key: key)
    try await stub(#require(request.url))
    _ = try await session.performRequest(request, httpBody: nil, retryPolicy: .keyed)
    #expect(await received.keys == Array(repeating: key, count: attempts))
  }

  @Test("A POST with a key is not retried without the option")
  func optionIsOff() async throws {
    let request = request(key: "order-1")
    try await stub(#require(request.url))
    let policy = RetryPolicy(maxRetries: 2, initialDelay: 0.001, maxDelay: 0.01)
    _ = try await Client(session: session, retryPolicy: policy).performRequest(request, httpBody: nil)
    #expect(await received.keys == ["order-1"])
  }

  @Test("A POST is not retried when an interceptor changes or removes its key")
  func interceptorChangesKey() async throws {
    for interceptor in [KeyInterceptor { "attempt-\($0)" }, KeyInterceptor { _ in nil }] {
      let request = request(key: "order-1")
      try await stub(#require(request.url))
      let response = try await Client(session: session, interceptors: [interceptor]).performRequest(request, httpBody: nil)
      #expect(response.status == .serviceUnavailable)
    }
    #expect(await received.keys == ["attempt-1", nil])
  }

  @Test("A POST is not retried when only an interceptor adds a key")
  func interceptorAddsKey() async throws {
    let request = request()
    try await stub(#require(request.url))
    let client = Client(session: session, requestModifiers: [], interceptors: [KeyInterceptor { "attempt-\($0)" }])
    let response = try await client.performRequest(request, httpBody: nil)
    #expect(response.status == .serviceUnavailable)
    #expect(await received.keys == ["attempt-1"])
  }
}
