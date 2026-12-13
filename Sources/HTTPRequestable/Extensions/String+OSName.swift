//
//  String+OSName.swift
//
//  Created by Waqar Malik on 4/28/23.
//

import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

extension String {
  /// The operating system's name for the User-Agent, such as `iOS`, `macOS(Catalyst)` or `Linux`, with
  /// `(Simulator)` added on any simulator.
  static var url_osName: String {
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
}
