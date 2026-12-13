//
//  URLSessionConfiguration+HTTPFields.swift
//
//  Created by Waqar Malik on 1/14/23.
//

import Foundation
import HTTPTypes
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

public extension URLSessionConfiguration {
  /// The HTTP header fields of the session configuration as an `HTTPFields` instance.
  ///
  /// This property provides a convenient way to access or modify the `httpAdditionalHeaders` for a session configuration.
  /// Reading it keeps every header whose name is a string: values that are not strings, such as numbers,
  /// are written as text. Fields are sorted by name, since `httpAdditionalHeaders` has no order.
  var httpFields: HTTPFields? {
    get {
      guard let headers = httpAdditionalHeaders else { return nil }
      var named: [(name: String, value: Any)] = []
      for (key, value) in headers {
        if let key = key as? String {
          named.append((key, value))
        }
      }
      var fields = HTTPFields()
      for header in named.sorted(by: { $0.name < $1.name }) {
        guard let name = HTTPField.Name(header.name) else {
          continue
        }
        fields.append(HTTPField(name: name, value: (header.value as? String) ?? "\(header.value)"))
      }
      return fields
    }
    set {
      httpAdditionalHeaders = newValue?.rawValue
    }
  }
}
