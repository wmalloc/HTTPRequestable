//
//  InterceptorChainTests.swift
//
//  Created by Waqar Malik on 12/16/26.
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

/// Moves every request to `host`.
private struct MoveModifier: HTTPRequestModifier {
  let host: String

  func modify(_ request: inout HTTPRequest, for session: URLSession?) async throws {
    request.authority = host
  }
}

/// Moves every request to plain `http`.
private struct DowngradeModifier: HTTPRequestModifier {
  func modify(_ request: inout HTTPRequest, for session: URLSession?) async throws {
    request.scheme = "http"
  }
}

/// Adds a number that goes up each time it runs.
private final class CountingModifier: HTTPRequestModifier {
  let count = Mutex(0)

  func modify(_ request: inout HTTPRequest, for session: URLSession?) async throws {
    request.headerFields[.idempotencyKey] = count.withLock { $0 += 1; return "key-\($0)" }
  }
}

/// Records each request and body it sees, and answers with `results` in turn instead of sending anything.
private final class StubInterceptor: HTTPInterceptor {
  struct Seen {
    let request: HTTPRequest
    let body: HTTPClientResponse.Body
  }

  let seen = Mutex<[Seen]>([])
  let results: [Result<HTTPResponse.Status, URLError>]

  init(_ results: [Result<HTTPResponse.Status, URLError>] = [.success(.ok)]) {
    self.results = results
  }

  func intercept(_ request: HTTPRequest, body: HTTPClientResponse.Body, next: @escaping NextHandler,
                 delegate: (any URLSessionTaskDelegate)?) async throws -> HTTPClientResponse {
    let index = seen.withLock { seen in
      seen.append(Seen(request: request, body: body))
      return min(seen.count, results.count) - 1
    }
    return try HTTPClientResponse(request: request, response: HTTPResponse(status: results[index].get()), responseData: Data())
  }

  var requests: [HTTPRequest] {
    seen.withLock { $0.map(\.request) }
  }

  var bodies: [HTTPClientResponse.Body] {
    seen.withLock { $0.map(\.body) }
  }
}

/// Changes the method of every request.
private struct MethodInterceptor: HTTPInterceptor {
  let method: HTTPRequest.Method

  func intercept(_ request: HTTPRequest, body: HTTPClientResponse.Body, next: @escaping NextHandler,
                 delegate: (any URLSessionTaskDelegate)?) async throws -> HTTPClientResponse {
    var request = request
    request.method = method
    return try await next(request, delegate)
  }
}

private extension HTTPField.Name {
  static let idempotencyKey = #HTTPFieldName("Idempotency-Key")
}

private struct Client: HTTPTransferable {
  var session = URLSession(configuration: .ephemeral)
  var requestModifiers: [any HTTPRequestModifier] = []
  var interceptors: [any HTTPInterceptor] = []
  var retryPolicy: RetryPolicy? = RetryPolicy(maxRetries: 2, initialDelay: 0.001, maxDelay: 0.01)
}

struct InterceptorChainTests {
  private func request(_ method: HTTPRequest.Method = .get, host: String = "api.example.com") -> HTTPRequest {
    HTTPRequest(method: method, scheme: "https", authority: host, path: "/items")
  }

  // MARK: Modifiers

  /// Moves the request to `host`, then adds a token restricted to `api.example.com`.
  private func modifiers(movingTo host: String) -> [any HTTPRequestModifier] {
    [MoveModifier(host: host),
     HTTPRequestHeadersModifier(fields: [.authorization(bearerToken: "secret")], allowedHosts: ["api.example.com"])]
  }

  @Test("A modifier restricted to a host is skipped when an earlier modifier moved the request away from it")
  func movedAwayFromAllowedHost() async throws {
    let modified = try await request().modify(modifiers(movingTo: "other.example.com"), for: nil)
    #expect(modified.authority == "other.example.com")
    #expect(modified.headerFields[.authorization] == nil)
  }

  @Test("A modifier restricted to a host applies when an earlier modifier moved the request to it")
  func movedToAllowedHost() async throws {
    let modified = try await request(host: "other.example.com").modify(modifiers(movingTo: "api.example.com"), for: nil)
    #expect(modified.headerFields[.authorization] == "Bearer secret")
  }

