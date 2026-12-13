//
//  TransportSecurity.swift
//
//  Created by Waqar Malik on 12/12/26.
//

import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

/// Refuses plain `http` on every platform, so credentials are not sent in the clear. On Apple platforms
/// this applies before App Transport Security, whose exceptions are app-wide and easily left on.
enum TransportSecurity {
  /// Throws when `url` is plain `http` to a host that is not a loopback address and the request does not
  /// allow it.
  ///
  /// - Throws: `URLError(.appTransportSecurityRequiresSecureConnection)`, the error App Transport Security
  ///   gives on Apple platforms.
  static func check(_ url: URL, allowsInsecureHTTP: Bool) throws {
    guard !allowsInsecureHTTP, url.scheme?.lowercased() == "http", !isLoopback(host: url.host) else {
      return
    }
    throw URLError(.appTransportSecurityRequiresSecureConnection)
  }

  /// `host` lowercased and without a trailing dot, so `API.example.com.` is `api.example.com`.
  static func normalizedHost(_ host: String) -> String {
    var host = host.lowercased()
    if host.hasSuffix(".") {
      host.removeLast()
    }
    return host
  }

  /// Whether `host` names this machine: `localhost` or a name under `.localhost` (RFC 6761), an address
  /// in `127.0.0.0/8`, or `::1`.
  static func isLoopback(host: String?) -> Bool {
    guard var host = host?.lowercased() else {
      return false
    }
    if host.hasPrefix("["), host.hasSuffix("]") {
      host = String(host.dropFirst().dropLast())
    }
    if host.hasSuffix(".") {
      host.removeLast()
    }
    if host == "localhost" || host.hasSuffix(".localhost") || host == "::1" || host == "0:0:0:0:0:0:0:1" {
      return true
    }
    let octets = host.split(separator: ".", omittingEmptySubsequences: false)
    return octets.count == 4 && octets.first == "127"
      && octets.allSatisfy { octet in UInt8(octet).map { String($0) == octet } ?? false }
  }
}
