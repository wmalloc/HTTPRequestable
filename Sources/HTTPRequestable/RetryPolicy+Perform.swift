//
//  RetryPolicy+Perform.swift
//
//  Created by Waqar Malik on 12/16/26.
//

import Foundation

extension RetryPolicy {
  /// Calls `send` until it succeeds, fails in a way `policy` does not retry, or the retries are used up.
  ///
  /// A retryable status such as `503` is retried; once the retries are used up, the last response is
  /// returned as it is, for the caller to validate.
  ///
  /// - Parameters:
  ///   - policy: How to retry, or `nil` to call `send` once.
  ///   - canRetry: Checked after each attempt; `false` ends the retries whatever the policy says.
  ///   - send: Makes one attempt.
  /// - Returns: The last response.
  /// - Throws: The last error from `send`, or `CancellationError` when cancelled while waiting to retry.
  static func perform(with policy: RetryPolicy?, canRetry: () -> Bool,
                      send: () async throws -> HTTPClientResponse) async throws -> HTTPClientResponse {
    var attempt = 0
    var generator = SystemRandomNumberGenerator()
    while true {
      let delay: TimeInterval
      do {
        let response = try await send()
        guard let policy, canRetry(),
              let responseDelay = policy.retryDelay(after: response.response, attempt: attempt, now: Date(), using: &generator)
        else {
          return response
        }
        delay = responseDelay
      } catch {
        guard let policy, canRetry(), policy.shouldRetry(error: error, attempt: attempt) else {
          throw error
        }
        delay = policy.retryDelay(for: attempt, using: &generator)
      }
      try await Task.sleep(for: .seconds(delay))
      attempt += 1
    }
  }
}
