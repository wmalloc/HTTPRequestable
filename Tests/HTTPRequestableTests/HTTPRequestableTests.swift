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
    #expect(userAgent.value == UserAgent.value)
  }

  @Test("The User-Agent names the operating system")
  func osName() {
    #if os(macOS)
    #expect(UserAgent.osName == "macOS")
    #elseif os(Android)
    #expect(UserAgent.osName == "Android")
    #elseif os(Linux)
    #expect(UserAgent.osName == "Linux")
    #endif
    #expect(UserAgent.value.contains(UserAgent.osName))
  }

  @Test("The User-Agent gives the OS version as major.minor.patch, without build text")
  func osVersion() {
    let version = ProcessInfo.processInfo.operatingSystemVersion
    let expected = "\(UserAgent.osName) \(version.majorVersion).\(version.minorVersion).\(version.patchVersion)"
    #expect(UserAgent.value.contains(expected))
    // The long form operatingSystemVersionString gave was "macOS Version 15.2 (Build 24C101)".
    #expect(!UserAgent.value.contains("\(UserAgent.osName) Version"))
    #expect(!UserAgent.value.contains("(Build "))
  }
}
