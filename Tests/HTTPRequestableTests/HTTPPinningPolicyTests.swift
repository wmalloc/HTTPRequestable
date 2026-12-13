//
//  HTTPPinningPolicyTests.swift
//
//  Created by Waqar Malik on 12/12/26.
//

#if canImport(ObjectiveC) && canImport(Security) && canImport(CryptoKit)
import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
@testable import HTTPRequestable
import OSLog
import Security
import Synchronization
import Testing

/// A server trust protection space that carries a real `SecTrust`, which a synthetic challenge can't.
private final class TrustedProtectionSpace: URLProtectionSpace, @unchecked Sendable {
  private let trust: SecTrust?

  init(host: String, trust: SecTrust?) {
    self.trust = trust
    super.init(host: host, port: 443, protocol: "https", realm: nil, authenticationMethod: NSURLAuthenticationMethodServerTrust)
  }

  required init?(coder: NSCoder) {
    nil
  }

  override var serverTrust: SecTrust? {
    trust
  }
}

/// Collects the results a delegate reports.
private final class TrustResultRecorder: HTTPTrustReporter {
  private let storage = Mutex<[HTTPTrustResult]>([])

  var results: [HTTPTrustResult] {
    storage.withLock { $0 }
  }

  func report(_ result: HTTPTrustResult) {
    storage.withLock { $0.append(result) }
  }
}

struct HTTPPublicKeyPinTests {
  @Test("A pin is parsed from a base64 SHA-256 hash, with or without a sha256/ prefix", arguments: [
    TestCertificates.ecPin,
    "sha256/\(TestCertificates.ecPin)",
    "SHA256/\(TestCertificates.ecPin)",
    "  \(TestCertificates.ecPin)\n"
  ])
  func parses(_ value: String) throws {
    let pin = try #require(HTTPPublicKeyPin(value))
    #expect(pin.sha256.count == 32)
    #expect(pin.base64EncodedHash == TestCertificates.ecPin)
    #expect(pin.description == "sha256/\(TestCertificates.ecPin)")
  }

  @Test("Anything that isn't a 32-byte base64 hash is rejected", arguments: [
    "", "not base64!", "sha256/", TestCertificates.ecPin.dropLast(4) + "",
    Data(repeating: 1, count: 31).base64EncodedString(), Data(repeating: 1, count: 33).base64EncodedString(),
    "backup"
  ])
  func rejects(_ value: String) {
    #expect(HTTPPublicKeyPin(value) == nil)
  }

  @Test("Pins are equal however they were written")
  func equality() {
    #expect(HTTPPublicKeyPin(TestCertificates.ecPin) == HTTPPublicKeyPin("sha256/\(TestCertificates.ecPin)"))
    #expect(HTTPPublicKeyPin(TestCertificates.ecPin) != HTTPPublicKeyPin(TestCertificates.rsaPin))
  }

  @Test("A pin can be made from a certificate or a key, matching openssl")
  func fromCertificate() throws {
    let ec = try TestCertificates.certificate(TestCertificates.ecDER)
    let rsa = try TestCertificates.certificate(TestCertificates.rsaDER)
    #expect(HTTPPublicKeyPin(certificate: ec)?.base64EncodedHash == TestCertificates.ecPin)
    #expect(HTTPPublicKeyPin(certificate: rsa)?.base64EncodedHash == TestCertificates.rsaPin)
    let key = try #require(SecCertificateCopyKey(ec))
    #expect(HTTPPublicKeyPin(publicKey: key) == HTTPPublicKeyPin(certificate: ec))
  }

  @Test("A string literal makes a pin")
  func literal() {
    let pin: HTTPPublicKeyPin = "LxpGyHQz+lJx1MwgSvOeNq/n1gW/kPEqMibyLAvUOiM="
    #expect(pin.base64EncodedHash == TestCertificates.ecPin)
  }
}

struct HTTPPinningPolicyTests {
  private let ec = HTTPPublicKeyPin(TestCertificates.ecPin)!
  private let rsa = HTTPPublicKeyPin(TestCertificates.rsaPin)!

