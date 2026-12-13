[HTTPRequestable](../README.md) › Testing with MockURLProtocol

# Testing with MockURLProtocol

`MockURLProtocol` answers requests from handlers you register, so tests never reach the network. Give
the client a session that uses it, and register a handler for each request. Link the `MockURLProtocol`
product to test targets only, never to an app:

```swift
import HTTPRequestable
import MockURLProtocol
import Testing

@Test func loadsArticles() async throws {
  let configuration = URLSessionConfiguration.ephemeral
  configuration.protocolClasses = [MockURLProtocol.self]
  let client = APIClient(session: URLSession(configuration: configuration), token: "test")

  try await MockURLProtocol.setRequestHandler({ request in
    let response = HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil,
                                   headerFields: ["Content-Type": "application/json"])!
    return (Data(#"[{"id": 1, "title": "Hello"}]"#.utf8), response)
  }, forRequest: ArticlesRequest(environment: client.environment))

  let articles = try await client.articles()
  #expect(articles.map(\.title) == ["Hello"])
}
```

- A handler is matched by the request's URL, and answers one request.
- When several tests use the same URL, give each request its own identifier with
  `byAddingMockIdentifierHeader()`, which sets an `X-Mock-Identifier` header the handler is keyed by.
- `setRequestHandler(_:forIdentifier:)` registers a handler for a URL or identifier directly.
