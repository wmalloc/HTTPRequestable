//
//  HTTPField.Name+Common.swift
//
//  Created by Waqar Malik on 7/14/23.
//

import Foundation
import HTTPTypes
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

/// Extension providing convenience properties for commonly used HTTP header fields.
public extension HTTPField.Name {
  /// A predefined `HTTPField.Name` representing the `User-Authorization` header field.
  static var userAuthorization: HTTPField.Name {
    #HTTPFieldName("User-Authorization")
  }

  /// A predefined `HTTPField.Name` representing the `X-API-Key` header field.
  static var xAPIKey: HTTPField.Name {
    #HTTPFieldName("X-API-Key")
  }

  /// A predefined `HTTPField.Name` representing the `DPoP` header field, a proof of possession for an
  /// access token (RFC 9449).
  static var dpop: HTTPField.Name {
    #HTTPFieldName("DPoP")
  }

  /// A predefined `HTTPField.Name` representing the `Idempotency-Key` header field, which lets a server
  /// recognize a repeated request. See ``HTTPRequestConfigurable/idempotencyKey``.
  static var idempotencyKey: HTTPField.Name {
    #HTTPFieldName("Idempotency-Key")
  }

  /// The fields that carry credentials: `Authorization`, `Proxy-Authorization`, `User-Authorization`,
  /// `Cookie`, `Set-Cookie`, `X-API-Key` and `DPoP`.
  ///
  /// They are removed when a redirect or an interceptor moves a request to another origin (see
  /// ``HTTPRedirectPolicy/defaultSensitiveHeaders``), and their values are hidden by
  /// `HTTPFields.redactedDescription(redacting:)`.
  static let credentialNames: Set<HTTPField.Name> = [
    .authorization, .proxyAuthorization, .userAuthorization, .cookie, .setCookie, .xAPIKey, .dpop
  ]
}
