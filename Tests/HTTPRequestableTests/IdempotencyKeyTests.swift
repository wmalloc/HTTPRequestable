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
  var requestModifiers: [any HTTPRequestModifier] = []
  var interceptors: [any HTTPInterceptor] = []
  var retryPolicy: RetryPolicy? = .keyed
}

private extension RetryPolicy {
  static let keyed = RetryPolicy(maxRetries: 2, initialDelay: 0.001, maxDelay: 0.01, retriesRequestsWithIdempotencyKey: true)
}

/// Has no `idempotencyKey`, so it uses the default.
private struct PlainRequest: HTTPRequestConfigurable {
  typealias ResultType = Void
  let environment = HTTPEnvironment(authority: "api.example.com")
  let method: HTTPMethod = .post
  var queryItems: [URLQueryItem] = []
  var headerFields: HTTPFields = [:]
}

private struct KeyedRequest: HTTPRequestConfigurable {
  typealias ResultType = Void
  let environment = HTTPEnvironment(authority: "api.example.com")
  let method: HTTPMethod = .post
  let path = "/pay/\(UUID().uuidString)"
  var queryItems: [URLQueryItem] = []
  var headerFields: HTTPFields = [:]
  let idempotencyKey: String? = UUID().uuidString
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

  // MARK: Request

  @Test("A request sends no key by default, and keeps one in its header fields")
  func defaultKey() throws {
    var request = PlainRequest()
    #expect(request.idempotencyKey == nil)
    #expect(try request.httpRequest.headerFields[.idempotencyKey] == nil)
    request.headerFields[.idempotencyKey] = "order-1"
    #expect(try request.httpRequest.headerFields[.idempotencyKey] == "order-1")
  }

  @Test("A request's key is sent, once, instead of one in its header fields")
  func requestKey() throws {
    var request = KeyedRequest()
    request.headerFields[.idempotencyKey] = "order-1"
    let key = try #require(request.idempotencyKey)
    #expect(try request.httpRequest.headerFields[values: .idempotencyKey] == [key])
    #expect(try request.urlRequest.value(forHTTPHeaderField: "Idempotency-Key") == key)
  }

  @Test("APIRequest sends the key it is given")
  func apiRequestKey() throws {
    let environment = HTTPEnvironment(authority: "api.example.com")
    let data = APIRequest<Data>(environment, method: .post, idempotencyKey: "a")
    let decoded = APIRequest<[Int]>(environment, method: .post, idempotencyKey: "b")
    let custom = APIRequest<Int>(environment, method: .post, idempotencyKey: "c") { $0.count }
    #expect(try data.httpRequest.headerFields[.idempotencyKey] == "a")
    #expect(try decoded.httpRequest.headerFields[.idempotencyKey] == "b")
    #expect(try custom.httpRequest.headerFields[.idempotencyKey] == "c")
    #expect(try APIRequest<Data>(environment).httpRequest.headerFields[.idempotencyKey] == nil)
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

  @Test("A client retries a POST with the request's key, and reuses it when the request is sent again")
  func clientRetries() async throws {
    let request = KeyedRequest()
    let client = Client(session: session)
    for _ in 1 ... 2 {
      try await stub(request.url)
      let response = try await client.performRequest(request)
      #expect(response.status == .ok)
    }
    #expect(await received.keys == Array(repeating: request.idempotencyKey, count: 6))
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
    let client = Client(session: session, interceptors: [KeyInterceptor { "attempt-\($0)" }])
    let response = try await client.performRequest(request, httpBody: nil)
    #expect(response.status == .serviceUnavailable)
    #expect(await received.keys == ["attempt-1"])
  }
}
