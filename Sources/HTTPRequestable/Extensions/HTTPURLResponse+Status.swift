//
//  HTTPURLResponse+Status.swift
//
//  Created by Waqar Malik on 7/14/23.
//

import Foundation
import HTTPTypes
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

/// Extension providing a type alias for HTTP response status and computed properties for accessing headers and status.
public extension HTTPURLResponse {
  /// A type alias representing the status of an HTTP response, conforming to `ExpressibleByIntegerLiteral`.
  typealias Status = HTTPResponse.Status

  /// A computed property that returns the status of the HTTP response as a `Status` instance, initialized with the numeric value of `statusCode`.
  var status: Status {
    Status(integerLiteral: statusCode)
  }
}
