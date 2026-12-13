//
//  HTTPFields+Redaction.swift
//
//  Created by Waqar Malik on 12/7/26.
//

import Foundation
import HTTPTypes
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

public extension HTTPFields {
  /// The fields as `Name: value` lines for logs, with secrets in their values replaced by `<redacted>`.
  ///
  /// ```swift
  /// print(response.headerFields.redactedDescription())
  /// // Location: https://app.example.com/callback?code&state
  /// // Set-Cookie: session=<redacted>
  /// // Content-Type: text/html
  /// ```
  ///
  /// A field is redacted when it is in `names`, or when its name looks like it carries a secret: it
  /// contains `token`, `secret`, `key`, `auth`, `session`, `password`, `passwd`, `cookie`, `signature`,
  /// `credential`, `csrf` or `xsrf`, ignoring case. That catches custom fields such as `X-Auth-Token` or
  /// `X-Amz-Security-Token`, and may also hide a harmless one such as `Idempotency-Key`. Its whole value
  /// is replaced, except that:
  ///
  /// - `Authorization` and `Proxy-Authorization` keep their scheme: `Bearer <redacted>`.
  /// - `Cookie` keeps its cookie names: `session=<redacted>; theme=<redacted>`.
  /// - `Set-Cookie` keeps only the cookie's name: `session=<redacted>`. Its attributes are left out too,
  ///   because a value that joins several cookies with commas would otherwise show the later ones.
  ///
  /// The URLs in `Location`, `Content-Location`, `Referer` and `Link` lose their query values, path
  /// parameter values, user name, password and fragment, as in
  /// ``Foundation/URL/redactedDescription(includingPath:)``, so an OAuth `code` in a redirect isn't
  /// logged. A value that isn't a valid URL is replaced whole.
  ///
  /// - Parameter names: Fields to redact whatever their name, compared ignoring case. Defaults to
  ///   ``HTTPField/Name/credentialNames``; pass a larger set for other fields your API uses for secrets,
  ///   such as `HTTPField.Name.credentialNames.union([signedPayload])`.
  /// - Returns: One line per field, in order, joined with newlines.
  func redactedDescription(redacting names: Set<HTTPField.Name> = HTTPField.Name.credentialNames) -> String {
    map { field in
      "\(field.name.rawName): \(HTTPField.redactedValue(of: field, redacting: names))"
    }
    .joined(separator: "\n")
  }
}

extension HTTPField {
  /// The field's value for logs; see ``HTTPTypes/HTTPFields/redactedDescription(redacting:)``.
  static func redactedValue(of field: HTTPField, redacting names: Set<HTTPField.Name>) -> String {
    let name = field.name
    if names.contains(name) || name.looksLikeCredential {
      switch name {
      case .authorization, .proxyAuthorization:
        return redactingCredentials(field.value)
      case .cookie:
        return redactingCookies(field.value)
      case .setCookie:
        return redactingSetCookie(field.value)
      default:
        return redacted
      }
    }
    if name == .link {
      return redactingLinkTargets(field.value)
    }
    if HTTPField.Name.urlValuedNames.contains(name) {
      return redactingURL(field.value)
    }
    return field.value
  }

  static let redacted = "<redacted>"

  /// `Bearer abc` as `Bearer <redacted>`. A value without a plain scheme followed by credentials is
  /// replaced whole.
  static func redactingCredentials(_ value: String) -> String {
    let trimmed = value.trimmingCharacters(in: .whitespaces)
    guard let space = trimmed.firstIndex(of: " ") else {
      return redacted
    }
    let scheme = trimmed[..<space]
    let isScheme = scheme.count <= 32 && scheme.first?.isLetter == true
      && scheme.allSatisfy { $0.isASCII && ($0.isLetter || $0.isNumber || $0 == "-" || $0 == "_" || $0 == ".") }
    return isScheme ? "\(scheme) \(redacted)" : redacted
  }

  /// `a=1; b=2` as `a=<redacted>; b=<redacted>`. A pair without a name is replaced whole.
  static func redactingCookies(_ value: String) -> String {
    value.split(separator: ";").map { pair in
      cookieName(pair).map { "\($0)=\(redacted)" } ?? redacted
    }
    .joined(separator: "; ")
  }

  /// `session=abc; Path=/; HttpOnly` as `session=<redacted>`.
  static func redactingSetCookie(_ value: String) -> String {
    guard let pair = value.split(separator: ";").first, let name = cookieName(pair) else {
      return redacted
    }
    return "\(name)=\(redacted)"
  }

  private static func cookieName(_ pair: Substring) -> String? {
    guard let equals = pair.firstIndex(of: "=") else {
      return nil
    }
    let name = pair[..<equals].trimmingCharacters(in: .whitespaces)
    return name.isEmpty ? nil : name
  }

  /// A URL or relative reference, such as a `Location` value, with its secrets removed.
  static func redactingURL(_ value: String) -> String {
    URLComponents(string: value.trimmingCharacters(in: .whitespaces))?.redactedDescription(includingPath: true)
      ?? redacted
  }

  /// `<https://api.example.com/items?cursor=abc>; rel="next"` with each `<…>` target redacted as
  /// ``redactingURL(_:)``. An unclosed `<` replaces the rest of the value.
  static func redactingLinkTargets(_ value: String) -> String {
    var result = ""
    var rest = value[...]
    while let open = rest.firstIndex(of: "<") {
      result += rest[..<open]
      let afterOpen = rest.index(after: open)
      guard let close = rest[afterOpen...].firstIndex(of: ">") else {
        return result + "<\(redacted)>"
      }
      result += "<\(redactingURL(String(rest[afterOpen..<close])))>"
      rest = rest[rest.index(after: close)...]
    }
    return result + rest
  }
}

extension HTTPField.Name {
  /// The `Link` field (RFC 8288), whose `<…>` targets can carry tokens such as pagination cursors.
  static var link: HTTPField.Name {
    #HTTPFieldName("Link")
  }

  /// Fields whose value is a URL that can carry secrets in its query, such as an OAuth `code` in a
  /// redirect's `Location`.
  static let urlValuedNames: Set<HTTPField.Name> = [.location, .contentLocation, .referer]

  /// Words in a field name that suggest its value is a secret.
  static let credentialNameFragments = [
    "token", "secret", "key", "auth", "session", "password", "passwd", "cookie", "signature", "credential",
    "csrf", "xsrf"
  ]

  /// Whether the name contains one of ``credentialNameFragments``, ignoring case.
  var looksLikeCredential: Bool {
    let name = canonicalName
    return Self.credentialNameFragments.contains { name.contains($0) }
  }
}
