//
//  HTTPStatusErrorTests.swift
//
//  Created by Waqar Malik on 12/12/26.
//

import Foundation
@testable import HTTPRequestable
import HTTPTypes
import MockURLProtocol
import Testing
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

private struct ProblemRequest: HTTPRequestConfigurable {
  typealias ResultType = Data
  let environment = HTTPEnvironment(authority: "api.example.com")
  let path = "/status-error/\(UUID().uuidString)"
  var queryItems: [URLQueryItem] = []
  var headerFields: HTTPFields = [:]
}

private struct SmallLimitRequest: HTTPRequestConfigurable {
  typealias ResultType = Data
  let environment = HTTPEnvironment(authority: "api.example.com")
  let path = "/status-error/\(UUID().uuidString)"
  var queryItems: [URLQueryItem] = []
  var headerFields: HTTPFields = [:]
  var maxErrorBodySize: Int { 4 }
}

private struct Problem: Decodable, Equatable {
  let message: String
}

struct HTTPStatusErrorTests {
  private let session: URLSession = {
    let configuration = URLSessionConfiguration.ephemeral
    configuration.protocolClasses = [MockURLProtocol.self]
    return URLSession(configuration: configuration)
  }()

  private let request = HTTPRequest(method: .get, scheme: "https", authority: "api.example.com", path: "/")

  // MARK: Response and headers

  @Test("A thrown error carries the response's header fields")
  func carriesHeaderFields() async throws {
    let problem = ProblemRequest()
    let url = try problem.url
    try await MockURLProtocol.setRequestHandler({ _ in
      let response = HTTPURLResponse(url: url, statusCode: 429, httpVersion: "HTTP/1.1",
                                     headerFields: ["Retry-After": "120", "Content-Type": "application/json"])!
      return (Data(#"{"message":"slow down"}"#.utf8), response)
    }, forIdentifier: url)

    let error = await #expect(throws: HTTPStatusError.self) {
      _ = try await session.object(for: problem)
    }
    #expect(error?.status == .tooManyRequests)
    #expect(error?.headerFields[.retryAfter] == "120")
    #expect(error?.response.headerFields[.contentType] == "application/json")
    #expect(try error?.decode(Problem.self) == Problem(message: "slow down"))
  }

  @Test("HTTPResponse.error carries the response, with no body")
  func responseErrorCarriesHeaders() {
    var response = HTTPResponse(status: .unauthorized)
    response.headerFields[.wwwAuthenticate] = #"Bearer realm="api""#
    let error = response.error
    #expect(error?.headerFields[.wwwAuthenticate] == #"Bearer realm="api""#)
    #expect(error?.data.isEmpty == true)
    #expect(error?.isTruncated == false)
  }

  @Test("init(status:data:) builds a response with no header fields")
  func statusInitializer() {
    let error = HTTPStatusError(status: .notFound, data: Data("missing".utf8))
    #expect(error.response == HTTPResponse(status: .notFound))
    #expect(error.headerFields.isEmpty)
    #expect(error.data == Data("missing".utf8))
  }

  // MARK: Body size

  @Test("An in-memory body up to the limit is kept whole")
  func keepsBodyAtLimit() {
    let body = Data(repeating: 0x61, count: HTTPStatusError.defaultMaxBodySize)
    let error = HTTPClientResponse(request: request, response: HTTPResponse(status: .badGateway), responseData: body).error
    #expect(error?.data == body)
    #expect(error?.isTruncated == false)
  }

  @Test("An in-memory body over the limit is cut to it")
  func truncatesLongBody() {
    let body = Data(repeating: 0x61, count: HTTPStatusError.defaultMaxBodySize + 1)
    let error = HTTPClientResponse(request: request, response: HTTPResponse(status: .badGateway), responseData: body).error
    #expect(error?.data == body.prefix(HTTPStatusError.defaultMaxBodySize))
    #expect(error?.isTruncated == true)
  }

  @Test("Only the first part of a long downloaded body is read")
  func truncatesDownloadedBody() throws {
    let file = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    let body = Data(repeating: 0x62, count: HTTPStatusError.defaultMaxBodySize * 4)
    try body.write(to: file)
    defer { try? FileManager.default.removeItem(at: file) }

    let error = HTTPClientResponse(request: request, response: HTTPResponse(status: .notFound), responseFileURL: file).error
    #expect(error?.data == body.prefix(HTTPStatusError.defaultMaxBodySize))
    #expect(error?.isTruncated == true)
  }

  @Test("A downloaded body that can't be read is empty")
  func unreadableDownloadIsEmpty() {
    let file = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    let error = HTTPClientResponse(request: request, response: HTTPResponse(status: .notFound), responseFileURL: file).error
    #expect(error?.data.isEmpty == true)
    #expect(error?.isTruncated == false)
  }

  @Test("A request's maxErrorBodySize sets the limit the default validateResponse uses")
  func requestSetsLimit() async throws {
    let problem = SmallLimitRequest()
    let url = try problem.url
    try await MockURLProtocol.setRequestHandler({ _ in
      let response = HTTPURLResponse(url: url, statusCode: 500, httpVersion: "HTTP/1.1", headerFields: [:])!
      return (Data("0123456789".utf8), response)
    }, forIdentifier: url)

    let error = await #expect(throws: HTTPStatusError.self) {
      _ = try await session.object(for: problem)
    }
    #expect(error?.data == Data("0123".utf8))
    #expect(error?.isTruncated == true)
  }

