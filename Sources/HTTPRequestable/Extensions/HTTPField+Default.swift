//
//  HTTPField+Default.swift
//
//  Created by Waqar Malik on 10/25/24.
//

import Foundation
import HTTPTypes
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

public extension HTTPField {
  /// See the [Accept-Encoding HTTP header documentation](https://tools.ietf.org/html/rfc7230#section-4.2.3).
  static var defaultAcceptEncoding: Self {
    HTTPField(name: .acceptEncoding, value: Quality(validValuesOf: ["br", "gzip", "deflate"]).encoded)
  }

  /// See the [Accept-Language HTTP header documentation](https://tools.ietf.org/html/rfc7231#section-5.3.5).
  ///
  /// Lists up to six of the user's preferred languages, or `*` (any language) when the system reports
  /// none, as can happen on Linux.
  static var defaultAcceptLanguage: Self {
    HTTPField(name: .acceptLanguage, value: acceptLanguageValue(for: Locale.preferredLanguages))
  }

  /// The `Accept-Language` value for `languages`: up to six of them with falling q-values, or `*` when
  /// none is a valid language tag, so the header is never empty.
  internal static func acceptLanguageValue(for languages: [String]) -> String {
    let value = Quality(validValuesOf: Array(languages.prefix(6))).encoded
    return value.isEmpty ? "*" : value
  }

  /// See the [User-Agent header](https://tools.ietf.org/html/rfc7231#section-5.5.3).
  static var defaultUserAgent: Self {
    HTTPField.userAgent(UserAgent.value)
  }
}

/// Extension providing a static property for default headers.
public extension HTTPFields {
  /// A static property that provides a set of common default headers.
  /// - Returns: An `HTTPFields` instance containing the default headers.
  static var defaultHeaders: HTTPFields {
    HTTPFields([.defaultAcceptEncoding, .defaultAcceptLanguage, .defaultUserAgent])
  }
}
