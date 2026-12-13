//
//  SendableRequestTests.swift
//
//  Created by Waqar Malik on 12/12/26.
//

import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
@testable import HTTPRequestable
import Testing

private struct Item: Decodable, Equatable {
  let id: Int
}

private struct ItemRequest: HTTPRequestConfigurable {
  typealias ResultType = Item
  let environment = HTTPEnvironment(authority: "api.example.com")
  let id: Int
  var queryItems: [URLQueryItem] = []
  var headerFields: HTTPFields = [:]
  var path: String { "/items/\(id)" }
}

/// Compiles only when `value` is `Sendable`.
private func requireSendable(_ value: some Sendable) {}

struct SendableRequestTests {
  @Test("Requests and their transformers are Sendable")
  func requestsAreSendable() {
    requireSendable(ItemRequest(id: 1))
    requireSendable(APIRequest<Data>(HTTPEnvironment(authority: "api.example.com")))
    requireSendable(APIRequest<Item>(HTTPEnvironment(authority: "api.example.com"), path: "/items/1"))
    let transformer: Transformer<Data, Int> = { $0.count }
    requireSendable(transformer)
  }

  @Test("Requests built in one task can be decoded in others")
  func requestsCrossTasks() async throws {
    let requests = (1 ... 5).map { ItemRequest(id: $0) }
    let ids = try await withThrowingTaskGroup(of: Int.self) { group in
      for request in requests {
        group.addTask {
          let body = Data(#"{"id":\#(request.id)}"#.utf8)
          return try request.responseDataTransformer(body).id
        }
      }
      return try await group.reduce(into: []) { $0.append($1) }
    }
    #expect(ids.sorted() == [1, 2, 3, 4, 5])
  }

  @Test("A request can be handed to an actor")
  func requestsCrossIntoActors() async throws {
    actor Store {
      var paths: [String] = []
      func record(_ request: some HTTPRequestConfigurable) throws {
        paths.append(try request.url.path)
      }
    }
    let store = Store()
    try await store.record(ItemRequest(id: 7))
    #expect(await store.paths == ["/items/7"])
  }

  @Test("APIRequest decodes JSON for any Decodable result")
  func apiRequestDecodes() throws {
    let request = APIRequest<Item>(HTTPEnvironment(authority: "api.example.com"), path: "/items/3")
    #expect(try request.responseDataTransformer(Data(#"{"id":3}"#.utf8)) == Item(id: 3))
  }
}
