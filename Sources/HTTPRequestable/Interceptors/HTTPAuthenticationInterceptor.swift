//
//  HTTPAuthenticationInterceptor.swift
//
//  Created by Waqar Malik on 12/13/26.
//

import Foundation
import HTTPTypes
import HTTPTypesFoundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

/// Supplies the credential fields an ``HTTPAuthenticationInterceptor`` sends, and updates them when the
/// server rejects them.
///
/// A bearer token is one field:
///
/// ```swift
/// actor SessionCredentials: HTTPCredentialProvider {
///   func headerFields(for request: HTTPRequest) async throws -> HTTPFields {
///     [.authorization: "Bearer \(try keychain.accessToken())"]
///   }
///
///   func refresh(after response: HTTPClientResponse) async throws {
///     let tokens = try await authClient.object(for: RefreshRequest(refreshToken: keychain.refreshToken()))
///     try keychain.store(tokens)
///   }
/// }
/// ```
///
/// Return several fields when the server needs them, such as `Authorization` with a `DPoP` proof (RFC 9449)
/// or a `Cookie`. Because ``headerFields(for:)`` is called for every attempt, a per-request value such as a
/// DPoP proof, which covers the request's method and URL, is made fresh each time.
public protocol HTTPCredentialProvider: Sendable {
  /// The credential fields to send with `request`. Called before every attempt, including the one after
  /// a refresh and each one a ``RetryPolicy`` makes, so it should be quick, such as reading a token you keep in memory or the keychain.
  ///
  /// Each field replaces any field of the same name already on the request.
  ///
  /// - Parameter request: The request, without the credential fields. Use its method and URL for a
  ///   per-request proof.
  /// - Returns: The fields to send.
  /// - Throws: An error when there are no credentials, such as when the user is signed out; the request
  ///   then fails with it, unsent.
  func headerFields(for request: HTTPRequest) async throws -> HTTPFields

  /// Updates the credentials after the server rejected them; the interceptor then sends the request once
  /// more.
  ///
  /// Read `response` to see why. An expired access token calls for a new one from your authorization
  /// server; a DPoP `use_dpop_nonce` challenge only needs the `DPoP-Nonce` it carries, for the next proof.
  /// The interceptor never runs two refreshes at once: requests rejected while one is in progress wait for
  /// it, and requests rejected with credentials that have since been refreshed are sent again without
  /// another refresh.
  ///
  /// - Parameter response: The rejected response, with its status, header fields and body.
  /// - Throws: An error when the credentials cannot be updated, such as when the user must sign in again;
  ///   every request waiting on the refresh fails with it.
  func refresh(after response: HTTPClientResponse) async throws
}

/// An interceptor that adds credentials to requests for your API, and refreshes them once when the server
/// rejects them.
///
/// ```swift
/// let authentication = HTTPAuthenticationInterceptor(credentialProvider: SessionCredentials(),
///                                                    allowedHosts: ["api.example.com"])
/// // In your HTTPTransferable client:
/// let interceptors: [any HTTPInterceptor] = [authentication]
/// ```
///
/// - The provider's fields are added only to requests for `allowedHosts` over `https`, or over plain
///   `http` to a loopback address. Other requests pass through unchanged, so credentials are never sent to
///   another host or in the clear.
/// - When the response's status is in `refreshStatuses`, by default `401 Unauthorized`, the provider
///   refreshes and the request is sent once more, with new fields. The response to that second attempt is
///   returned whatever its status, so rejected credentials never cause a loop.
/// - Requests rejected at the same time share one refresh, and a request rejected with credentials that
///   have since been refreshed is sent again without another one.
/// - When a refresh fails, its error is thrown to every request waiting on it.
///
/// Put it first in the client's `interceptors`, so a retry runs through the interceptors after it, such as
/// logging, again.
public struct HTTPAuthenticationInterceptor: HTTPInterceptor {
  /// The hosts credentials are sent to, lowercased and without a trailing dot.
  public let allowedHosts: Set<String>

  /// The statuses that make the interceptor refresh the credentials and send the request again.
  public let refreshStatuses: Set<HTTPResponse.Status>

  private let provider: any HTTPCredentialProvider
  private let refreshes = RefreshCoordinator()

  /// Creates an interceptor.
  ///
  /// - Parameters:
  ///   - credentialProvider: Supplies and refreshes the credential fields.
  ///   - allowedHosts: The hosts to send credentials to, compared ignoring case and a trailing dot. There is
  ///     no default: list every host that should receive them.
  ///   - refreshStatuses: The statuses that make the interceptor refresh. Defaults to `401`.
  public init(credentialProvider: some HTTPCredentialProvider, allowedHosts: Set<String>,
              refreshStatuses: Set<HTTPResponse.Status> = [.unauthorized]) {
    self.provider = credentialProvider
    self.allowedHosts = Set(allowedHosts.map(TransportSecurity.normalizedHost))
    self.refreshStatuses = refreshStatuses
  }

  public func intercept(_ request: HTTPRequest, body: HTTPClientResponse.Body, next: @escaping NextHandler,
                        delegate: (any URLSessionTaskDelegate)?) async throws -> HTTPClientResponse {
    guard sendsCredentials(with: request) else {
      return try await next(request, delegate)
    }
    let generation = await refreshes.generation
    let response = try await next(authorized(request), delegate)
    guard refreshStatuses.contains(response.status) else {
      return response
    }
    try await refreshes.refresh(after: response, sentWith: generation, provider: provider)
    return try await next(authorized(request), delegate)
  }

  /// `request` with the provider's fields, each replacing any field of the same name.
  private func authorized(_ request: HTTPRequest) async throws -> HTTPRequest {
    let fields = try await provider.headerFields(for: request)
    var authorized = request
    for name in Set(fields.map(\.name)) {
      authorized.headerFields[fields: name] = fields[fields: name]
    }
    return authorized
  }

  /// Whether `request` is for an allowed host over `https`, or plain `http` to a loopback address.
  func sendsCredentials(with request: HTTPRequest) -> Bool {
    guard let url = request.url, let host = url.host, allowedHosts.contains(TransportSecurity.normalizedHost(host)) else {
      return false
    }
    switch url.scheme?.lowercased() {
    case "https":
      return true
    case "http":
      return TransportSecurity.isLoopback(host: host)
    default:
      return false
    }
  }
}

/// Runs one refresh at a time, and counts completed refreshes so a request rejected with credentials that
/// have since been refreshed does not refresh again.
private actor RefreshCoordinator {
  /// The number of refreshes that have completed.
  private(set) var generation = 0
  private var inProgress: Task<Void, any Error>?

  /// Refreshes after a request sent while `generation` was `sent` was rejected: not at all when a refresh
  /// has completed since, by waiting for a refresh in progress, or by starting one.
  func refresh(after response: HTTPClientResponse, sentWith sent: Int, provider: any HTTPCredentialProvider) async throws {
    guard generation == sent else {
      return
    }
    if let inProgress {
      return try await inProgress.value
    }
    let task = Task { try await provider.refresh(after: response) }
    inProgress = task
    do {
      try await task.value
      generation += 1
      inProgress = nil
    } catch {
      inProgress = nil
      throw error
    }
  }
}
