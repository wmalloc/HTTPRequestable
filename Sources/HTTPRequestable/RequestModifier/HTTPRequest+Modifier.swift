//
//  HTTPRequest+Modifier.swift
//
//  Created by Waqar Malik on 1/14/26.
//

import Foundation
import HTTPTypes
import HTTPTypesFoundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

public extension HTTPRequest {
  /// Applies an ordered collection of request modifiers and returns the resulting request.
  ///
  /// This method creates a mutable copy of `self`, iterates over the supplied collection, and
  /// invokes each modifier’s `modify(_:for:)` method in order. Because modifiers operate asynchronously,
  /// this function is `async` and propagates any thrown errors.
  ///
  /// When a modifier moves the request to another origin (scheme and authority), the sensitive header
  /// values the request carried before it ran, such as an `Authorization` header an earlier modifier
  /// added, are removed. Values that modifier or a later one sets are kept.
  ///
  /// - Parameters:
  ///   - modifiers: A collection of types conforming to `HTTPRequestModifier`. Their order determines application order.
  ///   - session: The `URLSession` to use for context, or `nil` if not provided. If a modifier requires session context, it should handle the absence of a session appropriately.
  ///   - redirectPolicy: Decides which headers are sensitive and whether a move from `https` to another
  ///     scheme is refused. Defaults to ``HTTPRedirectPolicy/default``.
  /// - Returns: A new `HTTPRequest` instance that reflects all applied modifications.
  /// - Throws: Any error thrown by one of the modifiers, or
  ///   `URLError(.appTransportSecurityRequiresSecureConnection)` when one moves an `https` request to
  ///   another scheme.
  func modify(_ modifiers: some Sequence<any HTTPRequestModifier>, for session: URLSession?,
              redirectPolicy: HTTPRedirectPolicy = .default) async throws -> Self {
    var updatedRequest = self
    // Check the updated URL: an earlier modifier may have moved the request to another host.
    for modifier in modifiers where modifier.isAllowed(url: updatedRequest.url) {
      let original = updatedRequest
      try await modifier.modify(&updatedRequest, for: session)
      updatedRequest = try redirectPolicy.forwardedRequest(updatedRequest, original: original)
    }
    return updatedRequest
  }
}
