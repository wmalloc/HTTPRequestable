//
//  HTTPResponse+Error.swift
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
