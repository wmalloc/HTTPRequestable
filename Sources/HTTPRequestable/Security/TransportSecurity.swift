//
//  TransportSecurity.swift
//
//  Created by Waqar Malik on 12/12/26.
//

import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

/// Refuses plain `http` where App Transport Security does not, so credentials are not sent in the clear.
enum TransportSecurity {
  /// Whether the library refuses plain `http` itself: on Linux and Android. On Apple platforms App
  /// Transport Security decides, with any exceptions the app declares in its Info.plist.
  static var enforcesSecureHTTP: Bool {
    #if canImport(Darwin)
    false
    #else
    true
    #endif
  }

  /// Throws when `url` is plain `http` to a host that is not a loopback address, the policy is enforced,
  /// and the request does not allow it.
  ///
  /// - Throws: `URLError(.appTransportSecurityRequiresSecureConnection)`, the error App Transport Security
  ///   gives on Apple platforms.
  static func check(_ url: URL, allowsInsecureHTTP: Bool, enforced: Bool = enforcesSecureHTTP) throws {
    guard enforced, !allowsInsecureHTTP, url.scheme?.lowercased() == "http", !isLoopback(host: url.host) else {
      return
    }
    throw URLError(.appTransportSecurityRequiresSecureConnection)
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
