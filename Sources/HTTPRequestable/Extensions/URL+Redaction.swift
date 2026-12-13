//
//  URL+Redaction.swift
//
//  Created by Waqar Malik on 12/12/26.
//

import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

public extension URL {
  /// The URL for logs, such as `https://api.example.com/v1/items;v?page&limit`.
  ///
  /// The same as ``redactedDescription(includingPath:)`` with the path included.
  var redactedDescription: String {
    redactedDescription(includingPath: true)
  }

  /// The URL for logs, without the values that can carry tokens or customer data.
  ///
  /// Query values are removed, and so are the values of path parameters such as `;jsessionid=…`; their
  /// names are kept. Any user name, password and fragment are removed.
  ///
  /// The rest of the path is kept, so a secret in a path segment, such as `/reset/<token>`, would be
  /// logged. For such URLs pass `includingPath: false`, which gives `https://api.example.com/<redacted>?page`.
  ///
  /// - Parameter includingPath: Whether to include the path. Defaults to `true`.
  /// - Returns: The redacted URL, or `<redacted>` when it can't be parsed.
  func redactedDescription(includingPath: Bool) -> String {
    URLComponents(url: self, resolvingAgainstBaseURL: false)?.redactedDescription(includingPath: includingPath)
      ?? "<redacted>"
  }
}

public extension URLRequest {
  /// The method and URL for logs, such as `GET https://api.example.com/v1/items?page&limit`.
  ///
  /// The same as ``redactedDescription(includingPath:)`` with the path included.
  var redactedDescription: String {
    redactedDescription(includingPath: true)
  }

  /// The method and URL for logs, redacted as ``Foundation/URL/redactedDescription(includingPath:)``
  /// describes.
  ///
  /// Header fields and the body are left out. Log the fields with
  /// ``HTTPTypes/HTTPFields/redactedDescription(redacting:)``, for example from `request.httpRequest?.headerFields`.
  ///
  /// - Parameter includingPath: Whether to include the path. Defaults to `true`.
  /// - Returns: The method, a space, and the redacted URL; `<no URL>` when the request has none.
  func redactedDescription(includingPath: Bool) -> String {
    "\(httpMethod ?? "GET") \(url?.redactedDescription(includingPath: includingPath) ?? "<no URL>")"
  }
}

extension URLComponents {
  /// The components as a string for logs; see ``Foundation/URL/redactedDescription(includingPath:)``.
  /// Works for relative references such as `/callback?code=abc` too.
  func redactedDescription(includingPath: Bool) -> String {
    var components = self
    components.user = nil
    components.password = nil
    components.fragment = nil
    components.queryItems = components.queryItems?.map { URLQueryItem(name: $0.name, value: nil) }
    let query = components.percentEncodedQuery
    let path = components.percentEncodedPath
    components.percentEncodedQuery = nil
    components.percentEncodedPath = ""

    var description = components.string ?? ""
    if includingPath {
      description += Self.redactingPathParameters(path)
    } else {
      description += components.host == nil ? "<redacted>" : "/<redacted>"
    }
    if let query, !query.isEmpty {
      description += "?\(query)"
    }
    return description
  }

  /// `path` with the values of its path parameters removed: `/items;jsessionid=abc;v=2` becomes
  /// `/items;jsessionid;v`.
  static func redactingPathParameters(_ path: String) -> String {
    path.split(separator: "/", omittingEmptySubsequences: false).map { segment in
      let parts = segment.split(separator: ";", omittingEmptySubsequences: false)
      guard parts.count > 1 else {
        return String(segment)
      }
      let names = parts.dropFirst().map { $0.prefix { $0 != "=" } }
      return ([parts[0]] + names).joined(separator: ";")
    }
    .joined(separator: "/")
  }
}
