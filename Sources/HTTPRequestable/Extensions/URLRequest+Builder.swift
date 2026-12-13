//
//  URLRequest+Builder.swift
//
//  Created by Waqar Malik on 4/27/23.
//

import Foundation
import HTTPTypes
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

/*
 # URLRequest+Builder

 This extension provides a fluent interface for configuring `URLRequest` instances.
 It includes methods for setting various properties, such as HTTP headers, body, and network options.
 */

public extension URLRequest {
  /// Sets the cache policy of the `URLRequest`.
  ///
  /// - Parameter cachePolicy: The cache policy to set.
  /// - Returns: The modified `URLRequest` instance.
  @discardableResult
  func setCachePolicy(_ cachePolicy: URLRequest.CachePolicy) -> Self {
    var request = self
    request.cachePolicy = cachePolicy
    return request
  }

  /// Sets the URL of the `URLRequest`.
  ///
  /// - Parameter url: The URL to set.
  /// - Returns: The modified `URLRequest` instance.
  @discardableResult
  func setUrl(_ url: URL?) -> Self {
    var request = self
    request.url = url
    return request
  }

  /// Sets the main document URL of the `URLRequest`.
  ///
  /// - Parameter mainDocumentURL: The main document URL to set.
  /// - Returns: The modified `URLRequest` instance.
  @discardableResult
  func setMainDocumentURL(_ mainDocumentURL: URL?) -> Self {
    var request = self
    request.mainDocumentURL = mainDocumentURL
    return request
  }

  /// Sets the HTTP body stream of the `URLRequest`.
  ///
  /// - Parameter httpBodyStream: The HTTP body stream to set.
  /// - Returns: The modified `URLRequest` instance.
  @discardableResult
  func setHttpBodyStream(_ httpBodyStream: InputStream?) -> Self {
    var request = self
    request.httpBodyStream = httpBodyStream
    return request
  }

  /// Sets the timeout interval of the `URLRequest`.
  ///
  /// - Parameter timeoutInterval: The timeout interval to set.
  /// - Returns: The modified `URLRequest` instance.
  @discardableResult
  func setTimeoutInterval(_ timeoutInterval: TimeInterval) -> Self {
    var request = self
    request.timeoutInterval = timeoutInterval
    return request
  }

  /// Sets an HTTP header field with the specified `HTTPField.Name` and value.
  ///
  /// - Parameters:
  ///   - value: The value to set for the header field, or `nil` to remove the field.
  ///   - name: The `HTTPField.Name` of the header field.
  /// - Returns: The modified `URLRequest` instance.
  @discardableResult
  func setHttpHeader(_ value: String?, forField name: HTTPField.Name) -> Self {
    var request = self
    request.setValue(value, forHTTPField: name)
    return request
  }

  /// Adds a value to an HTTP header field with the specified `HTTPField.Name`.
  ///
  /// - Parameters:
  ///   - value: The value to add to the header field.
  ///   - name: The `HTTPField.Name` of the header field.
  /// - Returns: The modified `URLRequest` instance.
  @discardableResult
  func addHttpHeader(_ value: String, forField name: HTTPField.Name) -> Self {
    var request = self
    request.addValue(value, forHTTPField: name)
    return request
  }

  /// Sets whether the `URLRequest` should handle cookies.
  ///
  /// - Parameter httpShouldHandleCookies: A Boolean value indicating whether cookies should be handled.
  /// - Returns: The modified `URLRequest` instance.
  @discardableResult
  func setHttpShouldHandleCookies(_ httpShouldHandleCookies: Bool) -> Self {
    var request = self
    request.httpShouldHandleCookies = httpShouldHandleCookies
    return request
  }

  /// Sets whether the `URLRequest` allows cellular access.
  ///
  /// - Parameter allowsCellularAccess: A Boolean value indicating whether cellular access is allowed.
  /// - Returns: The modified `URLRequest` instance.
  @available(macOS 10.15, iOS 13, *)
  @discardableResult
  func setAllowsCellularAccess(_ allowsCellularAccess: Bool) -> Self {
    var request = self
    request.allowsCellularAccess = allowsCellularAccess
    return request
  }

  // Constrained and expensive network access and HTTP/3 hints exist only on Apple platforms.
  #if canImport(Darwin)
  /// Sets whether the `URLRequest` allows constrained network access.
  ///
  /// - Parameter allowsConstrainedNetworkAccess: A Boolean value indicating whether constrained network access is allowed.
  /// - Returns: The modified `URLRequest` instance.
  @discardableResult
  func setAllowsConstrainedNetworkAccess(_ allowsConstrainedNetworkAccess: Bool) -> Self {
    var request = self
    request.allowsConstrainedNetworkAccess = allowsConstrainedNetworkAccess
    return request
  }

  /// Sets whether the `URLRequest` allows expensive network access.
  ///
  /// - Parameter allowsExpensiveNetworkAccess: A Boolean value indicating whether expensive network access is allowed.
  /// - Returns: The modified `URLRequest` instance.
  @discardableResult
  func setAllowsExpensiveNetworkAccess(_ allowsExpensiveNetworkAccess: Bool) -> Self {
    var request = self
    request.allowsExpensiveNetworkAccess = allowsExpensiveNetworkAccess
    return request
  }

  #endif

  /// Sets the network service type of the `URLRequest`.
  ///
  /// - Parameter networkServiceType: The network service type to set.
  /// - Returns: The modified `URLRequest` instance.
  @available(macOS 10.15, iOS 13, *)
  @discardableResult
  func setNetworkServiceType(_ networkServiceType: URLRequest.NetworkServiceType) -> Self {
    var request = self
    request.networkServiceType = networkServiceType
    return request
  }

