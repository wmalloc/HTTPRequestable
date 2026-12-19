//
//  APIRequest.swift
//
//  Created by Waqar Malik on 2026-06-02.
//

import Foundation
import HTTPTypes
import HTTPTypesFoundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

/// A reusable, generic implementation of ``HTTPRequestConfigurable``.
///
/// `APIRequest` lets callers describe a one-off HTTP request without
/// having to declare a dedicated type for every endpoint. Provide an
/// ``HTTPEnvironment``, method, path, optional headers, query items, body, and
/// a transformer that converts the raw `Data` response into `ResultType`.
///
/// ## Example
///
/// ```swift
/// struct Story: Decodable { let id: Int; let title: String }
///
/// let request = APIRequest<Story>(
///   environment: environment,
///   path: "/item/8863.json"
/// )
/// let story = try await api.object(for: request)
/// ```
///
/// For non-`Decodable` result types, supply a custom `responseDataTransformer`:
///
/// ```swift
/// let xmlRequest = APIRequest<XMLDocument>(
///   environment: environment,
///   path: "/feed.xml",
///   responseDataTransformer: { try XMLDocument(data: $0) }
/// )
/// ```
public struct APIRequest<ResultType>: HTTPRequestConfigurable {
  public let environment: HTTPEnvironment
  public let method: HTTPMethod
  public let path: String
  public var queryItems: [URLQueryItem]
  public var headerFields: HTTPFields
  public let httpBody: Data?
  public let idempotencyKey: String?
  public let responseDataTransformer: Transformer<Data, ResultType>

  /// Creates a generic request with a caller-supplied response transformer.
  ///
  /// - Parameters:
  ///   - environment: The ``HTTPEnvironment`` providing the base URL components.
  ///   - method: The HTTP method. Defaults to `.get`.
  ///   - path: An optional path appended to `environment.path`.
  ///   - queryItems: Additional query items merged with `environment.queryItems`.
  ///   - headerFields: Headers applied to the resulting request.
  ///   - httpBody: Body data attached to the resulting `URLRequest`.
  ///   - idempotencyKey: The `Idempotency-Key` to send, or `nil` for none. Defaults to `nil`.
  ///   - responseDataTransformer: Closure that converts response `Data` into `ResultType`.
  public init(_ environment: HTTPEnvironment, method: HTTPMethod = .get, path: String = "",
              queryItems: [URLQueryItem] = [], headerFields: HTTPFields = [:], httpBody: Data? = nil,
              idempotencyKey: String? = nil, responseDataTransformer: @escaping Transformer<Data, ResultType>) {
    self.environment = environment
    self.method = method
    self.path = path
    self.queryItems = queryItems
    self.headerFields = headerFields
    self.httpBody = httpBody
    self.idempotencyKey = idempotencyKey
    self.responseDataTransformer = responseDataTransformer
  }
}

public extension APIRequest where ResultType == Data {
  /// Creates a request that returns the raw response bytes as `Data`.
  ///
  /// - Parameters:
  ///   - environment: The ``HTTPEnvironment`` providing the base URL components.
  ///   - method: The HTTP method. Defaults to `.get`.
  ///   - path: An optional path appended to `environment.path`.
  ///   - queryItems: Additional query items merged with `environment.queryItems`.
  ///   - headerFields: Headers applied to the resulting request.
  ///   - httpBody: Body data attached to the resulting `URLRequest`.
  ///   - idempotencyKey: The `Idempotency-Key` to send, or `nil` for none. Defaults to `nil`.
  init(_ environment: HTTPEnvironment, method: HTTPMethod = .get, path: String = "",
       queryItems: [URLQueryItem] = [], headerFields: HTTPFields = [:], httpBody: Data? = nil,
       idempotencyKey: String? = nil) {
    self.init(environment, method: method, path: path,
              queryItems: queryItems, headerFields: headerFields, httpBody: httpBody,
              idempotencyKey: idempotencyKey, responseDataTransformer: { $0 })
  }
}

// `SendableMetatype` lets the decoding closure, which is `@Sendable`, capture `ResultType.self`. Every
// concrete type satisfies it; it does not require `ResultType` itself to be `Sendable`.
public extension APIRequest where ResultType: Decodable & SendableMetatype {
  /// Creates a request whose response is decoded as `ResultType` using `JSONDecoder`.
  ///
  /// - Parameters:
  ///   - environment: The ``HTTPEnvironment`` providing the base URL components.
  ///   - method: The HTTP method. Defaults to `.get`.
  ///   - path: An optional path appended to `environment.path`.
  ///   - queryItems: Additional query items merged with `environment.queryItems`.
  ///   - headerFields: Headers applied to the resulting request.
  ///   - httpBody: Body data attached to the resulting `URLRequest`.
  ///   - idempotencyKey: The `Idempotency-Key` to send, or `nil` for none. Defaults to `nil`.
  init(_ environment: HTTPEnvironment, method: HTTPMethod = .get, path: String = "",
       queryItems: [URLQueryItem] = [], headerFields: HTTPFields = [:], httpBody: Data? = nil,
       idempotencyKey: String? = nil) {
    self.init(environment, method: method, path: path,
              queryItems: queryItems, headerFields: headerFields, httpBody: httpBody,
              idempotencyKey: idempotencyKey, responseDataTransformer: { try JSONDecoder().decode(ResultType.self, from: $0) })
  }
}