  // MARK: Rules

  @Test("Exact hosts match ignoring case and a trailing dot, but not their subdomains")
  func exactHosts() {
    let policy = HTTPPinningPolicy(["API.Example.com.": [ec]])
    #expect(policy.hostPins == ["api.example.com": [ec]])
    for host in ["api.example.com", "API.EXAMPLE.COM", "api.example.com."] {
      #expect(policy.rule(forHost: host) == .pinned([ec]))
    }
    #expect(policy.rule(forHost: "www.api.example.com") == .systemValidation)
    #expect(policy.rule(forHost: "example.com") == .systemValidation)
  }

  @Test("Domains cover themselves and their subdomains, not look-alikes")
  func domains() {
    let policy = HTTPPinningPolicy([:], includingSubdomainsOf: ["example.com": [ec]])
    #expect(policy.rule(forHost: "example.com") == .pinned([ec]))
    #expect(policy.rule(forHost: "a.b.example.com.") == .pinned([ec]))
    #expect(policy.rule(forHost: "badexample.com") == .systemValidation)
    #expect(policy.rule(forHost: "example.com.evil.net") == .systemValidation)
  }

  @Test("The most specific entry wins: exact host, then the longest domain")
  func precedence() {
    let other = HTTPPublicKeyPin(Data(repeating: 7, count: 32).base64EncodedString())!
    let policy = HTTPPinningPolicy(["login.cdn.example.com": [other]],
                                   includingSubdomainsOf: ["example.com": [ec], "cdn.example.com": [rsa]])
    #expect(policy.rule(forHost: "login.cdn.example.com") == .pinned([other]))
    #expect(policy.rule(forHost: "img.cdn.example.com") == .pinned([rsa]))
    #expect(policy.rule(forHost: "api.example.com") == .pinned([ec]))
  }

  @Test("Unlisted hosts follow otherHosts", arguments: [
    HTTPPinningPolicy.Rule.systemValidation, .reject, .pinned([HTTPPublicKeyPin(TestCertificates.rsaPin)!])
  ])
  func otherHosts(_ rule: HTTPPinningPolicy.Rule) {
    let policy = HTTPPinningPolicy(["api.example.com": [ec]], otherHosts: rule)
    #expect(policy.rule(forHost: "elsewhere.example.org") == rule)
    #expect(policy.rule(forHost: "api.example.com") == .pinned([ec]))
  }

  @Test("Hosts that are the same after normalizing have their pins combined")
  func duplicateHosts() {
    let policy = HTTPPinningPolicy(["api.example.com": [ec], "API.example.com.": [rsa]])
    #expect(policy.rule(forHost: "api.example.com") == .pinned([ec, rsa]))
  }

  // MARK: From HTTPPublicKeyPinning

  @Test("HTTPPublicKeyPinning becomes the equivalent policy")
  @available(*, deprecated, message: "Tests deprecated pinning API")
  func fromPublicKeyPinning() {
    let everyHost = HTTPPinningPolicy(HTTPPublicKeyPinning(publicKeyHashes: [TestCertificates.ecPin]))
    #expect(everyHost.rule(forHost: "anything.example") == .pinned([ec]))

    let exact = HTTPPinningPolicy(HTTPPublicKeyPinning(publicKeyHashes: [TestCertificates.ecPin], hosts: ["Example.com"]))
    #expect(exact.rule(forHost: "example.com.") == .pinned([ec]))
    #expect(exact.rule(forHost: "api.example.com") == .systemValidation)

    let subdomains = HTTPPinningPolicy(HTTPPublicKeyPinning(publicKeyHashes: [TestCertificates.ecPin], hosts: ["example.com"],
                                                            includesSubdomains: true))
    #expect(subdomains.rule(forHost: "api.example.com") == .pinned([ec]))
  }

