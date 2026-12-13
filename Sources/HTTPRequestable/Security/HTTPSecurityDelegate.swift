//
//  HTTPSecurityDelegate.swift
//
//  Created by Waqar Malik on 11/21/26.
//

import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

#if canImport(ObjectiveC) && canImport(Security) && canImport(CryptoKit)
@preconcurrency import Security

/// A task delegate that applies a redirect policy, optional public key pinning and an optional response
/// size limit, and forwards every other callback to the delegate you give it.
///
/// Requests made through this library use ``HTTPSecurityDelegate/default`` when you pass no delegate.
/// A delegate you pass that is not an `HTTPSecurityDelegate` or an ``HTTPRedirectPolicy`` is wrapped in
/// one automatically, so a progress or metrics delegate does not turn the redirect protection off. To
/// pin keys or limit response size, pass an instance configured for that:
///
/// ```swift
/// let policy = HTTPPinningPolicy(["api.example.com": ["<primary pin>", "<backup pin>"]])
/// let delegate = HTTPSecurityDelegate(pinningPolicy: policy, maxResponseSize: 10_000_000, delegate: progressDelegate)
/// let response = try await session.performRequest(request, delegate: delegate)
/// ```
///
/// - Important: `URLSession` sends session-level challenges, such as server trust, to the session's own
///   delegate when it implements `urlSession(_:didReceive:completionHandler:)`, before any task delegate.
///   Pinning here only takes effect for sessions whose delegate does not handle those challenges.
public final class HTTPSecurityDelegate: NSObject, URLSessionTaskDelegate, Sendable {
  /// Uses ``HTTPRedirectPolicy/default`` with no pinning and no response size limit.
  public static let `default` = HTTPSecurityDelegate()

  /// The policy applied to redirects before the wrapped delegate sees them, or `nil` to follow
  /// redirects as `URLSession` proposes them.
  public let redirectPolicy: HTTPRedirectPolicy?

  /// The `HTTPPublicKeyPinning` passed to the deprecated `init(redirectPolicy:pinning:maxResponseSize:delegate:)`,
  /// held without naming its deprecated type so the rest of the library builds without warnings.
  let pinningStorage: (any Hashable & Sendable)?

  /// The pins checked for server trust challenges, by host, or `nil` to use system validation only.
  public let pinningPolicy: HTTPPinningPolicy?

  /// Receives the result of every server trust check ``pinningPolicy`` decides, accepted or not, or `nil`.
  /// See ``HTTPTrustReporter``.
  public let reporter: (any HTTPTrustReporter)?

  /// The largest response body, in bytes, accepted by `performRequest`, or `nil` for no limit. A larger
  /// response fails with `URLError(.dataLengthExceedsMaximum)` and is not read further.
  ///
  /// The limit applies to in-memory responses from `performRequest` and `object(for:)`. It does not
  /// apply to `download(for:)`, which writes to disk (see ``maxDownloadSize``), or to `bytes(for:)`,
  /// which you read yourself.
  public let maxResponseSize: Int?

  /// The largest file, in bytes, `download(for:)` writes, or `nil` for no limit. A larger download fails
  /// with `URLError(.dataLengthExceedsMaximum)` as soon as its declared length or the bytes written pass
  /// the limit; the transfer is cancelled and the partial file deleted, so a server cannot fill the disk.
  ///
  /// With a limit, the library writes the download itself to an owner-only file in the temporary
  /// directory, instead of using a `URLSession` download task, because a download task does not report
  /// its progress to a task delegate. Like any downloaded file, move or delete it when you are done.
  public let maxDownloadSize: Int?

  /// The delegate that receives every callback this one does not consume.
  public let delegate: (any URLSessionTaskDelegate)?

  /// Creates a delegate without pinning.
  ///
  /// - Parameters:
  ///   - redirectPolicy: Applied to redirects. Defaults to ``HTTPRedirectPolicy/default``.
  ///   - maxResponseSize: Largest accepted response body in bytes. Defaults to `nil`.
  ///   - maxDownloadSize: Largest file `download(for:)` writes, in bytes. Defaults to `nil`.
  ///   - delegate: Receives all other callbacks. Defaults to `nil`.
  public convenience init(redirectPolicy: HTTPRedirectPolicy? = .default, maxResponseSize: Int? = nil,
                          maxDownloadSize: Int? = nil, delegate: (any URLSessionTaskDelegate)? = nil) {
    self.init(redirectPolicy: redirectPolicy, pinningStorage: nil, pinningPolicy: nil,
              maxResponseSize: maxResponseSize, maxDownloadSize: maxDownloadSize, delegate: delegate)
  }

