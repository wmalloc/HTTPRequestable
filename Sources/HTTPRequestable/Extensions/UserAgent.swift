//
//  UserAgent.swift
//
//  Created by Waqar Malik on 4/28/23.
//

import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

/// Builds the default `User-Agent` value; see `HTTPField.defaultUserAgent`.
enum UserAgent {
  /// The default `User-Agent`, such as
  /// `MyApp/1.2 (com.example.myapp; build:42; iOS 18.2.0) HTTPRequestable`.
  static var value: String {
    let info = Bundle.main.infoDictionary
    let appName = info?["CFBundleExecutable"] as? String ?? appNameFromArguments ?? "Unknown App"
    let bundle = Bundle.main.bundleIdentifier ?? "Unknown-Bundle"
    let appVersion = info?["CFBundleShortVersionString"] as? String ?? "Unknown-AppVersion"
    let appBuild = info?["CFBundleVersion"] as? String ?? "Unknown-Build"
    let os = osName + " " + versionString(ProcessInfo.processInfo.operatingSystemVersion)
    return "\(appName)/\(appVersion) (\(bundle); build:\(appBuild); \(os)) HTTPRequestable"
  }

  /// The operating system's name, such as `iOS`, `macOS(Catalyst)` or `Linux`, with `(Simulator)` added on
  /// any simulator.
  static var osName: String {
    let name: String
    #if targetEnvironment(macCatalyst)
    name = "macOS(Catalyst)"
    #elseif os(iOS)
    name = "iOS"
    #elseif os(watchOS)
    name = "watchOS"
    #elseif os(tvOS)
    name = "tvOS"
    #elseif os(visionOS)
    name = "visionOS"
    #elseif os(macOS)
    name = "macOS"
    #elseif os(Android)
    name = "Android"
    #elseif os(Linux)
    name = "Linux"
    #elseif os(Windows)
    name = "Windows"
    #else
    name = "Unknown"
    #endif
    #if targetEnvironment(simulator)
    return name + "(Simulator)"
    #else
    return name
    #endif
  }

  /// `version` as `major.minor.patch`.
  static func versionString(_ version: OperatingSystemVersion) -> String {
    "\(version.majorVersion).\(version.minorVersion).\(version.patchVersion)"
  }

  /// The executable's name, from the process's first argument, for processes without a bundle.
  private static var appNameFromArguments: String? {
    ProcessInfo.processInfo.arguments.first?.split(separator: "/").last.map(String.init)
  }
}
