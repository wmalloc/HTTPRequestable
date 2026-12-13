//
//  HTTPStatusError.swift
//
//  Created by Waqar Malik on 12/7/26.
//

import Foundation
import HTTPTypes
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

/// The error thrown when a response's status is outside `2xx`, carrying the response so callers can
/// read a server's error payload and headers such as `Retry-After` or `WWW-Authenticate`.
///
/// ```swift
/// do {
///   let article = try await client.object(for: request)
/// } catch let error as HTTPStatusError where error.status == .badRequest {
///   let apiError = try error.decode(APIError.self)
/// }
/// ```
///
/// The body is kept up to ``HTTPRequestConfigurable/maxErrorBodySize`` bytes, by default
/// ``defaultMaxBodySize``. It is never part of the error's description or its
/// `NSError` user info, so logging the error does not log tokens or personal data an error page may hold.
///
/// Bridges to `NSError` with the status code as its `code`.
public struct HTTPStatusError: LocalizedError, Hashable, Sendable {
  /// The most body bytes an error built from a response keeps unless a request sets its own
  /// ``HTTPRequestConfigurable/maxErrorBodySize``: 64 KiB. A longer body is cut to the limit and
  /// ``isTruncated`` is `true`.
  public static let defaultMaxBodySize = 64 * 1024

  /// The response, with its status and header fields.
  public let response: HTTPResponse

  /// The response body, often a server error payload. Empty when the response had none, and at most
  /// the request's ``HTTPRequestConfigurable/maxErrorBodySize`` bytes when the error was built from a
  /// response.
  public let data: Data

  /// Whether ``data`` holds only the start of a longer body, cut at the size limit.
  public let isTruncated: Bool

  /// Creates an error for a response whose status is outside `2xx`.
  /// - Parameters:
  ///   - response: The response, with its status and header fields.
  ///   - data: The response body, kept as given.
  ///   - isTruncated: Whether `data` is only the start of a longer body.
  public init(response: HTTPResponse, data: Data = Data(), isTruncated: Bool = false) {
    self.response = response
    self.data = data
    self.isTruncated = isTruncated
  }

  /// Creates an error for a status outside `2xx`, with no header fields.
  /// - Parameters:
  ///   - status: The response status.
  ///   - data: The response body, kept as given.
  public init(status: HTTPResponse.Status, data: Data = Data()) {
    self.init(response: HTTPResponse(status: status), data: data)
  }

  /// The response status.
  public var status: HTTPResponse.Status {
    response.status
  }

  /// The response header fields.
  public var headerFields: HTTPFields {
    response.headerFields
  }

  /// Whether the status is a client error, `4xx`.
  public var isClientError: Bool {
    status.kind == .clientError
  }

  /// Whether the status is a server error, `5xx`.
  public var isServerError: Bool {
    status.kind == .serverError
  }

  /// Whether `policy` retries this status, so a caller deciding by itself agrees with the client.
  /// - Parameter policy: The retry policy; defaults to ``RetryPolicy/default``, which retries `429` and `503`.
  /// - Returns: `true` when the status is in the policy's ``RetryPolicy/retryableStatuses``.
  public func isRetryable(under policy: RetryPolicy = .default) -> Bool {
    policy.retryableStatuses.contains(status)
  }

  /// Decodes the response body, such as a server's JSON error payload.
  /// - Parameters:
  ///   - type: The type to decode.
  ///   - decoder: The decoder to use; defaults to a new `JSONDecoder`.
  /// - Returns: The decoded value.
  /// - Throws: The decoder's error when ``data`` is not a valid `T`, including when it was truncated.
  public func decode<T: Decodable>(_ type: T.Type = T.self, using decoder: JSONDecoder = JSONDecoder()) throws -> T {
    try decoder.decode(type, from: data)
  }

  /// The response's `Content-Type`, or `nil` when it has none or it isn't a valid media type.
  ///
  /// Check it before decoding a body that may be JSON, HTML or plain text:
  ///
  /// ```swift
  /// if let type = error.contentType, HTTPContentType.json.matches(type) {
  ///   let apiError = try error.decode(APIError.self)
  /// }
  /// ```
  public var contentType: HTTPContentType? {
    headerFields[.contentType].flatMap(HTTPContentType.init(rawValue:))
  }

