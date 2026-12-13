//
//  DownloadLimitTests.swift
//
//  Created by Waqar Malik on 12/12/26.
//

#if canImport(ObjectiveC) && canImport(Security) && canImport(CryptoKit)
import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
@testable import HTTPRequestable
import HTTPTypes
import MockURLProtocol
import Testing

/// Serialized because the tests compare the contents of the shared download directory.
@Suite(.serialized)
struct DownloadLimitTests {
  private let session: URLSession = {
    let configuration = URLSessionConfiguration.ephemeral
    configuration.protocolClasses = [MockURLProtocol.self]
    return URLSession(configuration: configuration)
  }()

  private var downloadDirectory: URL {
    FileManager.default.temporaryDirectory.appendingPathComponent("com.waqarmalik.HTTPTransferable/downloads")
  }

  private func downloadedFiles() -> Set<String> {
    Set((try? FileManager.default.contentsOfDirectory(atPath: downloadDirectory.path)) ?? [])
  }

  /// Stubs a unique URL with `body`, declaring its length unless `declaresLength` is `false`.
  private func stub(_ body: Data, declaresLength: Bool = true) async throws -> String {
    let url = try #require(URL(string: "https://api.example.com/files/\(UUID().uuidString)"))
    let headers = declaresLength ? ["Content-Length": "\(body.count)"] : [:]
    try await MockURLProtocol.setRequestHandler({ _ in
      (body, HTTPURLResponse(url: url, statusCode: 200, httpVersion: "HTTP/1.1", headerFields: headers)!)
    }, forIdentifier: url)
    return url.absoluteString
  }

  @Test("A download within the limit is written to an owner-only file", arguments: [0, 1, 70_000, 200_000])
  func withinLimit(size: Int) async throws {
    let body = Data((0 ..< size).map { UInt8($0 % 251) })
    let url = try await stub(body)
    let response = try await session.download(for: url, delegate: HTTPSecurityDelegate(maxDownloadSize: 200_000))

    let file = try #require(response.responseFileURL)
    defer { try? FileManager.default.removeItem(at: file) }
    #expect(try Data(contentsOf: file) == body)
    #expect(file.deletingLastPathComponent().standardizedFileURL == downloadDirectory.standardizedFileURL)
    let permissions = try FileManager.default.attributesOfItem(atPath: file.path)[.posixPermissions] as? Int
    #expect(permissions == 0o600)
    #expect(response.status == .ok)
  }

  @Test("A download over the limit fails and leaves no file", arguments: [true, false])
  func overLimit(declaresLength: Bool) async throws {
    let before = downloadedFiles()
    let url = try await stub(Data(repeating: 7, count: 100_001), declaresLength: declaresLength)
    await #expect(throws: URLError(.dataLengthExceedsMaximum)) {
      _ = try await session.download(for: url, delegate: HTTPSecurityDelegate(maxDownloadSize: 100_000))
    }
    #expect(downloadedFiles() == before)
  }

  @Test("A download exactly at the limit succeeds")
  func atLimit() async throws {
    let url = try await stub(Data(repeating: 7, count: 100_000), declaresLength: false)
    let response = try await session.download(for: url, delegate: HTTPSecurityDelegate(maxDownloadSize: 100_000))
    let file = try #require(response.responseFileURL)
    defer { try? FileManager.default.removeItem(at: file) }
    #expect(try Data(contentsOf: file).count == 100_000)
  }

  @Test("Without a limit, downloads use a URLSession download task as before")
  func noLimit() async throws {
    let body = Data(repeating: 3, count: 50_000)
    let url = try await stub(body)
    let response = try await session.download(for: url, delegate: HTTPSecurityDelegate())
    let file = try #require(response.responseFileURL)
    defer { try? FileManager.default.removeItem(at: file) }
    #expect(try Data(contentsOf: file) == body)
    #expect(file.deletingLastPathComponent().standardizedFileURL != downloadDirectory.standardizedFileURL)
  }

  @Test("maxResponseSize does not limit downloads, and maxDownloadSize does not limit responses")
  func limitsAreSeparate() async throws {
    let body = Data(repeating: 1, count: 10_000)
    let downloadURL = try await stub(body)
    let download = try await session.download(for: downloadURL, delegate: HTTPSecurityDelegate(maxResponseSize: 10))
    if let file = download.responseFileURL {
      try? FileManager.default.removeItem(at: file)
    }

    let dataURL = try await stub(body)
    let request = try dataURL.httpRequest
    let response = try await session.performRequest(request, delegate: HTTPSecurityDelegate(maxDownloadSize: 10))
    #expect(response.responseData == body)
  }

  @Test("download(for:to:) applies the download limit and writes nothing")
  func destinationOverLimit() async throws {
    let before = downloadedFiles()
    let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: folder) }
    let destination = folder.appendingPathComponent("big.bin")

    let url = try await stub(Data(repeating: 7, count: 2_000))
    await #expect(throws: URLError(.dataLengthExceedsMaximum)) {
      _ = try await session.download(for: url, to: destination, delegate: HTTPSecurityDelegate(maxDownloadSize: 1_000))
    }
    #expect(!FileManager.default.fileExists(atPath: destination.path))
    #expect(downloadedFiles() == before)

    let small = try await stub(Data(repeating: 7, count: 500))
    let response = try await session.download(for: small, to: destination, delegate: HTTPSecurityDelegate(maxDownloadSize: 1_000))
    #expect(response.responseFileURL == destination)
    #expect(try Data(contentsOf: destination).count == 500)
    #expect(downloadedFiles() == before)
  }

  @Test("Negative limits are treated as zero, and an interceptor's delegate keeps the smaller limit")
  func limitPlumbing() {
    #expect(HTTPSecurityDelegate(maxDownloadSize: -5).maxDownloadSize == 0)
    let caller = HTTPSecurityDelegate(maxDownloadSize: 1_000)
    let looser = HTTPSecurityDelegate(maxDownloadSize: 5_000)
    let tighter = HTTPSecurityDelegate(maxDownloadSize: 500)
    #expect((URLSession.chainedTaskDelegate(looser, caller: caller) as? HTTPSecurityDelegate)?.maxDownloadSize == 1_000)
    #expect((URLSession.chainedTaskDelegate(tighter, caller: caller) as? HTTPSecurityDelegate)?.maxDownloadSize == 500)
  }
}
#endif
