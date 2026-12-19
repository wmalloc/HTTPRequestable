//
//  HTTPIdempotencyKeyModifier.swift
//
//  Created by Waqar Malik on 12/18/26.
//

import Foundation
import HTTPTypes
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

/// Adds an `Idempotency-Key` to `POST` and `PATCH` requests, so a server that supports it can recognize a
/// repeated request and not run it twice.
///
/// The key is a new UUID for each request the client is asked to send, and stays the same across the
/// retries of that request. Set ``RetryPolicy/retriesRequestsWithIdempotencyKey`` to retry the requests that
/// have one. Requests with other methods are not changed, and a key the request already has is kept.
///
/// - Important: Sending a request again yourself, for example when the user taps a button a second time,
///   makes a new key. To make both count as one operation, create the key yourself and set it in the
///   request's `headerFields`.
public struct HTTPIdempotencyKeyModifier: HTTPRequestModifier {
  /// The hosts this modifier is restricted to, or `nil` to apply to any host.
  public let allowedHosts: Set<String>?

  /// Creates a modifier that adds idempotency keys.
  ///
  /// - Parameter allowedHosts: Hosts the modifier is restricted to. Defaults to `nil`, which applies the
  ///   modifier to every host.
  public init(allowedHosts: Set<String>? = nil) {
    self.allowedHosts = allowedHosts
  }

  /// Adds a key to `request` when its method is `POST` or `PATCH` and it has none.
  ///
  /// - Parameters:
  ///   - request: The request to modify.
  ///   - session: Not used by this modifier.
  public func modify(_ request: inout HTTPRequest, for session: URLSession?) async throws {
    guard request.method == .post || request.method == .patch, request.headerFields[.idempotencyKey] == nil else {
      return
    }
    request.headerFields[.idempotencyKey] = UUID().uuidString
  }
}
