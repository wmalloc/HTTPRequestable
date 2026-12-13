//
//  HTTPFields+Dictionary.swift
//
//  Created by Waqar Malik on 5/18/24.
//

import Foundation
import HTTPTypes
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

/// Extension providing convenience initializers and computed properties for HTTP fields (headers).
public extension HTTPFields {
  /// Initializes a new `HTTPFields` instance from a dictionary of raw string values where keys represent header names and values represent header values.
  /// - Parameter rawValue: A dictionary with strings as keys and values representing the headers' names and their corresponding values.
  init(rawValue: [String: String]) {
    self.init()
    for (key, value) in rawValue {
      guard let name = HTTPField.Name(key) else {
        continue
      }
      let field = HTTPField(name: name, value: value)
      append(field)
    }
  }

  /// A computed property that combines the fields into a dictionary where keys are `HTTPField.Name` and values are header values as strings.
  private var combinedFields: [HTTPField.Name: String] {
    reduce(into: [:]) { $0[$1.name] = self[$1.name] }
  }

  /// A computed property that returns the fields as a dictionary where keys are raw string representations of `HTTPField.Name` and values are header values as
  /// dictionary
  var rawValue: [String: String] {
    var headerFields = [String: String](minimumCapacity: combinedFields.count)
    for (name, value) in combinedFields {
      headerFields[name.rawName] = value
    }
    return headerFields
  }
}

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