  /// Creates a delegate that pins public keys by host.
  ///
  /// ```swift
  /// let delegate = HTTPSecurityDelegate(pinningPolicy: policy, reporter: .handler { result in
  ///   if !result.isAccepted {
  ///     logger.error("Pinning failed: \(result, privacy: .public)")
  ///   }
  /// })
  /// ```
  ///
  /// - Parameters:
  ///   - redirectPolicy: Applied to redirects. Defaults to ``HTTPRedirectPolicy/default``.
  ///   - pinningPolicy: Pins by host for server trust challenges.
  ///   - maxResponseSize: Largest accepted response body in bytes. Defaults to `nil`.
  ///   - maxDownloadSize: Largest file `download(for:)` writes, in bytes. Defaults to `nil`.
  ///   - delegate: Receives all other callbacks. Defaults to `nil`.
  ///   - reporter: Receives the result of every check `pinningPolicy` decides. Defaults to `nil`.
  public convenience init(redirectPolicy: HTTPRedirectPolicy? = .default, pinningPolicy: HTTPPinningPolicy,
                          maxResponseSize: Int? = nil, maxDownloadSize: Int? = nil,
                          delegate: (any URLSessionTaskDelegate)? = nil, reporter: (any HTTPTrustReporter)? = nil) {
    self.init(redirectPolicy: redirectPolicy, pinningStorage: nil, pinningPolicy: pinningPolicy,
              maxResponseSize: maxResponseSize, maxDownloadSize: maxDownloadSize, delegate: delegate, reporter: reporter)
  }

  init(redirectPolicy: HTTPRedirectPolicy?, pinningStorage: (any Hashable & Sendable)?, pinningPolicy: HTTPPinningPolicy?,
       maxResponseSize: Int?, maxDownloadSize: Int? = nil, delegate: (any URLSessionTaskDelegate)?,
       reporter: (any HTTPTrustReporter)? = nil) {
    self.redirectPolicy = redirectPolicy
    self.pinningStorage = pinningStorage
    self.pinningPolicy = pinningPolicy
    self.maxResponseSize = maxResponseSize.map { Swift.max($0, 0) }
    self.maxDownloadSize = maxDownloadSize.map { Swift.max($0, 0) }
    self.delegate = delegate
    self.reporter = reporter
  }

  // MARK: Deprecated pinning

  /// Pins for server trust challenges, as one ``HTTPPinningPolicy`` entry.
  ///
  /// - Parameters:
  ///   - redirectPolicy: Applied to redirects. Defaults to ``HTTPRedirectPolicy/default``.
  ///   - pinning: Pins for server trust challenges.
  ///   - maxResponseSize: Largest accepted response body in bytes. Defaults to `nil`.
  ///   - delegate: Receives all other callbacks. Defaults to `nil`.
  @available(*, deprecated, message: "Use init(pinningPolicy:) with an HTTPPinningPolicy of HTTPPublicKeyPin values")
  public convenience init(redirectPolicy: HTTPRedirectPolicy? = .default, pinning: HTTPPublicKeyPinning?,
                          maxResponseSize: Int? = nil, delegate: (any URLSessionTaskDelegate)? = nil) {
    self.init(redirectPolicy: redirectPolicy, pinningStorage: pinning, pinningPolicy: pinning.map(HTTPPinningPolicy.init),
              maxResponseSize: maxResponseSize, delegate: delegate)
  }

  /// The pins passed to the deprecated `init(redirectPolicy:pinning:maxResponseSize:delegate:)`, or `nil`.
  /// Challenges are checked against ``pinningPolicy``, which holds the same pins.
  @available(*, deprecated, message: "Use pinningPolicy")
  public var pinning: HTTPPublicKeyPinning? {
    pinningStorage as? HTTPPublicKeyPinning
  }

  // MARK: Redirects

