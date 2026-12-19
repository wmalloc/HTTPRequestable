//
//  HTTPRequestConfigurable.swift
//
//  Created by Waqar Malik on 10/17/23.
//

import Foundation
import HTTPTypes
import HTTPTypesFoundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

/// Method
public typealias HTTPMethod = HTTPRequest.Method

/// Synchronous transformer for converting data from one type to another.
///
/// This typealias defines a closure that takes an input value and returns
/// an output value, potentially throwing an error during the transformation.
/// It is `@Sendable`, so a request holding one can be sent to another task or actor.
///
/// ## Example
///
/// ```swift
/// let jsonTransformer: Transformer<Data, User> = { data in
///     try JSONDecoder().decode(User.self, from: data)
/// }
/// ```
public typealias Transformer<InputType, OutputType> = @Sendable (InputType) throws -> OutputType

/// URL/HTTP Request builder protocol
///
/// Requests are `Sendable`, so they can be built in one task and sent from another, for example in a task
/// group that fetches several items at once. Store only `Sendable` values in a request, and make its
/// ``responseDataTransformer`` capture only `Sendable` values.
public protocol HTTPRequestConfigurable: URLConvertible, URLRequestConvertible, HTTPRequestConvertible, Sendable {
  associatedtype ResultType

  /// Environment containing base URL and other configuration settings
  var environment: HTTPEnvironment { get }

  /// Method for the request, default is GET
  var method: HTTPMethod { get }

  /// Path to append to the base URL
  ///
  /// The path is split on `/` into segments; empty segments are removed. Use ``pathComponents`` instead
  /// when a segment comes from a value that may itself contain `/`, such as an ID or a file name.
  var path: String { get }

  /// The path segments to append to the environment's path, each percent-encoded on its own.
  ///
  /// A `/` inside a segment is sent as `%2F`, so a value cannot add segments of its own. Empty segments
  /// are removed. The default implementation splits ``path`` on `/`.
  ///
  /// ```swift
  /// var pathComponents: [String] { ["files", fileName] }  // "a/b.txt" → /files/a%2Fb.txt
  /// ```
  ///
  /// - Note: A segment of `.` or `..` makes ``URLConvertible/url`` throw, because servers resolve them and the request
  ///   could reach a different path.
  var pathComponents: [String] { get }

  /// Additional query items to include in the URL
  var queryItems: [URLQueryItem] { get mutating set }

  /// Additional headers to include in the request
  var headerFields: HTTPFields { get mutating set }

  /// Body data for the request, optional
  var httpBody: Data? { get }

  /// The `Idempotency-Key` to send with the request, or `nil`, the default, to send none.
  ///
  /// A server that supports the field uses the key to recognize a repeated request and not run it twice.
  /// Set ``RetryPolicy/retriesRequestsWithIdempotencyKey`` to retry requests such as `POST` that have one;
  /// every retry sends the same key. A key here replaces one in ``headerFields``.
  ///
  /// Store the key rather than computing it, so sending the same request value again counts as the same
  /// operation. A computed property that makes a new key is a new operation each time the request is sent.
  ///
  /// ```swift
  /// let idempotencyKey: String? = UUID().uuidString
  /// ```
  var idempotencyKey: String? { get }

  /// Synchronous transformer to convert raw response data to ResultType.
  ///
  /// This property provides a closure that transforms the HTTP response data
  /// into the expected result type. For most use cases, use the default
  /// implementations provided for common types like `Void`, `Data`, `String`,
  /// and `Decodable`.
  ///
  /// - Returns: A closure that converts `Data` to `ResultType`, or `nil` if
  ///   no transformation is needed.
  var responseDataTransformer: Transformer<Data, ResultType> { get }

  /// Checks a response before ``responseDataTransformer`` decodes it in `object(for:delegate:)`.
  ///
  /// The default accepts only successful (`2xx`) statuses, so an error page is never decoded as a
  /// result. Implement it to accept other statuses, to also check the content type with
  /// `HTTPClientResponse.validate()`, or to throw an error of your own built from the response body.
  ///
  /// ```swift
  /// func validateResponse(_ response: HTTPClientResponse) throws {
  ///   guard response.response.status.kind == .successful else {
  ///     throw try JSONDecoder().decode(APIError.self, from: response.responseData)
  ///   }
  /// }
  /// ```
  ///
  /// - Parameter response: The response, with its status, headers and body.
  /// - Throws: An error to stop the response from being decoded. The default throws
  ///   ``HTTPStatusError``, carrying the status and body, for a status outside `2xx`.
  func validateResponse(_ response: HTTPClientResponse) throws

