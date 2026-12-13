//
//  HTTPTrustReporter.swift
//
//  Created by Waqar Malik on 12/12/26.
//

#if canImport(Security) && canImport(CryptoKit)
import Foundation
#if canImport(OSLog)
import OSLog
#endif

/// Receives the result of every server trust check an ``HTTPSecurityDelegate``'s ``HTTPPinningPolicy``
/// decides, accepted or not, for example to log or report pin failures.
///
/// Use a ready-made reporter, or combine them:
///
/// ```swift
/// // Log failures as errors and accepted connections at the debug level.
/// HTTPSecurityDelegate(pinningPolicy: policy, reporter: .logger(logger))
///
/// // Log everything, and send failures to analytics.
/// HTTPSecurityDelegate(pinningPolicy: policy, reporter: .combined([
///   .logger(logger),
///   .failuresOnly(.handler { result in analytics.track("pin_failure", result.description) })
/// ]))
/// ```
///
/// Or write your own:
///
/// ```swift
/// struct PinFailureReporter: HTTPTrustReporter {
///   func report(_ result: HTTPTrustResult) { … }
/// }
/// ```
///
/// A reporter only observes: the connection is already allowed or refused by the result. Hosts whose rule
/// is ``HTTPPinningPolicy/Rule/systemValidation`` are left to the system and are not reported. Results hold
/// hosts and public key pins, no secrets, so they can be logged as they are.
public protocol HTTPTrustReporter: Sendable {
  /// Called with the result of a server trust check.
  ///
  /// It runs on the session's delegate queue while the connection waits, so keep it short and hand slow
  /// work, such as sending a report over the network, to a task of its own.
  ///
  /// - Parameter result: The host, the rule applied, how the check ended and the pins presented.
  func report(_ result: HTTPTrustResult)
}

// MARK: - Closure

/// An ``HTTPTrustReporter`` that calls a closure; create one with ``HTTPTrustReporter/handler(_:)``.
public struct HTTPTrustReportHandler: HTTPTrustReporter {
  private let handler: @Sendable (HTTPTrustResult) -> Void

  /// Creates a reporter that passes each result to `handler`.
  /// - Parameter handler: Called with each result, on the session's delegate queue.
  public init(_ handler: @escaping @Sendable (HTTPTrustResult) -> Void) {
    self.handler = handler
  }

  public func report(_ result: HTTPTrustResult) {
    handler(result)
  }
}

public extension HTTPTrustReporter where Self == HTTPTrustReportHandler {
  /// A reporter that passes each result to `handler`.
  /// - Parameter handler: Called with each result, on the session's delegate queue.
  /// - Returns: The reporter.
  static func handler(_ handler: @escaping @Sendable (HTTPTrustResult) -> Void) -> HTTPTrustReportHandler {
    HTTPTrustReportHandler(handler)
  }
}

// MARK: - Failures only

/// An ``HTTPTrustReporter`` that passes on only refused connections; create one with
/// ``HTTPTrustReporter/failuresOnly(_:)``.
public struct HTTPTrustFailureReporter: HTTPTrustReporter {
  /// The reporter that receives the failures.
  public let base: any HTTPTrustReporter

  /// Creates a reporter that passes refused connections to `base`.
  /// - Parameter base: The reporter that receives the failures.
  public init(_ base: any HTTPTrustReporter) {
    self.base = base
  }

  public func report(_ result: HTTPTrustResult) {
    if !result.isAccepted {
      base.report(result)
    }
  }
}

public extension HTTPTrustReporter where Self == HTTPTrustFailureReporter {
  /// A reporter that passes only refused connections to `base`, such as a handler that sends a report.
  /// - Parameter base: The reporter that receives the failures.
  /// - Returns: The reporter.
  static func failuresOnly(_ base: any HTTPTrustReporter) -> HTTPTrustFailureReporter {
    HTTPTrustFailureReporter(base)
  }
}

// MARK: - Combined

/// An ``HTTPTrustReporter`` that passes each result to several reporters in turn; create one with
/// ``HTTPTrustReporter/combined(_:)``.
public struct HTTPTrustReporterGroup: HTTPTrustReporter {
  /// The reporters, in the order they receive each result.
  public let reporters: [any HTTPTrustReporter]

  /// Creates a reporter that passes each result to `reporters`, in order.
  /// - Parameter reporters: The reporters.
  public init(_ reporters: [any HTTPTrustReporter]) {
    self.reporters = reporters
  }

  public func report(_ result: HTTPTrustResult) {
    for reporter in reporters {
      reporter.report(result)
    }
  }
}

public extension HTTPTrustReporter where Self == HTTPTrustReporterGroup {
  /// A reporter that passes each result to `reporters`, in order.
  /// - Parameter reporters: The reporters.
  /// - Returns: The reporter.
  static func combined(_ reporters: [any HTTPTrustReporter]) -> HTTPTrustReporterGroup {
    HTTPTrustReporterGroup(reporters)
  }
}

// MARK: - Logger

#if canImport(OSLog)
/// An ``HTTPTrustReporter`` that writes each result to a `Logger`; create one with
/// ``HTTPTrustReporter/logger(_:acceptedLevel:refusedLevel:)``.
///
/// Each entry is the result's description, such as `api.example.com: no matching pin; presented sha256/…`.
/// It is logged as public, because it holds only hosts and public key pins.
public struct HTTPTrustLogReporter: HTTPTrustReporter {
  /// The logger written to.
  public let logger: Logger

  /// The level for accepted connections.
  public let acceptedLevel: OSLogType

  /// The level for refused connections.
  public let refusedLevel: OSLogType

  /// Creates a reporter that writes to `logger`.
  /// - Parameters:
  ///   - logger: The logger written to.
  ///   - acceptedLevel: The level for accepted connections. Defaults to `.debug`, which is not kept
  ///     unless something is streaming the log.
  ///   - refusedLevel: The level for refused connections. Defaults to `.error`.
  public init(_ logger: Logger, acceptedLevel: OSLogType = .debug, refusedLevel: OSLogType = .error) {
    self.logger = logger
    self.acceptedLevel = acceptedLevel
    self.refusedLevel = refusedLevel
  }

  public func report(_ result: HTTPTrustResult) {
    let level = result.isAccepted ? acceptedLevel : refusedLevel
    logger.log(level: level, "Server trust \(result.description, privacy: .public)")
  }
}

public extension HTTPTrustReporter where Self == HTTPTrustLogReporter {
  /// A reporter that writes each result to `logger`: refused connections at `.error` and accepted ones
  /// at `.debug`, unless other levels are given.
  /// - Parameters:
  ///   - logger: The logger written to.
  ///   - acceptedLevel: The level for accepted connections. Defaults to `.debug`.
  ///   - refusedLevel: The level for refused connections. Defaults to `.error`.
  /// - Returns: The reporter.
  static func logger(_ logger: Logger, acceptedLevel: OSLogType = .debug,
                     refusedLevel: OSLogType = .error) -> HTTPTrustLogReporter {
    HTTPTrustLogReporter(logger, acceptedLevel: acceptedLevel, refusedLevel: refusedLevel)
  }
}
#endif
#endif