  @Test("The protocol's default limit is 64 KiB")
  func defaultLimit() {
    #expect(HTTPStatusError.defaultMaxBodySize == 64 * 1024)
    #expect(ProblemRequest().maxErrorBodySize == HTTPStatusError.defaultMaxBodySize)
  }

  @Test("error(maxBodySize:) and validateStatus(maxErrorBodySize:) take a limit", arguments: [
    (0, "", true), (-1, "", true), (3, "abc", true), (6, "abcdef", false), (Int.max, "abcdef", false)
  ])
  func explicitLimit(limit: Int, kept: String, isTruncated: Bool) throws {
    let file = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    try Data("abcdef".utf8).write(to: file)
    defer { try? FileManager.default.removeItem(at: file) }
    let inMemory = HTTPClientResponse(request: request, response: HTTPResponse(status: .badRequest),
                                      responseData: Data("abcdef".utf8))
    let download = HTTPClientResponse(request: request, response: HTTPResponse(status: .badRequest), responseFileURL: file)

    for response in [inMemory, download] {
      let expected = HTTPStatusError(response: HTTPResponse(status: .badRequest), data: Data(kept.utf8), isTruncated: isTruncated)
      #expect(response.error(maxBodySize: limit) == expected)
      #expect(throws: expected) {
        try response.validateStatus(maxErrorBodySize: limit)
      }
    }
  }

  // MARK: Decoding

  @Test("decode(_:) decodes the body and throws the decoder's error for one that isn't valid")
  func decodesBody() throws {
    let error = HTTPStatusError(status: .badRequest, data: Data(#"{"message":"bad"}"#.utf8))
    #expect(try error.decode(Problem.self) == Problem(message: "bad"))

    let page = HTTPStatusError(status: .badRequest, data: Data("<html>".utf8))
    #expect(throws: DecodingError.self) {
      try page.decode(Problem.self)
    }
  }

  @Test("decode(_:using:) uses the given decoder")
  func decodesWithDecoder() throws {
    struct Wrapped: Decodable, Equatable { let errorCode: Int }
    let decoder = JSONDecoder()
    decoder.keyDecodingStrategy = .convertFromSnakeCase
    let error = HTTPStatusError(status: .badRequest, data: Data(#"{"error_code":7}"#.utf8))
    #expect(try error.decode(Wrapped.self, using: decoder) == Wrapped(errorCode: 7))
  }

  // MARK: Content type and text

  private func error(_ body: Data, contentType: String?, isTruncated: Bool = false) -> HTTPStatusError {
    var response = HTTPResponse(status: .badGateway)
    response.headerFields[.contentType] = contentType
    return HTTPStatusError(response: response, data: body, isTruncated: isTruncated)
  }

  @Test("contentType is parsed from the response, and nil when missing or invalid")
  func contentType() {
    let json = error(Data("{}".utf8), contentType: "application/json; charset=utf-8")
    #expect(json.contentType?.mimeType == "application/json")
    #expect(json.contentType?.parameters["charset"] == "utf-8")
    #expect(HTTPContentType.json.matches(json.contentType!))
    #expect(!HTTPContentType.json.matches(error(Data(), contentType: "text/html").contentType!))
    #expect(error(Data(), contentType: nil).contentType == nil)
    #expect(error(Data(), contentType: "not a type").contentType == nil)
  }

  @Test("An HTML or plain-text body can't be decoded but can be read as text", arguments: [
    ("<html><body>Bad gateway</body></html>", "text/html; charset=utf-8"),
    ("upstream connect error", "text/plain"),
    ("upstream connect error", nil)
  ])
  func nonJSONBodyAsText(body: String, contentType: String?) {
    let error = error(Data(body.utf8), contentType: contentType)
    #expect(throws: DecodingError.self) {
      try error.decode(Problem.self)
    }
    #expect(error.text == body)
  }

  @Test("text uses the charset", arguments: [
    ("café", String.Encoding.isoLatin1, "text/plain; charset=ISO-8859-1"),
    ("café", .isoLatin1, "text/plain; charset=latin1"),
    ("café €", .windowsCP1252, "text/plain; charset=windows-1252"),
    ("café", .utf16BigEndian, "text/plain; charset=utf-16be"),
    ("café", .utf16LittleEndian, "text/plain; charset=UTF-16LE"),
    ("cafe", .ascii, "text/plain; charset=us-ascii"),
    ("café", .utf8, #"text/plain; charset="utf-8""#)
  ])
  func textUsesCharset(text: String, encoding: String.Encoding, contentType: String) throws {
    let body = try #require(text.data(using: encoding))
    #expect(error(body, contentType: contentType).text == text)
  }

  @Test("A UTF-8 body cut mid-character still reads, with a replacement character")
  func truncatedUTF8() {
    let body = Data("café".utf8).dropLast()  // the second byte of "é" is cut
    let error = error(Data(body), contentType: "text/plain; charset=utf-8", isTruncated: true)
    #expect(error.text == "caf\u{FFFD}")
  }

  @Test("text is nil for an empty body or a charset it can't read")
  func textNil() {
    #expect(error(Data(), contentType: "text/plain").text == nil)
    #expect(error(Data("x".utf8), contentType: "text/plain; charset=shift_jis").text == nil)
  }

  @Test("A UTF-16 body cut mid-code-unit drops the odd byte")
  func truncatedUTF16() {
    let body = Data([0x61, 0x00, 0x62])  // "a" and half of "b", little-endian
    #expect(error(body, contentType: "text/plain; charset=utf-16le", isTruncated: true).text == "a")
  }

  @Test("The description never includes the text")
  func descriptionLeavesOutText() {
    let error = error(Data("<html>session=secret</html>".utf8), contentType: "text/html")
    #expect(error.text?.contains("secret") == true)
    #expect(!error.description.contains("secret"))
  }

  // MARK: Description

  @Test("The description names the code and its standard phrase", arguments: [
    (HTTPResponse.Status(code: 404), "Unacceptable HTTP status code: 404 Not Found"),
    (.serviceUnavailable, "Unacceptable HTTP status code: 503 Service Unavailable"),
    (HTTPResponse.Status(code: 404, reasonPhrase: "Nope"), "Unacceptable HTTP status code: 404 Not Found"),
    (HTTPResponse.Status(code: 499, reasonPhrase: "Client Closed Request"), "Unacceptable HTTP status code: 499 Client Closed Request"),
    (HTTPResponse.Status(code: 599), "Unacceptable HTTP status code: 599")
  ])
  func description(status: HTTPResponse.Status, expected: String) {
    let error = HTTPStatusError(status: status)
    #expect(error.description == expected)
    #expect(error.errorDescription == expected)
  }

  @Test("The description and NSError never include the body")
  func descriptionLeavesOutBody() {
    let error = HTTPStatusError(status: .unauthorized, data: Data("token=secret".utf8))
    #expect(!error.description.contains("secret"))
    let nsError = error as NSError
    #expect(nsError.domain == "HTTPRequestable.HTTPStatusError")
    #expect(nsError.code == 401)
    #expect(nsError.localizedDescription == "Unacceptable HTTP status code: 401 Unauthorized")
    #expect(!nsError.userInfo.values.contains { "\($0)".contains("secret") })
  }

  // MARK: Classification

  @Test("Statuses are sorted into client and server errors", arguments: [
    (400, true, false), (404, true, false), (499, true, false),
    (500, false, true), (503, false, true), (302, false, false)
  ])
  func classification(code: Int, isClientError: Bool, isServerError: Bool) {
    let error = HTTPStatusError(status: HTTPResponse.Status(code: code))
    #expect(error.isClientError == isClientError)
    #expect(error.isServerError == isServerError)
  }

  @Test("isRetryable(under:) follows the retry policy")
  func retryable() {
    #expect(HTTPStatusError(status: .tooManyRequests).isRetryable())
    #expect(HTTPStatusError(status: .serviceUnavailable).isRetryable())
    #expect(!HTTPStatusError(status: .internalServerError).isRetryable())
    #expect(!HTTPStatusError(status: .notFound).isRetryable())

    let policy = RetryPolicy(retryableStatuses: [.internalServerError])
    #expect(HTTPStatusError(status: .internalServerError).isRetryable(under: policy))
    #expect(!HTTPStatusError(status: .tooManyRequests).isRetryable(under: policy))
  }
}
