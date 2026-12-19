//
//  HTTPTransferable.swift
//
//  Created by Waqar Malik on 11/17/23
//

import Foundation
import HTTPTypes
import Synchronization
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

/// A contract that enables an object to perform HTTP‑based network
/// operations.
///
/// The protocol is designed for reference types (`AnyObject`) that
/// can be shared across tasks.  It builds on
/// the lower‑level `HTTPTransportable` protocol, adding a session and
/// two asynchronous collections that allow callers to tweak the request
/// before it is sent and to react to the response afterward.
///
/// Typical conformances are view‑model or service objects that need
/// access to a shared `URLSession` and want to provide pluggable
/// behaviour such as logging, authentication, or response‑caching.
public protocol HTTPTransferable: HTTPTransportable {
  /// The `URLSession` used to execute all network requests.
  ///
  /// Conforming types usually provide a shared session (e.g.
  /// `URLSession.shared`) or inject a custom configuration for
  /// testing.  The session is read‑only; any changes should be made
  /// via the initialiser or dependency injection.
  var session: URLSession { get }

  // MARK: Request Modifiers

  /// An array of objects that can mutate an outgoing request.
  ///
  /// Each element must conform to `HTTPRequestModifier`.  The array
  /// is produced asynchronously because the modifiers may need to
  /// perform I/O (e.g. fetch a token from secure storage).
  ///
  /// As for `interceptors`, when a modifier moves the request to another
  /// origin, sensitive header values the request already carried are
  /// removed, and a move from `https` to another scheme fails.
  ///
  /// - Returns: A list of modifiers that will be applied in the
  ///   order they appear.  The default implementation can simply
  ///   return an empty array.
  var requestModifiers: [any HTTPRequestModifier] { get async }

  // MARK: Response Interceptors

  /// An array of objects that wrap each request: they can change the
  /// request before it is sent, observe or transform the response, or
  /// answer the request themselves.
  ///
  /// Each element must conform to `HTTPInterceptor`.  The array is
  /// produced asynchronously for the same reasons as
  /// `requestModifiers`.  Interceptors run after `requestModifiers`,
  /// and again for every attempt ``retryPolicy`` makes.
  ///
  /// The first interceptor is the outermost: it sees the request first
  /// and the response last.
  ///
  /// When an interceptor moves the request to another origin, sensitive
  /// header values the request already carried are removed, and a move
  /// from `https` to another scheme fails. See ``HTTPInterceptor``.
  ///
  /// - Returns: A list of interceptors in the order they run.  The
  ///   default implementation can simply return an empty array.
  var interceptors: [any HTTPInterceptor] { get async }

  /// Retry policy for handling failed requests.
  ///
  /// This property allows each request to define its own retry behavior.
  /// By default, requests do not retry (returns `nil`). Override this property
  /// to provide a custom retry policy with exponential backoff for handling
  /// transient network failures.
  ///
  /// Each retry runs the `interceptors` again, but not the `requestModifiers`.
  ///
  /// - Returns: A `RetryPolicy` instance, or `nil` to disable retries.
  var retryPolicy: RetryPolicy? { get }
}

public extension HTTPTransferable {
  /// No retries. Conforming types provide a ``RetryPolicy`` to retry transient failures.
  var retryPolicy: RetryPolicy? {
    nil
  }
}

/// Default implementations of the protocol
extension HTTPTransferable {
  /// Sends the given HTTP request through the provided interceptor chain and returns the resulting response.
  ///
  /// Wraps `interceptor` in the registered interceptors and runs the chain. The first interceptor is the
  /// outermost: it sees the request first and the response last.
  ///
  /// - Parameters:
  ///   - request: The `HTTPRequest` to send through the interceptor chain.
  ///   - body: The body that will be sent with the request, for the interceptors to read.
  ///   - next: The terminal closure that performs the network operation with the (potentially modified) request.
  ///   - delegate: An optional `URLSessionTaskDelegate` that allows customization of the request and response behavior. If not provided, a default delegate will be used.
  ///
  /// - Returns: An `HTTPClientResponse` containing the data and metadata received from the server after all interceptors have been applied.
  ///
  /// - Throws: Any error thrown by an interceptor or during the final network operation. Errors propagate up through the interceptor chain.
  func performRequest(_ request: HTTPRequest, body: HTTPClientResponse.Body, next interceptor: @escaping HTTPInterceptor.NextHandler, delegate: (any URLSessionTaskDelegate)? = nil) async throws -> HTTPClientResponse {
    let chain = await interceptors
    return try await session.performRequest(request, body: body, next: interceptor, interceptors: chain, delegate: delegate)
  }
}

