//
//  HTTPTransportable+Destination.swift
//
//  Created by Waqar Malik on 12/12/26.
//

import Foundation
import HTTPTypes
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

public extension HTTPTransportable {
  /// Downloads `request` and moves the file to `destination`, so it does not stay in the temporary directory.
  ///
  /// ```swift
  /// let documents = try FileManager.default.url(for: .documentDirectory, in: .userDomainMask,
  ///                                             appropriateFor: nil, create: true)
  /// let response = try await client.download(for: reportRequest, to: documents.appendingPathComponent("report.pdf"))
  /// ```
  ///
  /// The download goes through ``HTTPTransportable/download(for:delegate:)``, so interceptors, redirect protection and an
  /// `HTTPSecurityDelegate`'s `maxDownloadSize` apply. Then:
  ///
  /// - A status outside `2xx` throws ``HTTPStatusError``, carrying the start of the body, and nothing is
  ///   written to `destination`, so an error page never takes the place of the file.
  /// - An existing file at `destination` is kept, and the call throws `CocoaError(.fileWriteFileExists)`,
  ///   unless `replacingExisting` is `true`. On Apple platforms the replacement is atomic.
  /// - The directory containing `destination` must exist.
  ///
  /// The downloaded temporary file is removed whenever the call throws.
  ///
  /// - Parameters:
  ///   - request: The request to download.
  ///   - destination: The file URL to move the download to.
  ///   - replacingExisting: Whether to replace a file already at `destination`. Defaults to `false`.
  ///   - delegate: Task-specific delegate. Defaults to `nil`.
  /// - Returns: The response, with ``HTTPClientResponse/responseFileURL`` set to `destination`.
  /// - Throws: Any error from ``HTTPTransportable/download(for:delegate:)``; ``HTTPStatusError`` for a status outside `2xx`;
  ///   `CocoaError(.fileWriteFileExists)` when a file exists and `replacingExisting` is `false`; or the
  ///   error from moving the file.
  func download(for request: some HTTPRequestConvertible, to destination: URL, replacingExisting: Bool = false,
                delegate: (any URLSessionTaskDelegate)? = nil) async throws -> HTTPClientResponse {
    let response = try await download(for: request, delegate: delegate)
    guard let downloaded = response.responseFileURL else {
      throw URLError(.cannotCreateFile)
    }
    let fileManager = FileManager.default
    do {
      if let error = response.error {
        throw error
      }
      try Self.move(downloaded, to: destination, replacingExisting: replacingExisting, fileManager: fileManager)
    } catch {
      try? fileManager.removeItem(at: downloaded)
      throw error
    }
    return HTTPClientResponse(request: response.request, requestBody: response.requestBody,
                              response: response.response, responseFileURL: destination)
  }
}

private extension HTTPTransportable {
  static func move(_ source: URL, to destination: URL, replacingExisting: Bool, fileManager: FileManager) throws {
    guard fileManager.fileExists(atPath: destination.path) else {
      try fileManager.moveItem(at: source, to: destination)
      return
    }
    guard replacingExisting else {
      throw CocoaError(.fileWriteFileExists, userInfo: [NSFilePathErrorKey: destination.path])
    }
    #if canImport(Darwin)
    _ = try fileManager.replaceItemAt(destination, withItemAt: source)
    #else
    try fileManager.removeItem(at: destination)
    try fileManager.moveItem(at: source, to: destination)
    #endif
  }
}