  /// The most bytes of an error response's body the default ``validateResponse(_:)`` keeps in the
  /// ``HTTPStatusError`` it throws. A longer body is cut and the error's ``HTTPStatusError/isTruncated``
  /// is `true`; `0` keeps none. Defaults to ``HTTPStatusError/defaultMaxBodySize``, 64 KiB.
  ///
  /// The error keeps up to this much in memory for as long as it lives, so raise it only as far as your
  /// API's error documents need. A downloaded body that fits is memory-mapped rather than copied where
  /// possible, but a very large value such as `Int.max` still means a whole error download, however
  /// big, is kept with the error.
  ///
  /// ```swift
  /// var maxErrorBodySize: Int { 1024 * 1024 }  // an API with large error documents
  /// ```
  var maxErrorBodySize: Int { get }

  /// Whether the request may use plain `http` to a host that is not a loopback address. Defaults to `false`.
  ///
  /// When it is `false`, ``URLConvertible/url`` throws `URLError(.appTransportSecurityRequiresSecureConnection)` for such a
  /// request on every platform, so credentials and customer data are not sent in the clear. `localhost`,
  /// names under `.localhost`, `127.0.0.0/8` and `::1` are always allowed. On Apple platforms App Transport
  /// Security also applies, so a request that allows plain `http` needs an exception in the app's
  /// Info.plist as well.
  ///
  /// Allow it only for a development server, such as one on the local network or the Android emulator's
  /// `10.0.2.2`:
  ///
  /// ```swift
  /// var allowsInsecureHTTP: Bool { environment.host == "10.0.2.2" }
  /// ```
  var allowsInsecureHTTP: Bool { get }
}

/// Default implementation
public extension HTTPRequestConfigurable {
  /// Accepts only successful (`2xx`) statuses.
  ///
  /// - Throws: ``HTTPStatusError``, carrying the response and up to ``maxErrorBodySize`` bytes of its
  ///   body, for a status outside `2xx`.
  func validateResponse(_ response: HTTPClientResponse) throws {
    try response.validateStatus(maxErrorBodySize: maxErrorBodySize)
  }

  /// 64 KiB, ``HTTPStatusError/defaultMaxBodySize``.
  var maxErrorBodySize: Int {
    HTTPStatusError.defaultMaxBodySize
  }

  /// `false`: plain `http` is refused except to a loopback address.
  var allowsInsecureHTTP: Bool {
    false
  }

  @inlinable
  var method: HTTPMethod {
    .get
  }

  @inlinable
  var path: String {
    ""
  }

  @inlinable
  var httpBody: Data? {
    nil
  }

  /// `nil`: no `Idempotency-Key` is added.
  var idempotencyKey: String? {
    nil
  }

  var pathComponents: [String] {
    path.split(separator: "/").map(String.init)
  }

  /// The request URL: the environment with ``pathComponents`` and ``queryItems`` appended.
  ///
  /// - The environment's path is kept as it is percent-encoded, and each of ``pathComponents`` is
  ///   percent-encoded on its own and appended. Empty segments are removed and the result has a single
  ///   leading `/`, so a trailing `/` is not kept.
  /// - The environment's query is kept as it is percent-encoded, and ``queryItems`` are appended after it,
  ///   with `&`, `=`, `;` and `+` in names and values percent-encoded.
  /// - Any user name or password on the environment is removed. `HTTPRequest` never sends them, so
  ///   keeping them would only put credentials where the URL gets logged.
  ///
  /// - Throws: `HTTPError.invalidURL` when the environment has no scheme or no host, when a path segment is
  ///   `.` or `..` (also percent-encoded), or when no URL can be formed.
  ///   `URLError(.appTransportSecurityRequiresSecureConnection)` for plain `http` to a host that is not a
  ///   loopback address, unless ``allowsInsecureHTTP`` is `true`.
  var url: URL {
    get throws {
      var components = environment
      guard components.scheme?.isEmpty == false, components.host?.isEmpty == false else {
        throw HTTPError.invalidURL
      }

      let segments = components.percentEncodedPath.split(separator: "/").map(String.init)
        + pathComponents.filter { !$0.isEmpty }.map(URLEncoding.pathSegment)
      guard !segments.contains(where: URLEncoding.isDotSegment) else {
        throw HTTPError.invalidURL
      }
      components.percentEncodedPath = segments.isEmpty ? "" : "/" + segments.joined(separator: "/")
      components.percentEncodedQuery = URLEncoding.joinedQuery(environment.percentEncodedQuery, URLEncoding.query(queryItems))
      components.user = nil
      components.password = nil

      guard let url = components.url, URLEncoding.isRequestable(url) else {
        throw HTTPError.invalidURL
      }
      try TransportSecurity.check(url, allowsInsecureHTTP: allowsInsecureHTTP)
      return url
    }
  }