  /// Applies ``redirectPolicy`` to the redirect, then lets the wrapped delegate decide. A request the
  /// wrapped delegate answers with is checked against the policy again, so it can block a redirect or
  /// change the request but cannot add credentials back for another origin, leave the allowed hosts, or
  /// move from `https` to `http`.
  public func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
                         newRequest request: URLRequest, completionHandler: @escaping @Sendable (URLRequest?) -> Void) {
    let originalURL = task.currentRequest?.url ?? task.originalRequest?.url
    guard let request = redirectPolicy.map({ $0.redirectedRequest(request, from: originalURL) }) ?? request else {
      completionHandler(nil)
      return
    }
    // The wrapped delegate may answer with a request of its own. Check that one too, so a delegate cannot
    // put credentials back on a cross-origin redirect or move it from https to http.
    let redirectPolicy = redirectPolicy
    let checkedCompletion: @Sendable (URLRequest?) -> Void = { answer in
      completionHandler(answer.flatMap { answer in
        redirectPolicy.map { $0.redirectedRequest(answer, from: originalURL) } ?? answer
      })
    }
    if delegate?.urlSession?(session, task: task, willPerformHTTPRedirection: response, newRequest: request,
                             completionHandler: checkedCompletion) != nil {
      return
    }
    completionHandler(request)
  }

  // MARK: Challenges

  public func urlSession(_ session: URLSession, task: URLSessionTask, didReceive challenge: URLAuthenticationChallenge,
                         completionHandler: @escaping @Sendable (URLSession.AuthChallengeDisposition, URLCredential?) -> Void) {
    handle(challenge, session: session, task: task, completionHandler: completionHandler)
  }

  public func urlSession(_ session: URLSession, didReceive challenge: URLAuthenticationChallenge,
                         completionHandler: @escaping @Sendable (URLSession.AuthChallengeDisposition, URLCredential?) -> Void) {
    handle(challenge, session: session, task: nil, completionHandler: completionHandler)
  }

  private func handle(_ challenge: URLAuthenticationChallenge, session: URLSession, task: URLSessionTask?,
                      completionHandler: @escaping @Sendable (URLSession.AuthChallengeDisposition, URLCredential?) -> Void) {
    let protectionSpace = challenge.protectionSpace
    if protectionSpace.authenticationMethod == NSURLAuthenticationMethodServerTrust, let pinningPolicy,
       pinningPolicy.rule(forHost: protectionSpace.host) != .systemValidation {
      let trust = protectionSpace.serverTrust
      let result = trust.map { pinningPolicy.evaluate($0, forHost: protectionSpace.host) }
        ?? pinningPolicy.evaluateMissingTrust(forHost: protectionSpace.host)
      reporter?.report(result)
      if result.isAccepted, let trust {
        completionHandler(.useCredential, URLCredential(trust: trust))
      } else {
        completionHandler(.cancelAuthenticationChallenge, nil)
      }
      return
    }

    // Not ours to decide: let the wrapped delegate answer, or fall back to the system.
    if let task, delegate?.urlSession?(session, task: task, didReceive: challenge, completionHandler: completionHandler) != nil {
      return
    }
    if delegate?.urlSession?(session, didReceive: challenge, completionHandler: completionHandler) != nil {
      return
    }
    completionHandler(.performDefaultHandling, nil)
  }

  // MARK: Forwarding

  // Every other delegate callback, including data and download delegate methods, goes straight to the
  // wrapped delegate.

  override public func responds(to aSelector: Selector!) -> Bool {
    super.responds(to: aSelector) || (delegate?.responds(to: aSelector) ?? false)
  }

  override public func conforms(to aProtocol: Protocol) -> Bool {
    super.conforms(to: aProtocol) || (delegate?.conforms(to: aProtocol) ?? false)
  }

  override public func forwardingTarget(for aSelector: Selector!) -> Any? {
    if let delegate, delegate.responds(to: aSelector) {
      return delegate
    }
    return super.forwardingTarget(for: aSelector)
  }
}

extension URLSession {
  /// The delegate to give a task: `delegate` wrapped so redirect protection always applies.
  static func secureTaskDelegate(_ delegate: (any URLSessionTaskDelegate)?) -> any URLSessionTaskDelegate {
    switch delegate {
    case nil:
      HTTPSecurityDelegate.default
    case let delegate as HTTPSecurityDelegate:
      delegate
    case let delegate as HTTPRedirectPolicy:
      delegate
    case let delegate?:
      HTTPSecurityDelegate(delegate: delegate)
    }
  }

  /// The response size limit configured on `delegate`, if any.
  static func maxResponseSize(of delegate: any URLSessionTaskDelegate) -> Int? {
    (delegate as? HTTPSecurityDelegate)?.maxResponseSize
  }

  /// The download size limit configured on `delegate`, if any.
  static func maxDownloadSize(of delegate: any URLSessionTaskDelegate) -> Int? {
    (delegate as? HTTPSecurityDelegate)?.maxDownloadSize
  }