  @Test("Invalid hashes are left out, so a host with none refuses every connection")
  @available(*, deprecated, message: "Tests deprecated pinning API")
  func invalidHashes() {
    let mixed = HTTPPinningPolicy(HTTPPublicKeyPinning(publicKeyHashes: [TestCertificates.ecPin, "backup"], hosts: ["a.example"]))
    #expect(mixed.rule(forHost: "a.example") == .pinned([ec]))
    let none = HTTPPinningPolicy(HTTPPublicKeyPinning(publicKeyHashes: ["backup"], hosts: ["a.example"]))
    #expect(none.rule(forHost: "a.example") == .pinned([]))
  }

  @Test("HTTPPublicKeyPinning ignores a trailing dot too")
  @available(*, deprecated, message: "Tests deprecated pinning API")
  func legacyTrailingDot() {
    let pins = HTTPPublicKeyPinning(publicKeyHashes: [], hosts: ["api.example.com."])
    #expect(pins.applies(toHost: "api.example.com."))
    #expect(pins.applies(toHost: "API.example.com"))
    let subdomains = HTTPPublicKeyPinning(publicKeyHashes: [], hosts: ["example.com"], includesSubdomains: true)
    #expect(subdomains.applies(toHost: "api.example.com."))
  }

  // MARK: Evaluation

  /// A trust for `der` that the system accepts, because the certificate is its own anchor.
  private func anchoredTrust(_ der: String) throws -> SecTrust {
    let certificate = try TestCertificates.certificate(der)
    var trust: SecTrust?
    #expect(SecTrustCreateWithCertificates(certificate, SecPolicyCreateBasicX509(), &trust) == errSecSuccess)
    let anchored = try #require(trust)
    #expect(SecTrustSetAnchorCertificates(anchored, [certificate] as CFArray) == errSecSuccess)
    #expect(SecTrustSetAnchorCertificatesOnly(anchored, true) == errSecSuccess)
    return anchored
  }

  @Test("A pinned host is accepted with the pin that matched")
  func acceptsMatchingPin() throws {
    let policy = HTTPPinningPolicy(["ec.example": [ec, rsa]])
    let result = policy.evaluate(try anchoredTrust(TestCertificates.ecDER), forHost: "EC.example.")
    #expect(result.isAccepted)
    #expect(result.outcome == .accepted(matchedPin: ec))
    #expect(result.host == "ec.example")
    #expect(result.rule == .pinned([ec, rsa]))
    #expect(result.presentedPins == [ec])
    #expect(result.description == "ec.example: accepted, matched sha256/\(TestCertificates.ecPin)")
  }

  @Test("A pinned host whose chain has no pinned key is refused, showing the keys presented")
  func refusesMismatch() throws {
    let policy = HTTPPinningPolicy(["rsa.example": [rsa], "none.example": []])
    for host in ["rsa.example", "none.example"] {
      let result = policy.evaluate(try anchoredTrust(TestCertificates.ecDER), forHost: host)
      #expect(!result.isAccepted)
      #expect(result.outcome == .noMatchingPin)
      #expect(result.presentedPins == [ec])
      #expect(result.description == "\(host): no matching pin; presented sha256/\(TestCertificates.ecPin)")
    }
  }

  @Test("An unpinned host gets the system's validation, with no pin")
  func acceptsUnpinnedHost() throws {
    let result = HTTPPinningPolicy(["ec.example": [ec]]).evaluate(try anchoredTrust(TestCertificates.rsaDER), forHost: "other.example")
    #expect(result.outcome == .accepted(matchedPin: nil))
    #expect(result.rule == .systemValidation)
    #expect(result.description == "other.example: accepted by system validation")
  }

  @Test("A host under .reject is refused without validating the chain")
  func refusesRejectedHost() throws {
    let policy = HTTPPinningPolicy(["ec.example": [ec]], otherHosts: .reject)
    let result = policy.evaluate(try anchoredTrust(TestCertificates.ecDER), forHost: "other.example")
    #expect(!result.isAccepted)
    #expect(result.outcome == .hostRejected)
    #expect(result.rule == .reject)
    #expect(result.description == "other.example: host not allowed; presented sha256/\(TestCertificates.ecPin)")
  }

