//
//  DownloadDestinationTests.swift
//
//  Created by Waqar Malik on 12/12/26.
//

import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
@testable import HTTPRequestable
import HTTPTypes
import MockURLProtocol
import Synchronization
import Testing

/// Records the downloaded file each response carried, so a test can check it was removed.
private final class FileRecorder: HTTPInterceptor {
  let files = Mutex<[URL]>([])

  func intercept(_ request: HTTPRequest, next: @escaping NextHandler,
                 delegate: (any URLSessionTaskDelegate)?) async throws -> HTTPClientResponse {
    let response = try await next(request, delegate)
    if let file = response.responseFileURL {
      files.withLock { $0.append(file) }
    }
    return response
  }
}

private final class DownloadClient: HTTPTransferable, Sendable {
  let environment = HTTPEnvironment(authority: "api.example.com")
  let session: URLSession
  let requestModifiers: [any HTTPRequestModifier] = []
  let interceptors: [any HTTPInterceptor]

  init(session: URLSession, interceptors: [any HTTPInterceptor]) {
    self.session = session
    self.interceptors = interceptors
  }
}

struct DownloadDestinationTests {
  private let session: URLSession = {
    let configuration = URLSessionConfiguration.ephemeral
    configuration.protocolClasses = [MockURLProtocol.self]
    return URLSession(configuration: configuration)
  }()

  /// A new, empty directory for one test.
  private func directory() throws -> URL {
    let url = FileManager.default.temporaryDirectory.appendingPathComponent("DownloadDestinationTests/\(UUID().uuidString)")
    try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
    return url
  }

  /// Stubs a unique URL with `body` and `status`, and returns the URL string.
  private func stub(_ body: String, status: Int = 200) async throws -> String {
    let url = try #require(URL(string: "https://api.example.com/files/\(UUID().uuidString)"))
    try await MockURLProtocol.setRequestHandler({ _ in
      (Data(body.utf8), HTTPURLResponse(url: url, statusCode: status, httpVersion: "HTTP/1.1", headerFields: nil)!)
    }, forIdentifier: url)
    return url.absoluteString
  }

  @Test("The download is moved to the destination")
  func movesToDestination() async throws {
    let folder = try directory()
    defer { try? FileManager.default.removeItem(at: folder) }
    let destination = folder.appendingPathComponent("report.txt")

    let response = try await session.download(for: try await stub("report"), to: destination)
    #expect(response.responseFileURL == destination)
    #expect(response.status == .ok)
    #expect(try String(contentsOf: destination, encoding: .utf8) == "report")
  }

  @Test("An existing file is kept unless replacing is asked for")
  func existingFile() async throws {
    let folder = try directory()
    defer { try? FileManager.default.removeItem(at: folder) }
    let destination = folder.appendingPathComponent("report.txt")
    try Data("old".utf8).write(to: destination)

    let error = await #expect(throws: CocoaError.self) {
      _ = try await session.download(for: try await stub("new"), to: destination)
    }
    #expect(error?.code == .fileWriteFileExists)
    #expect(error?.userInfo[NSFilePathErrorKey] as? String == destination.path)
    #expect(try String(contentsOf: destination, encoding: .utf8) == "old")

    _ = try await session.download(for: try await stub("new"), to: destination, replacingExisting: true)
    #expect(try String(contentsOf: destination, encoding: .utf8) == "new")
  }

  @Test("An error status throws with the body and writes nothing, and the temporary file is removed")
  func errorStatus() async throws {
    let folder = try directory()
    defer { try? FileManager.default.removeItem(at: folder) }
    let destination = folder.appendingPathComponent("report.txt")
    try Data("keep".utf8).write(to: destination)
    let recorder = FileRecorder()
    let client = DownloadClient(session: session, interceptors: [recorder])

    let error = await #expect(throws: HTTPStatusError.self) {
      _ = try await client.download(for: try await stub("missing", status: 404), to: destination, replacingExisting: true)
    }
    #expect(error?.status == .notFound)
    #expect(error?.data == Data("missing".utf8))
    #expect(try String(contentsOf: destination, encoding: .utf8) == "keep")
    let temporary = try #require(recorder.files.withLock { $0.first })
    #expect(!FileManager.default.fileExists(atPath: temporary.path))
  }

  @Test("A destination in a missing directory throws and leaves no temporary file")
  func missingDirectory() async throws {
    let folder = try directory()
    defer { try? FileManager.default.removeItem(at: folder) }
    let destination = folder.appendingPathComponent("missing/report.txt")
    let recorder = FileRecorder()
    let client = DownloadClient(session: session, interceptors: [recorder])

    await #expect(throws: (any Error).self) {
      _ = try await client.download(for: try await stub("report"), to: destination)
    }
    #expect(!FileManager.default.fileExists(atPath: destination.path))
    let temporary = try #require(recorder.files.withLock { $0.first })
    #expect(!FileManager.default.fileExists(atPath: temporary.path))
  }

  @Test("Clients download through their interceptors")
  func clientUsesInterceptors() async throws {
    let folder = try directory()
    defer { try? FileManager.default.removeItem(at: folder) }
    let destination = folder.appendingPathComponent("report.txt")
    let recorder = FileRecorder()
    let client = DownloadClient(session: session, interceptors: [recorder])

    let response = try await client.download(for: try await stub("report"), to: destination)
    #expect(response.responseFileURL == destination)
    #expect(recorder.files.withLock { $0.count } == 1)
    #expect(try String(contentsOf: destination, encoding: .utf8) == "report")
  }
}