/// Default implementations of the protocol
public extension HTTPTransferable {
  /// Send the request and get the raw data back
  ///
  /// `requestModifiers` run once. `interceptors` run for every attempt the retry policy makes, so a
  /// value an interceptor adds, such as a signature or a DPoP proof, is made fresh each time.
  ///
  /// - Parameters:
  ///   - request: The `HTTPRequest` for which to load data.
  ///   - body: The request body, or `nil` for none. Defaults to `nil`.
  ///   - retryPolicy: how to retry, defaults to nil
  ///   - delegate: Task-specific delegate. defaults to nil
  /// - Returns: Data and response.
  func performRequest(_ request: HTTPRequest, httpBody body: Data?, retryPolicy: RetryPolicy? = nil, delegate: (any URLSessionTaskDelegate)? = nil) async throws -> HTTPClientResponse {
    let modifiedRequest = try await request.modify(requestModifiers, for: session, redirectPolicy: URLSession.redirectPolicy(of: delegate))
    // Capture the session and policy, not `self`: the handler is `@Sendable` and conformers need not be.
    let session = session
    let retryPolicy = retryPolicy ?? self.retryPolicy
    let interceptors = await interceptors
    // An interceptor can change the method or the idempotency key, so a request that was sent as, say, a
    // `POST` without the original key ends the retries too.
    let allowsRetry = Mutex(retryPolicy?.allowsRetry(for: modifiedRequest) == true)
    let next: HTTPInterceptor.NextHandler = { request, delegate in
      if retryPolicy?.allowsRetry(for: request, original: modifiedRequest) != true {
        allowsRetry.withLock { $0 = false }
      }
      return try await session.performRequest(request, httpBody: body, delegate: delegate)
    }
    return try await RetryPolicy.perform(with: retryPolicy, canRetry: { allowsRetry.withLock { $0 } }) {
      try await session.performRequest(modifiedRequest, body: body.map(HTTPClientResponse.Body.data) ?? .empty, next: next,
                                       interceptors: interceptors, delegate: delegate)
    }
  }

  /// Send the request and get the raw data back
  /// - Parameters:
  ///   - request: The `HTTPRequestConfigurable` for which to load data.
  ///   - retryPolicy: how to retry, defaults to nil
  ///   - delegate: Task-specific delegate. defaults to nil
  /// - Returns: Data and response.
  func performRequest(_ request: some HTTPRequestConfigurable, retryPolicy: RetryPolicy? = nil, delegate: (any URLSessionTaskDelegate)? = nil) async throws -> HTTPClientResponse {
    try await performRequest(request.httpRequest, httpBody: request.httpBody, retryPolicy: retryPolicy, delegate: delegate)
  }

  /// Convenience method to upload data using an `HTTPRequestConvertible`; creates and resumes a `URLSessionUploadTask` internally.
  /// - Parameters:
  ///   - request: The `HTTPRequestConvertible` for which to upload data.
  ///   - fileURL: File to upload.
  ///   - delegate: Task-specific delegate. defaults to nil
  /// - Returns: Data and response.
  func upload(for request: some HTTPRequestConvertible, fromFile fileURL: URL, delegate: (any URLSessionTaskDelegate)? = nil) async throws -> HTTPClientResponse {
    let updatedRequest = try await request.httpRequest.modify(requestModifiers, for: session, redirectPolicy: URLSession.redirectPolicy(of: delegate))
    let session = session
    let next: HTTPInterceptor.NextHandler = {
      let (data, response) = try await session.upload(for: $0, fromFile: fileURL, delegate: URLSession.secureTaskDelegate($1))
      return HTTPClientResponse(request: $0, requestBody: .file(fileURL), response: response, responseData: data)
    }
    return try await performRequest(updatedRequest, body: .file(fileURL), next: next, delegate: delegate)
  }

  /// Convenience method to upload data using an `HTTPRequestConvertible`, creates and resumes a `URLSessionUploadTask` internally.
  /// - Parameters:
  ///   - request: The `HTTPRequestConvertible` for which to upload data.
  ///   - bodyData: Data to upload.
  ///   - delegate: Task-specific delegate. defaults to nil
  /// - Returns: Data and response.
  func upload(for request: some HTTPRequestConvertible, from bodyData: Data, delegate: (any URLSessionTaskDelegate)? = nil) async throws -> HTTPClientResponse {
    let updatedRequest = try await request.httpRequest.modify(requestModifiers, for: session, redirectPolicy: URLSession.redirectPolicy(of: delegate))
    let session = session
    let next: HTTPInterceptor.NextHandler = {
      let (data, response) = try await session.upload(for: $0, from: bodyData, delegate: URLSession.secureTaskDelegate($1))
      return HTTPClientResponse(request: $0, requestBody: .data(bodyData), response: response, responseData: data)
    }
    return try await performRequest(updatedRequest, body: .data(bodyData), next: next, delegate: delegate)
  }

