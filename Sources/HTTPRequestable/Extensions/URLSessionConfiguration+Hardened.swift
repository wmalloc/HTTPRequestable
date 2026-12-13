//
//  URLSessionConfiguration+Hardened.swift
//
//  Created by Waqar Malik on 12/13/26.
//

import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
#if canImport(Security)
import Security
#endif

public extension URLSessionConfiguration {
  /// A copy of this configuration that keeps nothing between requests a token-authenticated API doesn't
  /// need, and refuses connections older than TLS 1.3.
  ///
  /// Start from `.ephemeral`, which keeps nothing on disk:
  ///
  /// ```swift
  /// let session = URLSession(configuration: .ephemeral.hardened())
  /// ```
  ///
  /// The copy:
  ///
  /// - **Sends and stores no cookies.** `Set-Cookie` is ignored and no `Cookie` header is added, so a cookie
  ///   from an API or a redirect never travels with later requests. Send one yourself if your API needs it,
  ///   for example with an ``HTTPAuthenticationInterceptor``.
  /// - **Caches no responses.** There is no `urlCache`, and requests ignore any local cache, so authenticated
  ///   responses aren't kept in memory or on disk.
  /// - **Requires TLS 1.3** on Apple platforms. A server that only supports TLS 1.2 fails to connect; set
  ///   `tlsMinimumSupportedProtocolVersion` back to `.TLSv12` on the copy if you must reach one. On Linux and
  ///   Android, Foundation has no setting for the TLS version, so the system's minimum applies.
  ///
  /// Every other setting, such as timeouts, header fields and `protocolClasses`, is copied unchanged, and this
  /// configuration is not modified.
  ///
  /// - Returns: The hardened copy.
  func hardened() -> URLSessionConfiguration {
    // `copy()` of a URLSessionConfiguration is always a URLSessionConfiguration; fall back to changing a
    // new ephemeral one rather than this one if that ever stops being true.
    let configuration = (copy() as? URLSessionConfiguration) ?? .ephemeral
    configuration.httpShouldSetCookies = false
    configuration.httpCookieAcceptPolicy = .never
    configuration.httpCookieStorage = nil
    configuration.urlCache = nil
    configuration.requestCachePolicy = .reloadIgnoringLocalCacheData
    #if canImport(Darwin)
    configuration.tlsMinimumSupportedProtocolVersion = .TLSv13
    #endif
    return configuration
  }
}
