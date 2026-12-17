//
//  DownloadDestinationTests.swift
//
//  Created by Waqar Malik on 12/12/26.
//

import Foundation
@testable import HTTPRequestable
import HTTPTypes
import MockURLProtocol
import Synchronization
import Testing
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

/// Stands in for the network: writes `body` to a new temporary file and answers with it and `status`,
/// without calling the next handler. It records each file, so a test can check it was moved or removed.
///
/// It lets `download(for:to:)` be tested on every platform. On Linux and Android, Foundation's download
/// task does not support a custom `URLProtocol` such as `MockURLProtocol`, so those tests are Apple-only.
private final class StubDownloadInterceptor: HTTPInterceptor {
  let body: Data
  let status: HTTPResponse.Status
  let files = Mutex<[URL]>([])

  init(_ body: String, status: HTTPResponse.Status = .ok) {
    self.body = Data(body.utf8)
    self.status = status
  }

  func intercept(_ request: HTTPRequest, body: HTTPClientResponse.Body, next: @escaping NextHandler,
                 delegate: (any URLSessionTaskDelegate)?) async throws -> HTTPClientResponse {
    let file = FileManager.default.temporaryDirectory.appendingPathComponent("StubDownload-\(UUID().uuidString)")
    try self.body.write(to: file)
    files.withLock { $0.append(file) }
    return HTTPClientResponse(request: request, response: HTTPResponse(status: status), responseFileURL: file)
  }

  var downloadedFile: URL? {
    files.withLock { $0.first }
  }
}

private final class DownloadClient: HTTPTransferable, Sendable {
  let environment = HTTPEnvironment(authority: "api.example.com")
  let session: URLSession
  let requestModifiers: [any HTTPRequestModifier] = []
  let interceptors: [any HTTPInterceptor]

  init(session: URLSession = URLSession(configuration: .ephemeral), interceptors: [any HTTPInterceptor]) {
    self.session = session
    self.interceptors = interceptors
  }
}

struct DownloadDestinationTests {
  /// A new, empty directory for one test.
  private func directory() throws -> URL {
    let url = FileManager.default.temporaryDirectory.appendingPathComponent("DownloadDestinationTests/\(UUID().uuidString)")
    try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
    return url
  }

  private let request = "https://api.example.com/files/report"

  @Test("The download is moved to the destination")
  func movesToDestination() async throws {
    let folder = try directory()
    defer { try? FileManager.default.removeItem(at: folder) }
    let destination = folder.appendingPathComponent("report.txt")
    let stub = StubDownloadInterceptor("report")

    let response = try await DownloadClient(interceptors: [stub]).download(for: request, to: destination)
    #expect(response.responseFileURL == destination)
    #expect(response.status == .ok)
    #expect(try String(contentsOf: destination, encoding: .utf8) == "report")
    let temporary = try #require(stub.downloadedFile)
    #expect(!FileManager.default.fileExists(atPath: temporary.path))
  }

  @Test("An existing file is kept unless replacing is asked for")
  func existingFile() async throws {
    let folder = try directory()
    defer { try? FileManager.default.removeItem(at: folder) }
    let destination = folder.appendingPathComponent("report.txt")
    try Data("old".utf8).write(to: destination)

    let kept = StubDownloadInterceptor("new")
    let error = await #expect(throws: CocoaError.self) {
      _ = try await DownloadClient(interceptors: [kept]).download(for: request, to: destination)
    }
    #expect(error?.code == .fileWriteFileExists)
    #expect(error?.userInfo[NSFilePathErrorKey] as? String == destination.path)
    #expect(try String(contentsOf: destination, encoding: .utf8) == "old")
    let temporary = try #require(kept.downloadedFile)
    #expect(!FileManager.default.fileExists(atPath: temporary.path))

    let replaced = StubDownloadInterceptor("new")
    _ = try await DownloadClient(interceptors: [replaced]).download(for: request, to: destination, replacingExisting: true)
    #expect(try String(contentsOf: destination, encoding: .utf8) == "new")
  }

  @Test("An error status throws with the body and writes nothing, and the temporary file is removed")
  func errorStatus() async throws {
    let folder = try directory()
    defer { try? FileManager.default.removeItem(at: folder) }
    let destination = folder.appendingPathComponent("report.txt")
    try Data("keep".utf8).write(to: destination)
    let stub = StubDownloadInterceptor("missing", status: .notFound)

    let error = await #expect(throws: HTTPStatusError.self) {
      _ = try await DownloadClient(interceptors: [stub]).download(for: request, to: destination, replacingExisting: true)
    }
    #expect(error?.status == .notFound)
    #expect(error?.data == Data("missing".utf8))
    #expect(try String(contentsOf: destination, encoding: .utf8) == "keep")
    let temporary = try #require(stub.downloadedFile)
    #expect(!FileManager.default.fileExists(atPath: temporary.path))
  }

  @Test("A destination in a missing directory throws and leaves no temporary file")
  func missingDirectory() async throws {
    let folder = try directory()
    defer { try? FileManager.default.removeItem(at: folder) }
    let destination = folder.appendingPathComponent("missing/report.txt")
    let stub = StubDownloadInterceptor("report")

    await #expect(throws: (any Error).self) {
      _ = try await DownloadClient(interceptors: [stub]).download(for: request, to: destination)
    }
    #expect(!FileManager.default.fileExists(atPath: destination.path))
    let temporary = try #require(stub.downloadedFile)
    #expect(!FileManager.default.fileExists(atPath: temporary.path))
  }

  // Foundation on Linux and Android cannot run a download task through a custom URLProtocol, so the
  // tests that download through a real URLSession and MockURLProtocol run on Apple platforms only.
  #if canImport(Darwin)
  private let session: URLSession = {
    let configuration = URLSessionConfiguration.ephemeral
    configuration.protocolClasses = [MockURLProtocol.self]
    return URLSession(configuration: configuration)
  }()

  /// Stubs a unique URL with `body` and `status`, and returns the URL string.
  private func stub(_ body: String, status: Int = 200) async throws -> String {
    let url = try #require(URL(string: "https://api.example.com/files/\(UUID().uuidString)"))
    try await MockURLProtocol.setRequestHandler({ _ in
      (Data(body.utf8), HTTPURLResponse(url: url, statusCode: status, httpVersion: "HTTP/1.1", headerFields: nil)!)
    }, forIdentifier: url)
    return url.absoluteString
  }

  @Test("URLSession downloads straight to the destination")
  func urlSessionDownload() async throws {
    let folder = try directory()
    defer { try? FileManager.default.removeItem(at: folder) }
    let destination = folder.appendingPathComponent("report.txt")

    let response = try await session.download(for: stub("report"), to: destination)
    #expect(response.responseFileURL == destination)
    #expect(try String(contentsOf: destination, encoding: .utf8) == "report")
  }

  @Test("URLSession downloads keep an existing file and write nothing for an error status")
  func urlSessionKeepsFiles() async throws {
    let folder = try directory()
    defer { try? FileManager.default.removeItem(at: folder) }
    let destination = folder.appendingPathComponent("report.txt")
    try Data("old".utf8).write(to: destination)

    await #expect(throws: CocoaError.self) {
      _ = try await session.download(for: stub("new"), to: destination)
    }
    await #expect(throws: HTTPStatusError.self) {
      _ = try await session.download(for: stub("missing", status: 404), to: destination, replacingExisting: true)
    }
    #expect(try String(contentsOf: destination, encoding: .utf8) == "old")
  }
  #endif
}