  /// The body as text, decoded with the `charset` of its ``contentType``, or UTF-8 when it names none.
  ///
  /// Use it for error pages that aren't JSON, such as HTML or plain text. UTF-8 is decoded leniently,
  /// so a body cut at the size limit (see ``isTruncated``) or with invalid bytes still gives text, with
  /// `U+FFFD` in place of what couldn't be read. UTF-16, ISO-8859-1, Windows-1252 and US-ASCII are also
  /// read; for UTF-16 a trailing odd byte is left out. Like ``data``, the text is never part of the error's description.
  ///
  /// `nil` when the body is empty, its charset is not one of those, or it isn't valid in that charset.
  public var text: String? {
    guard !data.isEmpty else {
      return nil
    }
    guard let charset = contentType?.parameters["charset"]?.lowercased() else {
      return String(decoding: data, as: UTF8.self)
    }
    switch charset {
    case "utf-8", "utf8", "us-ascii", "ascii":
      // US-ASCII is a subset of UTF-8.
      return String(decoding: data, as: UTF8.self)
    case "iso-8859-1", "latin1", "latin-1":
      return String(data: data, encoding: .isoLatin1)
    case "windows-1252", "cp1252":
      return String(data: data, encoding: .windowsCP1252)
    case "utf-16":
      return String(data: wholeUTF16CodeUnits, encoding: .utf16)
    case "utf-16le":
      return String(data: wholeUTF16CodeUnits, encoding: .utf16LittleEndian)
    case "utf-16be":
      return String(data: wholeUTF16CodeUnits, encoding: .utf16BigEndian)
    default:
      return nil
    }
  }

  /// ``data`` without a trailing odd byte, which a body cut at the size limit can end with, so UTF-16
  /// decodes the same on every platform.
  private var wholeUTF16CodeUnits: Data {
    data.count.isMultiple(of: 2) ? data : Data(data.dropLast())
  }

  public var errorDescription: String? {
    description
  }
}

extension HTTPStatusError {
  /// An error for `response` with at most `maxBodySize` bytes of `body`, read from disk for a `.file`
  /// body. A file that can't be read gives an empty body, and a negative limit keeps none of it.
  init(response: HTTPResponse, body: HTTPClientResponse.Body, maxBodySize: Int) {
    let limit = max(0, maxBodySize)
    var data: Data
    switch body {
    case .data(let bodyData):
      data = bodyData
    case .file(let url):
      data = (try? Self.readFile(url, limit: limit)) ?? Data()
    case .empty:
      data = Data()
    }
    let isTruncated = data.count > limit
    if isTruncated {
      data = Data(data.prefix(limit))
    }
    self.init(response: response, data: data, isTruncated: isTruncated)
  }

  /// The file's contents when they fit in `limit` bytes, memory-mapped where that is safe so a large
  /// limit doesn't copy a large file onto the heap. Otherwise the first `limit + 1` bytes, one past the
  /// limit so the caller can tell the file is longer, without reading the rest.
  private static func readFile(_ url: URL, limit: Int) throws -> Data {
    let handle = try FileHandle(forReadingFrom: url)
    defer { try? handle.close() }
    let size = try handle.seekToEnd()
    if size <= UInt64(limit) {
      // A file that grows after this check is still cut to the limit by the caller.
      return try Data(contentsOf: url, options: .mappedIfSafe)
    }
    try handle.seek(toOffset: 0)
    return try handle.read(upToCount: limit == .max ? limit : limit + 1) ?? Data()
  }
}

extension HTTPStatusError: CustomStringConvertible {
  /// `Unacceptable HTTP status code: 404 Not Found`. The phrase is the standard one for the code, or the
  /// response's own when the code has none; the body is never included.
  public var description: String {
    let phrase = status.standardReasonPhrase ?? status.reasonPhrase
    return phrase.isEmpty ? "Unacceptable HTTP status code: \(status.code)"
      : "Unacceptable HTTP status code: \(status.code) \(phrase)"
  }
}

extension HTTPStatusError: CustomNSError {
  public static var errorDomain: String {
    "HTTPRequestable.HTTPStatusError"
  }

  public var errorCode: Int {
    status.code
  }

  public var errorUserInfo: [String: Any] {
    [NSLocalizedDescriptionKey: description]
  }
}

extension HTTPResponse.Status {
  /// The reason phrase HTTPTypes defines for this code, such as `Not Found` for `404`, or `nil` for a
  /// code it doesn't name. Responses from `URLSession` carry no reason phrase of their own.
  var standardReasonPhrase: String? {
    Self.standardReasonPhrases[code]
  }

  private static let standardReasonPhrases: [Int: String] = Dictionary(uniqueKeysWithValues: [
    .continue, .switchingProtocols, .earlyHints,
    .ok, .created, .accepted, .nonAuthoritativeInformation, .noContent, .resetContent, .partialContent,
    .multipleChoices, .movedPermanently, .found, .seeOther, .notModified, .temporaryRedirect, .permanentRedirect,
    .badRequest, .unauthorized, .forbidden, .notFound, .methodNotAllowed, .notAcceptable,
    .proxyAuthenticationRequired, .requestTimeout, .conflict, .gone, .lengthRequired, .preconditionFailed,
    .contentTooLarge, .uriTooLong, .unsupportedMediaType, .rangeNotSatisfiable, .expectationFailed,
    .misdirectedRequest, .unprocessableContent, .tooEarly, .upgradeRequired, .preconditionRequired,
    .tooManyRequests, .requestHeaderFieldsTooLarge, .unavailableForLegalReasons,
    .internalServerError, .notImplemented, .badGateway, .serviceUnavailable, .gatewayTimeout,
    .httpVersionNotSupported, .networkAuthenticationRequired
  ].map { (status: HTTPResponse.Status) in (status.code, status.reasonPhrase) })
}