  #if canImport(Darwin)
  /// Sets whether the `URLRequest` assumes HTTP/3 capability.
  ///
  /// - Parameter assumesHTTP3Capable: A Boolean value indicating whether HTTP/3 capability is assumed.
  /// - Returns: The modified `URLRequest` instance.
  @available(macOS 11.3, iOS 14.5, watchOS 7.4, tvOS 14.5, *)
  @discardableResult
  func setAssumesHTTP3Capable(_ assumesHTTP3Capable: Bool) -> Self {
    var request = self
    request.assumesHTTP3Capable = assumesHTTP3Capable
    return request
  }
  #endif
}

// `URLRequest.Attribution` exists only on Apple platforms.
#if canImport(Darwin)
@available(iOS 15, tvOS 15, macOS 12, watchOS 8, macCatalyst 15, *)
public extension URLRequest {
  /// Sets the attribution of the `URLRequest`.
  ///
  /// - Parameter attribution: The attribution to set.
  /// - Returns: The modified `URLRequest` instance.
  func setAttribution(_ attribution: URLRequest.Attribution) -> Self {
    var request = self
    request.attribution = attribution
    return request
  }
}
#endif

public extension URLRequest {
  /// Sets the `Content-Type` header of the `URLRequest` using an `HTTPContentType`.
  ///
  /// - Parameter contentType: The `HTTPContentType` value to set.
  /// - Returns: The modified `URLRequest` instance.
  @discardableResult
  @inline(__always)
  func setContentType(_ contentType: HTTPContentType) -> Self {
    setHeader(.contentType(contentType))
  }

  /// Sets the HTTP body of the `URLRequest`, its `Content-Length` header, and optionally its
  /// `Content-Type` header.
  ///
  /// - Parameters:
  ///   - httpBody: The HTTP body data to set, or `nil` to remove the body and its `Content-Length`.
  ///   - contentType: The `HTTPContentType` value to set for the `Content-Type` header. Defaults to `nil`,
  ///     which leaves the header as it is.
  /// - Returns: The modified `URLRequest` instance.
  @discardableResult
  func setHttpBody(_ httpBody: Data?, contentType: HTTPContentType? = nil) -> Self {
    var request = self
    if let contentType {
      request.setValue(contentType.rawValue, forHTTPField: .contentType)
    }
    request.httpBody = httpBody
    // A removed body must not leave a Content-Length that promises bytes that are no longer sent.
    request.setValue(httpBody.map { "\($0.count)" }, forHTTPField: .contentLength)
    return request
  }

  /// Sets the `User-Agent` header of the `URLRequest`.
  ///
  /// - Parameter userAgent: The `User-Agent` value to set.
  /// - Returns: The modified `URLRequest` instance.
  @discardableResult
  @inline(__always)
  func setUserAgent(_ userAgent: String) -> Self {
    setHeader(.userAgent(userAgent))
  }

  /// Sets the HTTP method of the `URLRequest` using an `HTTPMethod`.
  ///
  /// - Parameter method: The `HTTPMethod` value to set.
  /// - Returns: The modified `URLRequest` instance.
  @discardableResult
  @inline(__always)
  func setMethod(_ method: HTTPMethod?) -> Self {
    var request = self
    request.httpMethod = method?.rawValue
    return request
  }

  /// Sets a single HTTP header field of the `URLRequest` using an `HTTPField`.
  ///
  /// - Parameter header: The `HTTPField` to set.
  /// - Returns: The modified `URLRequest` instance.
  @discardableResult
  func setHeader(_ header: HTTPField?) -> Self {
    guard let header else {
      return self
    }
    return setHttpHeader(header.value, forField: header.name)
  }

  /// Replaces every HTTP header field of the `URLRequest` with `headers`.
  ///
  /// - Parameter headers: The header fields to set, or `nil` to remove them all.
  /// - Returns: The modified `URLRequest` instance.
  @discardableResult
  func setHeaders(_ headers: [HTTPField]?) -> Self {
    var request = self
    request.headerFields = headers.map { HTTPFields($0) }
    return request
  }

  /// Adds a single HTTP header field to the `URLRequest` using an `HTTPField`.
  ///
  /// - Parameter header: The `HTTPField` to add.
  /// - Returns: The modified `URLRequest` instance.
  @discardableResult
  @inline(__always)
  func addHeader(_ header: HTTPField) -> Self {
    addHttpHeader(header.value, forField: header.name)
  }

  /// Adds multiple HTTP header fields to the `URLRequest` using an array of `HTTPField`.
  ///
  /// - Parameter headers: An array of `HTTPField` to add.
  /// - Returns: The modified `URLRequest` instance.
  @discardableResult
  func addHeaders(_ headers: [HTTPField]) -> Self {
    var request = self
    for header in headers {
      request.addValue(header.value, forHTTPField: header.name)
    }
    return request
  }
}

public extension URLRequest {
  /// Sets the HTTP header fields of the `URLRequest` with the provided `HTTPFields`.
  ///
  /// - Parameter fields: An optional `HTTPFields` instance representing the headers to set. If `nil`, any existing headers are removed.
  /// - Returns: The modified `URLRequest` instance.
  @discardableResult
  func setHttpHeaderFields(_ fields: HTTPFields?) -> Self {
    var request = self
    request.headerFields = fields
    return request
  }

  /// Adds the HTTP header fields from the provided `HTTPFields` to the `URLRequest`.
  ///
  /// - Parameter fields: An instance of `HTTPFields` representing the headers to add.
  /// - Returns: The modified `URLRequest` instance.
  @discardableResult
  func addHeaderFields(_ fields: HTTPFields) -> Self {
    var request = self
    for header in fields {
      request.addValue(header.value, forHTTPField: header.name)
    }
    return request
  }
}