  @Test("Credentials the request already carries are removed when a modifier changes the origin")
  func modifierChangesOrigin() async throws {
    let modified = try await request().modify(Array(modifiers(movingTo: "other.example.com").reversed()), for: nil)
    #expect(modified.authority == "other.example.com")
    #expect(modified.headerFields[.authorization] == nil)

    var original = request()
    original.headerFields[.cookie] = "session=abc"
    original.headerFields[.accept] = "application/json"
    let moved = try await original.modify(modifiers(movingTo: "other.example.com"), for: nil)
    #expect(moved.headerFields[.cookie] == nil)
    #expect(moved.headerFields[.accept] == "application/json")
  }

  @Test("Credentials are kept when a modifier leaves the origin unchanged")
  func modifierKeepsOrigin() async throws {
    let modified = try await request().modify(Array(modifiers(movingTo: "api.example.com").reversed()), for: nil)
    #expect(modified.headerFields[.authorization] == "Bearer secret")
  }

  @Test("A modifier cannot move https to http, unless the delegate's redirect policy allows it")
  func modifierDowngrade() async throws {
    let stub = StubInterceptor()
    let client = Client(requestModifiers: [DowngradeModifier()], interceptors: [stub])
    await #expect {
      _ = try await client.performRequest(request(), httpBody: nil)
    } throws: { ($0 as? URLError)?.code == .appTransportSecurityRequiresSecureConnection }
    #expect(stub.requests.isEmpty)

    _ = try await client.performRequest(request(), httpBody: nil, delegate: HTTPRedirectPolicy(blocksDowngrade: false))
    #expect(stub.requests.map(\.scheme) == ["http"])
  }

  // MARK: Retries

  @Test("Every retry runs the interceptors again, and the modifiers once")
  func retriesRunInterceptors() async throws {
    let stub = StubInterceptor([.success(.serviceUnavailable), .failure(URLError(.timedOut)), .success(.ok)])
    let client = Client(requestModifiers: [CountingModifier()], interceptors: [stub])
    let response = try await client.performRequest(request(), httpBody: nil)
    #expect(response.status == .ok)
    #expect(stub.requests.map { $0.headerFields[.idempotencyKey] } == ["key-1", "key-1", "key-1"])
  }

  @Test("When the retries are used up, the last response is returned")
  func retriesUsedUp() async throws {
    let stub = StubInterceptor([.success(.serviceUnavailable)])
    let response = try await Client(interceptors: [stub]).performRequest(request(), httpBody: nil)
    #expect(response.status == .serviceUnavailable)
    #expect(stub.requests.count == 3)
  }

  @Test("A POST is not retried, nor is anything without a policy")
  func notRetried() async throws {
    let stub = StubInterceptor([.success(.serviceUnavailable)])
    _ = try await Client(interceptors: [stub]).performRequest(request(.post), httpBody: nil)
    #expect(stub.requests.count == 1)
    _ = try await Client(interceptors: [stub], retryPolicy: nil).performRequest(request(), httpBody: nil)
    #expect(stub.requests.count == 2)
  }

  @Test("A GET that an interceptor sends as a POST is not retried")
  func methodChangedByInterceptor() async throws {
    let configuration = URLSessionConfiguration.ephemeral
    configuration.protocolClasses = [MockURLProtocol.self]
    var request = request()
    request.path = "/items/\(UUID().uuidString)"
    let url = try #require(request.url)
    // Answers once; a retry would find no handler and throw.
    try await MockURLProtocol.setRequestHandler({ _ in
      (Data(), HTTPURLResponse(url: url, statusCode: 503, httpVersion: "HTTP/1.1", headerFields: nil)!)
    }, forIdentifier: url)

    let client = Client(session: URLSession(configuration: configuration), interceptors: [MethodInterceptor(method: .post)])
    let response = try await client.performRequest(request, httpBody: nil)
    #expect(response.status == .serviceUnavailable)
    #expect(response.request.method == .post)
  }

  // MARK: Body

  @Test("Interceptors see the body that will be sent")
  func interceptorsSeeBody() async throws {
    let stub = StubInterceptor()
    let client = Client(interceptors: [stub])
    let data = Data("body".utf8)
    let file = URL(fileURLWithPath: "/tmp/upload.txt")
    _ = try await client.performRequest(request(), httpBody: nil)
    _ = try await client.performRequest(request(.post), httpBody: data)
    _ = try await client.upload(for: "https://api.example.com/items", from: data)
    _ = try await client.upload(for: "https://api.example.com/items", fromFile: file)
    _ = try await client.download(for: "https://api.example.com/items")

    let bodies = stub.bodies.map { body in
      switch body {
      case .data(let data): String(decoding: data, as: UTF8.self)
      case .file(let url): url.path
      case .empty: "empty"
      }
    }
    #expect(bodies == ["empty", "body", "body", "/tmp/upload.txt", "empty"])
  }
}
