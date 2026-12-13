//
//  ResponseLoggingInterceptorTests.swift
//
//  Created by Waqar Malik on 12/12/26.
//

import Foundation
@testable import HackerNewsKit
import HTTPRequestable
import HTTPTypes
import Synchronization
import Testing

/// Collects the entries an interceptor logs.
private final class LogRecorder: Sendable {
  private let storage = Mutex<[String]>([])

  var entries: [String] {
    storage.withLock { $0 }
  }

  var log: @Sendable (String) -> Void {
    { entry in self.storage.withLock { $0.append(entry) } }
  }
}

@Suite("ResponseLoggingInterceptor")
struct ResponseLoggingInterceptorTests {
  private let request: HTTPRequest = {
    var request = HTTPRequest(method: .get, scheme: "https", authority: "hacker-news.firebaseio.com",
                              path: "/v0/item/8863.json?auth=SECRET&print=pretty")
    request.headerFields[.authorization] = "Bearer SECRET"
    return request
  }()

  private func respond(status: HTTPResponse.Status, headerFields: HTTPFields = [:]) -> HTTPInterceptor.NextHandler {
    { request, _ in
      var response = HTTPResponse(status: status)
      response.headerFields = headerFields
      return HTTPClientResponse(request: request, response: response, responseData: Data(#"{"token":"SECRET"}"#.utf8))
    }
  }

  /// Matches `← <status> GET <redacted URL> (<n> ms)`.
  private func expectStatusLine(_ entry: String?, status: Int, sourceLocation: SourceLocation = #_sourceLocation) {
    let prefix = "← \(status) GET https://hacker-news.firebaseio.com/v0/item/8863.json?auth&print ("
    #expect(entry?.hasPrefix(prefix) == true, "\(entry ?? "nil")", sourceLocation: sourceLocation)
    #expect(entry?.split(separator: "\n").first?.hasSuffix(" ms)") == true, sourceLocation: sourceLocation)
  }

  @Test("Logs the status, method and redacted URL, and returns the response unchanged")
  func logsResponse() async throws {
    let recorder = LogRecorder()
    let interceptor = ResponseLoggingInterceptor(log: recorder.log)

    let response = try await interceptor.intercept(request, next: respond(status: .ok), delegate: nil)

    #expect(response.status == .ok)
    #expect(response.responseData == Data(#"{"token":"SECRET"}"#.utf8))
    #expect(recorder.entries.count == 1)
    expectStatusLine(recorder.entries.first, status: 200)
  }

  @Test("Logs error statuses too")
  func logsErrorStatus() async throws {
    let recorder = LogRecorder()
    let interceptor = ResponseLoggingInterceptor(log: recorder.log)

    _ = try await interceptor.intercept(request, next: respond(status: .notFound), delegate: nil)
    expectStatusLine(recorder.entries.first, status: 404)
  }

  @Test("Logs header fields, redacted, only when asked")
  func logsHeaderFields() async throws {
    let fields: HTTPFields = [.contentType: "application/json", .setCookie: "session=SECRET; Path=/"]

    let quiet = LogRecorder()
    _ = try await ResponseLoggingInterceptor(log: quiet.log)
      .intercept(request, next: respond(status: .ok, headerFields: fields), delegate: nil)
    #expect(quiet.entries.first?.contains("\n") == false)

    let verbose = LogRecorder()
    _ = try await ResponseLoggingInterceptor(logsHeaderFields: true, log: verbose.log)
      .intercept(request, next: respond(status: .ok, headerFields: fields), delegate: nil)
    let lines = try #require(verbose.entries.first).split(separator: "\n").map(String.init)
    #expect(lines.dropFirst() == ["Content-Type: application/json", "Set-Cookie: session=<redacted>"])
  }

  @Test("Logs a failure by its type and code, never its description, and rethrows it")
  func logsFailure() async throws {
    let recorder = LogRecorder()
    let interceptor = ResponseLoggingInterceptor(log: recorder.log)
    let failingURL = try #require(request.url)
    let next: HTTPInterceptor.NextHandler = { _, _ in
      throw URLError(.notConnectedToInternet, userInfo: [NSURLErrorFailingURLErrorKey: failingURL])
    }

    await #expect(throws: URLError.self) {
      _ = try await interceptor.intercept(request, next: next, delegate: nil)
    }
    let entry = try #require(recorder.entries.first)
    #expect(entry.hasPrefix("✕ GET https://hacker-news.firebaseio.com/v0/item/8863.json?auth&print ("))
    #expect(entry.hasSuffix(" ms): URLError -1009"))
  }

  @Test("Error summaries never include a description", arguments: [
    (URLError(.timedOut) as any Error, "URLError -1001"),
    (CancellationError(), "cancelled"),
    (DecodingError.dataCorrupted(.init(codingPath: [], debugDescription: "token=SECRET")), "DecodingError")
  ])
  func summaries(error: any Error, expected: String) {
    #expect(ResponseLoggingInterceptor.summary(of: error) == expected)
  }

  @Test("Nothing logged contains a secret")
  func neverLogsSecrets() async throws {
    let recorder = LogRecorder()
    let interceptor = ResponseLoggingInterceptor(logsHeaderFields: true, log: recorder.log)
    let fields: HTTPFields = [.location: "https://example.com/cb?code=SECRET", .setCookie: "s=SECRET"]
    _ = try await interceptor.intercept(request, next: respond(status: .found, headerFields: fields), delegate: nil)
    _ = try? await interceptor.intercept(request, next: { _, _ in throw URLError(.timedOut) }, delegate: nil)

    #expect(recorder.entries.count == 2)
    #expect(recorder.entries.allSatisfy { !$0.contains("SECRET") })
  }
}