  /// Convenience method to upload data using an `HTTPRequestConfigurable`, creates and resumes a `URLSessionUploadTask` internally.
  /// - Parameters:
  ///   - request: The `HTTPRequestConfigurable` for which to upload data.
  ///   - multipartForm: Data to upload.
  ///   - delegate: Task-specific delegate. defaults to nil
  /// - Returns: Data and response.
  func upload(for request: some HTTPRequestConfigurable, multipartForm: MultipartForm, delegate: (any URLSessionTaskDelegate)? = nil) async throws -> HTTPClientResponse {
    let contentType = multipartForm.contentType
    let updatedRequest = request.appendHeaderField(HTTPField(name: .contentType, value: contentType.encoded))

    if multipartForm.contentLength <= MultipartForm.encodingMemoryThreshold {
      // if we have enough memory to store data
      let data = try multipartForm.data(streamBufferSize: multipartForm.streamBufferSize)
      return try await upload(for: updatedRequest, from: data, delegate: delegate)
    }
    // write the data to file and upload the file
    let fileManager = multipartForm.fileManager
    let fileURL = try fileManager.tempFile()
    do {
      try multipartForm.write(encodedDataTo: fileURL, streamBufferSize: multipartForm.streamBufferSize)
      let result = try await upload(for: updatedRequest, fromFile: fileURL, delegate: delegate)
      try? fileManager.removeItem(at: fileURL)
      return result
    } catch {
      // Cleanup after attempted write if it fails.
      try? fileManager.removeItem(at: fileURL)
      throw error
    }
  }

  /// Convenience method to download using an `HTTPRequestConvertible`; creates and resumes a `URLSessionDownloadTask` internally.
  /// - Parameters:
  ///   - request: The `HTTPRequestConvertible` for which to download.
  ///   - delegate: Task-specific delegate. defaults to nil
  /// - Returns: Downloaded file URL and response. The file will not be removed automatically: move it
  ///   or delete it when you are done. With an `HTTPSecurityDelegate` whose `maxDownloadSize` is set, a
  ///   larger download throws `URLError(.dataLengthExceedsMaximum)` and leaves no file.
  func download(for request: some HTTPRequestConvertible, delegate: (any URLSessionTaskDelegate)? = nil) async throws -> HTTPClientResponse {
    let updatedRequest = try await request.httpRequest.modify(requestModifiers, for: session, redirectPolicy: URLSession.redirectPolicy(of: delegate))
    let session = session
    let next: HTTPInterceptor.NextHandler = {
      let (url, response) = try await session.secureDownload(for: $0, delegate: URLSession.secureTaskDelegate($1))
      return HTTPClientResponse(request: $0, response: response, responseFileURL: url)
    }
    return try await performRequest(updatedRequest, body: .empty, next: next, delegate: delegate)
  }

  // `URLSession.AsyncBytes` exists only on Apple platforms.
  #if canImport(Darwin)
  /// Returns a byte stream that conforms to AsyncSequence protocol.
  ///
  /// `requestModifiers` are applied, and the delegate is secured as for every other request.
  ///
  /// - Important: `interceptors` do not run for streamed requests, because an interceptor returns a
  ///   buffered `HTTPClientResponse` and cannot hand back a stream. Do not rely on an interceptor to
  ///   enforce a policy, such as a host allowlist or request signing, for requests made with this method.
  ///
  /// - Parameters:
  ///   - request: The `HTTPRequestConvertible` for which to load data.
  ///   - delegate: Task-specific delegate. defaults to nil
  /// - Returns: Data stream and response.
  /// - Throws: Any error thrown while building or modifying the request, or by the underlying task.
  func bytes(for request: some HTTPRequestConvertible, delegate: (any URLSessionTaskDelegate)? = nil) async throws -> (URLSession.AsyncBytes, HTTPResponse) {
    let updatedRequest = try await request.httpRequest.modify(requestModifiers, for: session, redirectPolicy: URLSession.redirectPolicy(of: delegate))
    return try await session.bytes(for: updatedRequest, delegate: URLSession.secureTaskDelegate(delegate))
  }
  #endif

  /// Creates an object from the data returned by a request.
  ///
  /// This convenience wrapper combines two steps that are common when
  /// performing network operations:
  ///
  /// 1. It sends the supplied `request` through the underlying
  ///    `URLSession`, optionally using a custom `URLSessionTaskDelegate`.
  /// 2. It checks the response with the request's `validateResponse(_:)`,
  ///    which by default accepts only `2xx` statuses.
  /// 3. It transforms the raw `Data` into the type expected by the
  ///    request via the request’s `responseDataTransformer`.
  ///
  /// - Parameters:
  ///   - request: The `HTTPRequestConfigurable` instance that
  ///     describes the network call.  Its generic `ResultType` is the
  ///     type returned by this method.
  ///   - delegate: An optional `URLSessionTaskDelegate` that can
  ///     intercept callbacks for the underlying task.  If omitted,
  ///     the session’s default delegate is used.
  ///
  /// - Returns: The object obtained by applying
  ///   `request.responseDataTransformer` to the raw data.
  ///
  /// - Throws: Any error thrown while sending the request, by
  ///   `validateResponse(_:)` (by default ``HTTPStatusError`` for a status
  ///   outside `2xx`), or by the transformer.
  ///
  /// This method is typically used inside a higher‑level service or
  /// repository that hides the details of HTTP communication from its
  /// callers.
  func object<R: HTTPRequestConfigurable>(for request: R, delegate: (any URLSessionTaskDelegate)? = nil) async throws -> R.ResultType {
    let response = try await performRequest(request, delegate: delegate)
    try request.validateResponse(response)
    return try response.transformed(using: request.responseDataTransformer)
  }
}
