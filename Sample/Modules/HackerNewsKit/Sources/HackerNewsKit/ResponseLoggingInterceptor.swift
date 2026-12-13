//
//  ResponseLoggingInterceptor.swift
//
//  Created by Waqar Malik on 12/12/26.
//

import Foundation
import HTTPRequestable
#if canImport(OSLog)
import OSLog
#endif

/// An interceptor that logs every response, or the error that stopped one, without credentials.
///
/// Each line names the status, method and URL, with query values, path parameter values and any user
/// name or password removed, and how long the request took:
///
/// ```
/// ← 200 GET https://hacker-news.firebaseio.com/v0/item/8863.json (84 ms)
/// Content-Type: application/json; charset=utf-8
/// Set-Cookie: session=<redacted>
/// ✕ GET https://hacker-news.firebaseio.com/v0/topstories.json?print (12 ms): URLError -1009
/// ```
///
/// Bodies are never logged.
struct ResponseLoggingInterceptor {
  /// Whether to log the response's header fields, redacted, after its status line.
  let logsHeaderFields: Bool

  /// Where each entry goes.
  let log: @Sendable (String) -> Void

  /// Creates a logging interceptor.
  /// - Parameters:
  ///   - logsHeaderFields: Whether to log the response's header fields, redacted. Defaults to `false`.
  ///   - log: Where each entry goes. Defaults to the unified logging system at the debug level.
  init(logsHeaderFields: Bool = false, log: @escaping @Sendable (String) -> Void = Self.systemLog) {
    self.logsHeaderFields = logsHeaderFields
    self.log = log
  }
}

extension ResponseLoggingInterceptor {
  #if canImport(OSLog)
  private static let logger = Logger(subsystem: "HackerNewsKit", category: "Network")

  /// Logs to the unified logging system at the debug level, which is not kept unless a debugger or
  /// `log stream --level debug` is attached.
  static let systemLog: @Sendable (String) -> Void = { message in
    // The message is already redacted, so it is safe to show in full rather than as <private>.
    logger.debug("\(message, privacy: .public)")
  }
  #else
  static let systemLog: @Sendable (String) -> Void = { print($0) }
  #endif

  /// A short summary of `error` that can't contain a URL: an error's description often does, such as
  /// the failing URL in a `URLError`, which would undo the redaction.
  static func summary(of error: any Error) -> String {
    switch error {
    case let error as URLError:
      "URLError \(error.code.rawValue)"

    case is CancellationError:
      "cancelled"

    default:
      String(describing: type(of: error))
    }
  }
}

extension ResponseLoggingInterceptor: HTTPInterceptor {
  func intercept(_ request: HTTPRequest, next: @escaping NextHandler,
                 delegate: (any URLSessionTaskDelegate)?) async throws -> HTTPClientResponse {
    let clock = ContinuousClock()
    let start = clock.now
    do {
      let response = try await next(request, delegate)
      var entry = "← \(response.redactedDescription) (\(Self.milliseconds(since: start, on: clock)) ms)"
      if logsHeaderFields, !response.headerFields.isEmpty {
        entry += "\n\(response.headerFields.redactedDescription())"
      }
      log(entry)
      return response
    } catch {
      log("✕ \(request.redactedDescription) (\(Self.milliseconds(since: start, on: clock)) ms): \(Self.summary(of: error))")
      throw error
    }
  }

  private static func milliseconds(since start: ContinuousClock.Instant, on clock: ContinuousClock) -> Int {
    Int((clock.now - start) / .milliseconds(1))
  }
}
