//
//  HTTPRequest+Redaction.swift
//
//  Created by Waqar Malik on 12/7/26.
//

import Foundation
import HTTPTypes
import HTTPTypesFoundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

public extension HTTPRequest {
  /// The method and URL for logs, such as `GET https://api.example.com/v1/items;v?page&limit`.
  ///
  /// The same as ``redactedDescription(includingPath:)`` with the path included.
  var redactedDescription: String {
    redactedDescription(includingPath: true)
  }

  /// The method and URL for logs, without the values that can carry tokens or customer data.
  ///
  /// Query values are removed, and so are the values of path parameters such as `;jsessionid=…`; their
  /// names are kept. Any user name, password and fragment are removed. Header fields and the body are
  /// left out: log the fields with ``HTTPTypes/HTTPFields/redactedDescription(redacting:)``.
  ///
  /// The rest of the path is kept, so a secret in a path segment, such as `/reset/<token>`, would be
  /// logged. For such endpoints pass `includingPath: false`, which gives
  /// `GET https://api.example.com/<redacted>?page`.
  ///
  /// - Parameter includingPath: Whether to include the path. Defaults to `true`.
  /// - Returns: The method, a space, and the redacted URL.
  func redactedDescription(includingPath: Bool) -> String {
    guard let url, let components = URLComponents(url: url, resolvingAgainstBaseURL: false) else {
      // Without a scheme and authority there is no URL; keep the path up to its query.
      let path = path.map { String($0.prefix { $0 != "?" && $0 != "#" }) } ?? ""
      return "\(method) \(includingPath ? URLComponents.redactingPathParameters(path) : "<redacted>")"
    }
    return "\(method) \(components.redactedDescription(includingPath: includingPath))"
  }
}

public extension HTTPClientResponse {
  /// The status and the request's method and URL for logs, such as
  /// `404 GET https://api.example.com/v1/items?page`.
  ///
  /// The same as ``redactedDescription(includingPath:)`` with the path included.
  var redactedDescription: String {
    redactedDescription(includingPath: true)
  }

  /// The status code and the request's method and URL for logs, redacted as
  /// ``HTTPTypes/HTTPRequest/redactedDescription(includingPath:)`` describes. Header fields and bodies are
  /// left out: log them with ``HTTPTypes/HTTPFields/redactedDescription(redacting:)``.
  ///
  /// - Parameter includingPath: Whether to include the request's path. Defaults to `true`.
  /// - Returns: The status code, a space, and the request's redacted description.
  func redactedDescription(includingPath: Bool) -> String {
    "\(status.code) \(request.redactedDescription(includingPath: includingPath))"
  }
}