  /// The delegate to give a task after an interceptor chain forwards `forwarded`, given the `caller`'s
  /// delegate that entered the chain.
  ///
  /// The caller's redirect policy, pins and response size limit always apply, so an interceptor cannot
  /// relax them by substituting or wrapping the delegate:
  /// - `nil`, or the caller's own delegate, gives the caller's secured delegate unchanged.
  /// - Any other delegate is wrapped in an `HTTPSecurityDelegate` with the caller's settings. Callbacks
  ///   those settings do not consume reach `forwarded`, so its own redirect policy and pins still run
  ///   and can only add restrictions. The smaller of the two response size limits applies, and of the
  ///   two download size limits.
  static func chainedTaskDelegate(_ forwarded: (any URLSessionTaskDelegate)?,
                                  caller: (any URLSessionTaskDelegate)?) -> any URLSessionTaskDelegate {
    let secured = secureTaskDelegate(caller)
    guard let forwarded, forwarded !== caller, forwarded !== secured else {
      return secured
    }
    let redirectPolicy: HTTPRedirectPolicy?
    let pinning: (any Hashable & Sendable)?
    let pinningPolicy: HTTPPinningPolicy?
    let callerLimit: Int?
    let callerDownloadLimit: Int?
    let reporter: (any HTTPTrustReporter)?
    switch secured {
    case let security as HTTPSecurityDelegate:
      (redirectPolicy, pinning, pinningPolicy) = (security.redirectPolicy, security.pinningStorage, security.pinningPolicy)
      (callerLimit, callerDownloadLimit, reporter) = (security.maxResponseSize, security.maxDownloadSize, security.reporter)
    case let policy as HTTPRedirectPolicy:
      (redirectPolicy, pinning, pinningPolicy, callerLimit, callerDownloadLimit, reporter) = (policy, nil, nil, nil, nil, nil)
    default:
      (redirectPolicy, pinning, pinningPolicy, callerLimit, callerDownloadLimit, reporter) = (.default, nil, nil, nil, nil, nil)
    }
    let limits = [callerLimit, maxResponseSize(of: forwarded)].compactMap(\.self)
    let downloadLimits = [callerDownloadLimit, maxDownloadSize(of: forwarded)].compactMap(\.self)
    return HTTPSecurityDelegate(redirectPolicy: redirectPolicy, pinningStorage: pinning, pinningPolicy: pinningPolicy,
                                maxResponseSize: limits.min(), maxDownloadSize: downloadLimits.min(), delegate: forwarded,
                                reporter: reporter)
  }

  /// The redirect policy configured on `delegate`, or ``HTTPRedirectPolicy/default`` when it has none.
  ///
  /// An `HTTPSecurityDelegate` with no redirect policy still gets the default one here: turning off
  /// redirect filtering does not let interceptors move credentials to another origin.
  static func redirectPolicy(of delegate: (any URLSessionTaskDelegate)?) -> HTTPRedirectPolicy {
    switch delegate {
    case let policy as HTTPRedirectPolicy:
      policy
    case let security as HTTPSecurityDelegate:
      security.redirectPolicy ?? .default
    default:
      .default
    }
  }
}

#else

extension URLSession {
  /// The delegate to give a task. Without the Objective-C runtime a delegate cannot be wrapped, so a
  /// delegate you pass replaces the default redirect policy.
  static func secureTaskDelegate(_ delegate: (any URLSessionTaskDelegate)?) -> any URLSessionTaskDelegate {
    delegate ?? HTTPRedirectPolicy.default
  }

  static func maxResponseSize(of delegate: any URLSessionTaskDelegate) -> Int? {
    nil
  }

  static func maxDownloadSize(of delegate: any URLSessionTaskDelegate) -> Int? {
    nil
  }

  /// The delegate to give a task after an interceptor chain forwards `forwarded`. Without the
  /// Objective-C runtime a delegate cannot be wrapped, so a delegate an interceptor passes replaces the
  /// caller's, as one a caller passes replaces the default redirect policy.
  static func chainedTaskDelegate(_ forwarded: (any URLSessionTaskDelegate)?,
                                  caller: (any URLSessionTaskDelegate)?) -> any URLSessionTaskDelegate {
    secureTaskDelegate(forwarded ?? caller)
  }

  /// The redirect policy passed as `delegate`, or ``HTTPRedirectPolicy/default`` otherwise.
  static func redirectPolicy(of delegate: (any URLSessionTaskDelegate)?) -> HTTPRedirectPolicy {
    (delegate as? HTTPRedirectPolicy) ?? .default
  }
}

#endif
