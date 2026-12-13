//
//  FileManager+Temp.swift
//
//  Created by Waqar Malik on 12/24/25.
//

import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

extension FileManager {
  func tempFile() throws -> URL {
    let directoryURL = try ownerOnlyTemporaryDirectory("multipart.form.data")
    removeStaleTempFiles(in: directoryURL)
    return directoryURL.appendingPathComponent(UUID().uuidString)
  }

  /// A new, empty, owner-only file for a download, in its own directory under the temporary directory.
  /// Unlike multipart bodies, downloads are not removed after a day: the caller owns the file.
  func downloadFile() throws -> URL {
    let fileURL = try ownerOnlyTemporaryDirectory("downloads").appendingPathComponent(UUID().uuidString)
    guard createFile(atPath: fileURL.path, contents: nil, attributes: [.posixPermissions: 0o600]) else {
      throw CocoaError(.fileWriteUnknown, userInfo: [NSFilePathErrorKey: fileURL.path])
    }
    return fileURL
  }

  /// `name` under this library's directory in the temporary directory, created owner-only so other
  /// users cannot read bodies written to disk.
  private func ownerOnlyTemporaryDirectory(_ name: String) throws -> URL {
    let directoryURL = temporaryDirectory.appendingPathComponent("com.waqarmalik.HTTPTransferable/\(name)")
    let attributes: [FileAttributeKey: Any] = [.posixPermissions: 0o700]
    try createDirectory(at: directoryURL, withIntermediateDirectories: true, attributes: attributes)
    try setAttributes(attributes, ofItemAtPath: directoryURL.path)
    return directoryURL
  }
}

extension FileManager {
  /// Removes files left behind by uploads that were interrupted, for example by a crash.
  private func removeStaleTempFiles(in directoryURL: URL, olderThan age: TimeInterval = 24 * 60 * 60) {
    let cutoff = Date(timeIntervalSinceNow: -age)
    guard let urls = try? contentsOfDirectory(at: directoryURL, includingPropertiesForKeys: [.contentModificationDateKey]) else {
      return
    }
    for url in urls {
      if let modified = try? url.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate, modified < cutoff {
        try? removeItem(at: url)
      }
    }
  }
}
