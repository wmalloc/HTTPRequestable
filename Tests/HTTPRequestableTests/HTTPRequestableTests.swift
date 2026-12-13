//
//  HTTPRequestableTests.swift
//
//  Created by Waqar Malik on 1/29/23.
//

import Foundation
@testable import HTTPRequestable
import HTTPTypes
import Testing

struct HTTPRequestableTests {
  @Test("The default User-Agent names HTTPRequestable")
  func defaultHeaders() {
    let userAgent = HTTPField.defaultUserAgent
    #expect(userAgent.name == HTTPField.Name.userAgent)
    #expect(userAgent.value.hasSuffix("HTTPRequestable"))
    #expect(userAgent.value == String.url_userAgent)
  }

  @Test("The User-Agent names the operating system")
  func osName() {
    #if os(macOS)
    #expect(String.url_osName == "macOS")
    #elseif os(Android)
    #expect(String.url_osName == "Android")
    #elseif os(Linux)
    #expect(String.url_osName == "Linux")
    #endif
    #expect(String.url_userAgent.contains(String.url_osName))
  }

  @Test("The User-Agent gives the OS version as major.minor.patch, without build text")
  func osVersion() {
    let version = ProcessInfo.processInfo.operatingSystemVersion
    let expected = "\(String.url_osName) \(version.majorVersion).\(version.minorVersion).\(version.patchVersion)"
    #expect(String.url_userAgent.contains(expected))
    // The long form operatingSystemVersionString gave was "macOS Version 15.2 (Build 24C101)".
    #expect(!String.url_userAgent.contains("\(String.url_osName) Version"))
    #expect(!String.url_userAgent.contains("(Build "))
  }
}
