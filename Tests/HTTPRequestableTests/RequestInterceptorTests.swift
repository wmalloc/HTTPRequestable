//
//  RequestInterceptorTests.swift
//
//  Created by Waqar Malik on 9/24/24.
//

import Foundation
@testable import HTTPRequestable
import HTTPTypes
import MockURLProtocol
import Testing
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

struct RequestInterceptorTests {
  let hackerNews: HackerNews = {
    let configuration = URLSessionConfiguration.ephemeral
    configuration.protocolClasses = [MockURLProtocol.self]
    let session = URLSession(configuration: configuration)
    return HackerNews(session: session)
  }()

  @Test("A request modifier sets Content-Type on an HTTPRequest")
  func modifyHTTPRequest() async throws {
    let request = try StoryListRequest(hackerNews.environment, storyType: "topstories")
    var httpRequest = try request.httpRequest
    #expect(httpRequest.url?.absoluteString == "https://hacker-news.firebaseio.com/v0/topstories.json?print=pretty")
    #expect(httpRequest.method == .get)
    let modifier = AddContentTypeModifier()
    try await modifier.modify(&httpRequest, for: nil)
    #expect(httpRequest.headerFields[.contentType] == HTTPContentType.json.rawValue)
  }

  @Test("Request modifiers can be stored in an array of any HTTPRequestModifier")
  func storageTests() {
    var storage = [any HTTPRequestModifier]()
    #expect(storage.isEmpty)
    storage.append(AddContentTypeModifier())
    #expect(storage.count == 1)
    storage.remove(at: 0)
    #expect(storage.isEmpty)
    storage.append(AddContentTypeModifier())
    storage.append(AddContentTypeModifier())
    #expect(storage.count == 2)
    storage.append(AddContentTypeModifier())
    #expect(storage.count == 3)
  }

  final class AddContentTypeModifier: HTTPRequestModifier {
    func modify(_ request: inout HTTPRequest, for session: URLSession?) async throws {
      request.headerFields.append(HTTPField(name: .contentType, value: "application/json"))
    }
  }
}
