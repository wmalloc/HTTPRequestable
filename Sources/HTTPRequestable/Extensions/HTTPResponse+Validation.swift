//
//  HTTPResponse+Validation.swift
//
//  Created by Waqar Malik on 10/24/24.
//

import Foundation
import HTTPTypes
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

/// Extension providing a computed property for error in HTTP responses.
public extension HTTPResponse {
  /// A computed property that returns an optional error associated with the HTTP response, if any.
  /// - Returns: `nil` when the response status is in the successful range; otherwise an
  ///   ``HTTPStatusError`` carrying the response. An `HTTPResponse` has no body, so its `data` is empty;
  ///   use `HTTPClientResponse.error` for one that carries the body.
  var error: HTTPStatusError? {
    guard status.kind != .successful else { return nil }
    return HTTPStatusError(response: self)
  }
}

public extension HTTPResponse {
  /// The media type in the response's `Content-Type` header.
  ///
  /// `Content-Type` holds a single media type, so a comma, for example inside a quoted parameter
  /// value, does not separate it into several.
  ///
  /// Returns `nil` if the header is missing or blank, or is not a valid media type.
  var contentType: HTTPContentType? {
    headerFields[.contentType].flatMap(HTTPContentType.init(rawValue:))
  }
}