  @Test("A pinned key does not rescue a chain the system rejects, and the system's code is kept")
  func systemValidationFirst() throws {
    let certificate = try TestCertificates.certificate(TestCertificates.ecDER)
    var trust: SecTrust?
    #expect(SecTrustCreateWithCertificates(certificate, SecPolicyCreateSSL(true, "ec.example" as CFString), &trust) == errSecSuccess)
    let untrusted = try #require(trust)

    let result = HTTPPinningPolicy(["ec.example": [ec]]).evaluate(untrusted, forHost: "ec.example")
    #expect(!result.isAccepted)
    guard case .systemValidationFailed(let code) = result.outcome else {
      Issue.record("Expected systemValidationFailed, got \(result.outcome)")
      return
    }
    #expect(code != 0)
    #expect(result.presentedPins == [ec])
    #expect(result.description.hasPrefix("ec.example: system validation failed (OSStatus \(code))"))
  }

  // MARK: HTTPSecurityDelegate

  private func disposition(of delegate: HTTPSecurityDelegate, host: String) throws -> URLSession.AuthChallengeDisposition? {
    let space = URLProtectionSpace(host: host, port: 443, protocol: "https", realm: nil,
                                   authenticationMethod: NSURLAuthenticationMethodServerTrust)
    let challenge = URLAuthenticationChallenge(protectionSpace: space, proposedCredential: nil, previousFailureCount: 0,
                                               failureResponse: nil, error: nil, sender: ChallengeSender())
    let task = try URLSession.shared.dataTask(with: #require(URL(string: "https://\(host)")))
    defer { task.cancel() }
    let result = Box<URLSession.AuthChallengeDisposition?>(nil)
    delegate.urlSession(URLSession.shared, task: task, didReceive: challenge) { disposition, _ in result.value = disposition }
    return result.value
  }

  @Test("The delegate decides pinned and refused hosts itself, and forwards the rest")
  func delegateUsesPolicy() throws {
    let custom = RecordingDelegate()
    let policy = HTTPPinningPolicy(["api.example.com": [ec]], includingSubdomainsOf: ["blocked.example": []])
    let delegate = HTTPSecurityDelegate(pinningPolicy: policy, delegate: custom)
    #expect(delegate.pinningPolicy == policy)
    #expect(delegate.pinningStorage == nil)

    // A synthetic challenge carries no serverTrust, so a pinned host is cancelled.
    #expect(try disposition(of: delegate, host: "api.example.com.") == .cancelAuthenticationChallenge)
    #expect(try disposition(of: delegate, host: "x.blocked.example") == .cancelAuthenticationChallenge)
    #expect(custom.challengeCount == 0)

    #expect(try disposition(of: delegate, host: "other.example.org") == .rejectProtectionSpace)
    #expect(custom.challengeCount == 1)
  }

  @Test("otherHosts: .reject refuses unlisted hosts without asking the wrapped delegate")
  func delegateRejectsOtherHosts() throws {
    let custom = RecordingDelegate()
    let delegate = HTTPSecurityDelegate(pinningPolicy: HTTPPinningPolicy(["api.example.com": [ec]], otherHosts: .reject),
                                        delegate: custom)
    #expect(try disposition(of: delegate, host: "other.example.org") == .cancelAuthenticationChallenge)
    #expect(custom.challengeCount == 0)
  }

  @Test("pinning: still works, as the equivalent policy, including a trailing-dot host")
  @available(*, deprecated, message: "Tests deprecated pinning API")
  func delegateLegacyPinning() throws {
    let pins = HTTPPublicKeyPinning(publicKeyHashes: [TestCertificates.ecPin], hosts: ["api.example.com"])
    let custom = RecordingDelegate()
    let delegate = HTTPSecurityDelegate(pinning: pins, delegate: custom)
    #expect(delegate.pinning == pins)
    #expect(delegate.pinningPolicy == HTTPPinningPolicy(pins))
    #expect(try disposition(of: delegate, host: "api.example.com.") == .cancelAuthenticationChallenge)
    #expect(custom.challengeCount == 0)
  }

  @Test("An interceptor's delegate keeps the caller's pinning policy")
  func chainedDelegateKeepsPolicy() {
    let policy = HTTPPinningPolicy(["api.example.com": [ec]], otherHosts: .reject)
    let caller = HTTPSecurityDelegate(pinningPolicy: policy, maxResponseSize: 100)
    let chained = URLSession.chainedTaskDelegate(RecordingDelegate(), caller: caller) as? HTTPSecurityDelegate
    #expect(chained?.pinningPolicy == policy)
    #expect(chained?.maxResponseSize == 100)
  }

  // MARK: Reporting

  private func answer(_ delegate: HTTPSecurityDelegate, host: String,
                      trust: SecTrust?) throws -> URLSession.AuthChallengeDisposition? {
    let challenge = URLAuthenticationChallenge(protectionSpace: TrustedProtectionSpace(host: host, trust: trust),
                                               proposedCredential: nil, previousFailureCount: 0, failureResponse: nil,
                                               error: nil, sender: ChallengeSender())
    let task = try URLSession.shared.dataTask(with: #require(URL(string: "https://\(host)")))
    defer { task.cancel() }
    let result = Box<URLSession.AuthChallengeDisposition?>(nil)
    delegate.urlSession(URLSession.shared, task: task, didReceive: challenge) { disposition, _ in result.value = disposition }
    return result.value
  }

  @Test("The reporter hears about accepted and refused connections, and they are enforced")
  func reportsResults() throws {
    let recorder = TrustResultRecorder()
    let policy = HTTPPinningPolicy(["ec.example": [ec], "rsa.example": [rsa]])
    let delegate = HTTPSecurityDelegate(pinningPolicy: policy, reporter: recorder)

    #expect(try answer(delegate, host: "ec.example", trust: anchoredTrust(TestCertificates.ecDER)) == .useCredential)
    #expect(try answer(delegate, host: "rsa.example", trust: anchoredTrust(TestCertificates.ecDER)) == .cancelAuthenticationChallenge)

    #expect(recorder.results.map(\.outcome) == [.accepted(matchedPin: ec), .noMatchingPin])
    #expect(recorder.results.map(\.host) == ["ec.example", "rsa.example"])
    #expect(recorder.results.last?.presentedPins == [ec])
  }

  @Test("A challenge without a server trust is reported as an empty chain, or a refused host")
  func reportsMissingTrust() throws {
    let recorder = TrustResultRecorder()
    let policy = HTTPPinningPolicy(["ec.example": [ec]], otherHosts: .reject)
    let delegate = HTTPSecurityDelegate(pinningPolicy: policy, reporter: recorder)

    #expect(try answer(delegate, host: "ec.example", trust: nil) == .cancelAuthenticationChallenge)
    #expect(try answer(delegate, host: "other.example", trust: nil) == .cancelAuthenticationChallenge)
    #expect(recorder.results.map(\.outcome) == [.emptyChain, .hostRejected])
    #expect(recorder.results.first?.description == "ec.example: no certificates presented")
  }

  @Test("Hosts left to the system are not reported")
  func systemValidationNotReported() throws {
    let recorder = TrustResultRecorder()
    let delegate = HTTPSecurityDelegate(pinningPolicy: HTTPPinningPolicy(["ec.example": [ec]]), reporter: recorder)
    #expect(try answer(delegate, host: "other.example", trust: anchoredTrust(TestCertificates.rsaDER)) == .performDefaultHandling)
    #expect(recorder.results.isEmpty)
  }

  @Test("An interceptor's delegate keeps the caller's reporter")
  func chainedDelegateKeepsHandler() throws {
    let recorder = TrustResultRecorder()
    let caller = HTTPSecurityDelegate(pinningPolicy: HTTPPinningPolicy(["ec.example": [ec]]), reporter: recorder)
    let chained = try #require(URLSession.chainedTaskDelegate(RecordingDelegate(), caller: caller) as? HTTPSecurityDelegate)
    #expect(try answer(chained, host: "ec.example", trust: anchoredTrust(TestCertificates.ecDER)) == .useCredential)
    #expect(recorder.results.map(\.outcome) == [.accepted(matchedPin: ec)])
  }

  @Test("A closure can report through .handler")
  func handlerReporter() throws {
    let outcomes = Mutex<[HTTPTrustResult.Outcome]>([])
    let delegate = HTTPSecurityDelegate(pinningPolicy: HTTPPinningPolicy(["ec.example": [ec]]),
                                        reporter: .handler { result in outcomes.withLock { $0.append(result.outcome) } })
    #expect(try answer(delegate, host: "ec.example", trust: anchoredTrust(TestCertificates.ecDER)) == .useCredential)
    #expect(outcomes.withLock { $0 } == [.accepted(matchedPin: ec)])
  }

  // MARK: Ready-made reporters

  private func trustResult(_ outcome: HTTPTrustResult.Outcome, host: String = "api.example.com") -> HTTPTrustResult {
    HTTPTrustResult(host: host, rule: .pinned([ec]), outcome: outcome, presentedPins: [ec])
  }

  @Test("failuresOnly passes on only refused connections")
  func failuresOnlyReporter() {
    let recorder = TrustResultRecorder()
    let reporter: any HTTPTrustReporter = .failuresOnly(recorder)
    for outcome in [HTTPTrustResult.Outcome.accepted(matchedPin: ec), .noMatchingPin, .accepted(matchedPin: nil),
                    .hostRejected, .systemValidationFailed(code: -67_808), .emptyChain] {
      reporter.report(trustResult(outcome))
    }
    #expect(recorder.results.map(\.outcome) == [.noMatchingPin, .hostRejected, .systemValidationFailed(code: -67_808), .emptyChain])
  }

  @Test("combined passes each result to every reporter, in order")
  func combinedReporter() {
    let order = Mutex<[String]>([])
    let first = TrustResultRecorder()
    let reporter: any HTTPTrustReporter = .combined([
      .handler { _ in order.withLock { $0.append("first") } },
      first,
      .failuresOnly(.handler { _ in order.withLock { $0.append("failure") } }),
      .handler { _ in order.withLock { $0.append("last") } }
    ])
    reporter.report(trustResult(.accepted(matchedPin: ec)))
    reporter.report(trustResult(.noMatchingPin))
    #expect(order.withLock { $0 } == ["first", "last", "first", "failure", "last"])
    #expect(first.results.count == 2)
    #expect(HTTPTrustReporterGroup([]).reporters.isEmpty)
  }

  @Test("logger writes accepted connections at debug and refused ones at error, unless told otherwise")
  func loggerReporter() {
    let logger = Logger(subsystem: "HTTPRequestableTests", category: "Pinning")
    let defaults = HTTPTrustLogReporter(logger)
    #expect(defaults.acceptedLevel == .debug)
    #expect(defaults.refusedLevel == .error)
    let custom: HTTPTrustLogReporter = .logger(logger, acceptedLevel: .info, refusedLevel: .fault)
    #expect(custom.acceptedLevel == .info)
    #expect(custom.refusedLevel == .fault)

    // The log can't be read back here; check that reporting through it works for both kinds of result.
    defaults.report(trustResult(.accepted(matchedPin: ec)))
    defaults.report(trustResult(.noMatchingPin))
  }

  @Test("Ready-made reporters can be given to the delegate directly")
  func delegateWithReadyMadeReporters() throws {
    let recorder = TrustResultRecorder()
    let delegate = HTTPSecurityDelegate(
      pinningPolicy: HTTPPinningPolicy(["ec.example": [ec], "rsa.example": [rsa]]),
      reporter: .combined([.logger(Logger(subsystem: "HTTPRequestableTests", category: "Pinning")), .failuresOnly(recorder)]))
    #expect(try answer(delegate, host: "ec.example", trust: anchoredTrust(TestCertificates.ecDER)) == .useCredential)
    #expect(try answer(delegate, host: "rsa.example", trust: anchoredTrust(TestCertificates.ecDER)) == .cancelAuthenticationChallenge)
    #expect(recorder.results.map(\.outcome) == [.noMatchingPin])
  }
}
#endif