  /// HTTPRequestConvertible
  ///
  /// Has the ``headerFields``, and ``idempotencyKey`` as its `Idempotency-Key` when that is not `nil`.
  ///
  /// - Throws: `HTTPError.invalidURL` when ``url`` throws.
  var httpRequest: HTTPRequest {
    get throws {
      var fields = headerFields
      if let idempotencyKey {
        fields[.idempotencyKey] = idempotencyKey
      }
      return try HTTPRequest(method: method, url: url, headerFields: fields)
    }
  }

  /// URLRequestConvertible
  var urlRequest: URLRequest {
    get throws {
      let httpRequest = try httpRequest
      guard var urlRequest = URLRequest(httpRequest: httpRequest) else {
        throw HTTPError.cannotCreateURLRequest
      }
      urlRequest.httpBody = httpBody
      return urlRequest
    }
  }
}

/// Transformer when there is nothing to be returned
public extension HTTPRequestConfigurable where ResultType == Void {
  var responseDataTransformer: Transformer<Data, ResultType> {
    { _ in () }
  }
}

public extension HTTPRequestConfigurable where ResultType == Data {
  /// Identity transformer for requests whose result type is `Data`.
  ///
  /// Many requests return raw binary data that the caller wishes to
  /// consume directly.  This extension supplies a default `responseDataTransformer`
  /// that simply forwards the data unchanged, so no custom decoding is
  /// required.  Conforming types can override this property if they need
  /// to perform additional processing (e.g. validation or logging).
  ///
  /// The transformer has the signature `Transformer<Data, ResultType>`
  /// and is implemented as `{ $0 }`, i.e. “return the input”.
  ///
  /// - Returns: A closure that returns its argument unchanged.
  var responseDataTransformer: Transformer<Data, ResultType> {
    { $0 }
  }
}

public extension HTTPRequestConfigurable where ResultType == String {
  /// Default UTF-8 string transformer for requests whose result type is `String`.
  ///
  /// This extension provides a default `responseDataTransformer` that converts
  /// the response data to a UTF-8 encoded string. This is useful for APIs that
  /// return plain text, HTML, XML, or other text-based formats.
  ///
  /// ## Example
  ///
  /// ```swift
  /// struct TextAPIRequest: HTTPRequestConfigurable {
  ///     typealias ResultType = String
  ///     var environment: HTTPEnvironment
  ///     var path: String?
  ///     // responseDataTransformer is automatically provided
  /// }
  ///
  /// let request = TextAPIRequest(environment: env, path: "/text")
  /// let text = try await session.data(for: request)
  /// ```
  ///
  /// - Returns: A closure that converts `Data` to a UTF-8 `String`.
  /// - Throws: `URLError(.cannotDecodeContentData)` if the data is not valid UTF-8.
  var responseDataTransformer: Transformer<Data, ResultType> {
    { data in
      guard let string = String(data: data, encoding: .utf8) else {
        throw URLError(.cannotDecodeContentData)
      }
      return string
    }
  }
}

public extension HTTPRequestConfigurable where ResultType: Decodable {
  /// Default JSON decoder for requests whose result type is `Decodable`.
  ///
  /// This default uses a new `JSONDecoder()` instance with its default configuration
  /// to decode the response data into `ResultType`. Conforming types may override
  /// `responseDataTransformer` to supply a customized decoder or decoding behavior
  /// (for example, different date strategies or key decoding).
  ///
  /// - Returns: A closure that decodes `Data` into `ResultType` using `JSONDecoder()`.
  /// - Throws: `URLError(.zeroByteResource)` when the body is empty, which no JSON value can be, or a
  ///   `DecodingError`.
  var responseDataTransformer: Transformer<Data, ResultType> {
    { data in
      guard !data.isEmpty else {
        throw URLError(.zeroByteResource)
      }
      return try JSONDecoder().decode(ResultType.self, from: data)
    }
  }
}
