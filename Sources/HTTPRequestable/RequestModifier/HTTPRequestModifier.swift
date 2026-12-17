//
//  HTTPRequestModifier.swift
//
//  Created by Waqar Malik on 9/24/24.
//

import Foundation
import HTTPTypes
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

/// Changes every request a client sends, before it goes out.
///
/// Modifiers run once for each request, in the order they are listed, before the interceptors. A retry
/// sends the request they made again without running them, so a value such as an idempotency key stays the
/// same. Add values that must be fresh for every attempt in an ``HTTPInterceptor``.
///
/// When a modifier moves a request to another origin (scheme and authority), sensitive header values the
/// request already carried, such as an `Authorization` header an earlier modifier added, are removed, and a
/// move from `https` to another scheme fails with `URLError(.appTransportSecurityRequiresSecureConnection)`.
/// Both rules follow the ``HTTPRedirectPolicy`` of the delegate passed to the request, or
/// ``HTTPRedirectPolicy/default``.
public protocol HTTPRequestModifier: Sendable {
  /// The hosts this modifier is restricted to.
  ///
  /// - Important: Set this for any modifier that adds credentials (for example an `Authorization` header
  ///   or an API key). With the default `nil`, the modifier is applied to requests for every host, so
  ///   the credentials are sent to whichever host a request targets.
  ///
  /// When `nil` (the default), the modifier applies to requests for any host. When non-nil, the modifier
  /// is only applied to requests whose host is in the set; host comparison is case-insensitive and ignores the port.
  /// The host is the one the request has when this modifier's turn comes, after any change an earlier
  /// modifier made.
  var allowedHosts: Set<String>? { get }

  /// Intercepts and customizes the HTTP request before it is sent through a URLSession.
  ///
  /// Use this hook to modify request properties (for example, headers) based on runtime context.
  /// This method is invoked by the request execution pipeline prior to sending the request.
  ///
  /// - Parameters:
  ///   - request: An inout `HTTPRequest` that you may modify in place.
  ///   - session: The `URLSession` through which the request will be sent, if available. Use this for contextual adjustments based on configuration.
  ///   This value may be `nil` when no session is available or applicable.
  /// - Throws: An error if modification fails.
  func modify(_ request: inout HTTPRequest, for session: URLSession?) async throws
}

/// Default implementation
public extension HTTPRequestModifier {
  var allowedHosts: Set<String>? {
    nil
  }

  /// Returns `true` if this modifier should be applied to a request for `url`.
  ///
  /// - Parameter url: The request's URL, or `nil` if it could not be determined.
  /// - Returns: `true` when `allowedHosts` is `nil`, or when the host of `url` is contained in `allowedHosts`.
  func isAllowed(url: URL?) -> Bool {
    guard let allowedHosts else {
      return true
    }
    guard let host = url?.host(percentEncoded: false)?.lowercased() else {
      return false
    }
    return allowedHosts.contains { $0.lowercased() == host }
  }
}
