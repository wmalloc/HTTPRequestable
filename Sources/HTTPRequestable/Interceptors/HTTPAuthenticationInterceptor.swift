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

/// Supplies the access token an ``HTTPAuthenticationInterceptor`` sends, and a new one when the server
/// rejects it.
///
/// ```swift
/// actor SessionTokens: HTTPTokenProvider {
///   func currentToken() async throws -> String {
///     try keychain.accessToken()
///   }
///
///   func refreshToken() async throws -> String {
///     let tokens = try await authClient.object(for: RefreshRequest(refreshToken: keychain.refreshToken()))
///     try keychain.store(tokens)
///     return tokens.accessToken
///   }
/// }
/// ```
public protocol HTTPTokenProvider: Sendable {
  /// The token to send, for example from the keychain. Called before the first request, and again after a
  /// refresh fails.
  ///
  /// - Returns: The token.
  /// - Throws: An error when there is no token, such as when the user is signed out; the request then
  ///   fails with it.
  func currentToken() async throws -> String

  /// A new token, after the server rejected the current one, for example from your authorization server.
  ///
  /// The interceptor never runs two refreshes at once: requests that are rejected while a refresh is in
  /// progress wait for it. Store the new token where ``currentToken()`` reads it.
  ///
  /// - Returns: The new token.
  /// - Throws: An error when the token cannot be refreshed, such as when the user must sign in again;
  ///   every request waiting on the refresh fails with it.
  func refreshToken() async throws -> String
}

/// An interceptor that adds an access token to requests for your API, and refreshes it once when the
/// server rejects it.
///
/// ```swift
/// let authentication = HTTPAuthenticationInterceptor(tokenProvider: SessionTokens(), allowedHosts: ["api.example.com"])
/// // In your HTTPTransferable client:
/// let interceptors: [any HTTPInterceptor] = [authentication]
/// ```
///
/// - The token is added, as `Authorization: Bearer <token>` by default, only to requests for
///   `allowedHosts` over `https`, or over plain `http` to a loopback address. Other requests pass through
///   unchanged, so the token is never sent to another host or in the clear.
/// - When the response's status is in `refreshStatuses`, by default `401 Unauthorized`, the token is
///   refreshed and the request sent once more with the new one. The response to that second attempt is
///   returned whatever its status, so a rejected token never causes a loop.
/// - Requests rejected at the same time share one refresh. A request rejected with a token that has since
///   been replaced is sent again with the new token, without another refresh.
/// - When a refresh fails, its error is thrown to every request waiting on it, and the next request asks
///   ``HTTPTokenProvider/currentToken()`` again.
///
/// Put it first in the client's `interceptors`, so a retry runs through the interceptors after it, such as
/// logging, again.
public struct HTTPAuthenticationInterceptor: HTTPInterceptor {
  /// The hosts the token is sent to, lowercased and without a trailing dot.
  public let allowedHosts: Set<String>

  /// The field the token is sent in.
  public let headerField: HTTPField.Name

  /// The statuses that make the interceptor refresh the token and send the request again.
  public let refreshStatuses: Set<HTTPResponse.Status>

  private let fieldValue: @Sendable (String) -> String
  private let tokens: TokenStore

  /// Creates an interceptor.
  ///
  /// - Parameters:
  ///   - tokenProvider: Supplies and refreshes the token.
  ///   - allowedHosts: The hosts to send the token to, compared ignoring case and a trailing dot. There is
  ///     no default: list every host that should receive it.
  ///   - headerField: The field to send the token in. Defaults to `Authorization`.
  ///   - refreshStatuses: The statuses that make the interceptor refresh the token. Defaults to `401`.
  ///   - fieldValue: Turns the token into the field's value. Defaults to `Bearer <token>`.
  public init(tokenProvider: some HTTPTokenProvider, allowedHosts: Set<String>, headerField: HTTPField.Name = .authorization,
              refreshStatuses: Set<HTTPResponse.Status> = [.unauthorized],
              fieldValue: @escaping @Sendable (String) -> String = { "Bearer \($0)" }) {
    self.allowedHosts = Set(allowedHosts.map(TransportSecurity.normalizedHost))
    self.headerField = headerField
    self.refreshStatuses = refreshStatuses
    self.fieldValue = fieldValue
    self.tokens = TokenStore(provider: tokenProvider)
  }

  public func intercept(_ request: HTTPRequest, next: @escaping NextHandler,
                        delegate: (any URLSessionTaskDelegate)?) async throws -> HTTPClientResponse {
    guard sendsToken(with: request) else {
      return try await next(request, delegate)
    }
    let token = try await tokens.current()
    var authorized = request
    authorized.headerFields[headerField] = fieldValue(token)
    let response = try await next(authorized, delegate)
    guard refreshStatuses.contains(response.status) else {
      return response
    }
    let refreshed = try await tokens.refreshed(rejecting: token)
    authorized.headerFields[headerField] = fieldValue(refreshed)
    return try await next(authorized, delegate)
  }

  /// Whether `request` is for an allowed host over `https`, or plain `http` to a loopback address.
  func sendsToken(with request: HTTPRequest) -> Bool {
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

/// Holds the current token and runs one refresh at a time.
private actor TokenStore {
  private let provider: any HTTPTokenProvider
  private var token: String?
  private var refresh: Task<String, any Error>?

  init(provider: some HTTPTokenProvider) {
    self.provider = provider
  }

  /// The token to send, asking the provider when there is none.
  func current() async throws -> String {
    if let token {
      return token
    }
    if let refresh {
      return try await refresh.value
    }
    let token = try await provider.currentToken()
    self.token = token
    return token
  }

  /// A token to send instead of `rejected`: the current one when it has already replaced `rejected`, the
  /// result of a refresh in progress, or the result of a new refresh.
  func refreshed(rejecting rejected: String) async throws -> String {
    if let token, token != rejected {
      return token
    }
    if let refresh {
      return try await refresh.value
    }
    let provider = provider
    let task = Task { try await provider.refreshToken() }
    refresh = task
    token = nil
    do {
      let token = try await task.value
      self.token = token
      refresh = nil
      return token
    } catch {
      refresh = nil
      throw error
    }
  }
}
