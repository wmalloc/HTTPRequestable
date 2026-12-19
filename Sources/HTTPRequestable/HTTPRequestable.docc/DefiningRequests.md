# Defining requests

A request conforms to ``HTTPRequestConfigurable``. It declares its `ResultType` and `environment`, and
`queryItems` and `headerFields`, which `@Endpoint` adds for you; everything else has a default:

| Member | Default | Purpose |
|---|---|---|
| `environment: HTTPEnvironment` | — | Scheme, host, port and base path, such as `HTTPEnvironment(authority: "api.example.com", path: "/v2")` |
| `method: HTTPMethod` | `.get` | The HTTP method |
| `path: String` | `""` | Path appended to the environment's path |
| `pathComponents: [String]` | `path` split on `/` | Path segments, each percent-encoded on its own |
| `queryItems: [URLQueryItem]` | Added by `@Endpoint` | Query items, appended to any query in the environment |
| `headerFields: HTTPFields` | Added by `@Endpoint` | Header fields for this request |
| `httpBody: Data?` | `nil` | The request body |
| `idempotencyKey: String?` | `nil` | The `Idempotency-Key` to send; see <doc:Retries> |
| `responseDataTransformer` | For `Void`, `Data`, `String` and `Decodable` | Turns the response body into `ResultType` |
| `validateResponse(_:)` | Accepts `2xx` only | Checks the response before it is decoded |

`@Endpoint` adds `headerFields` and `queryItems`, plus `method` and `path` when you pass them:

```swift
@Endpoint(.get, path: "/v1/articles", headerFields: [.accept: "application/json"], queryItems: ["limit": "20"])
struct LatestArticlesRequest: HTTPRequestConfigurable {
  typealias ResultType = [Article]
  let environment: HTTPEnvironment
}
```

expands to

```swift
struct LatestArticlesRequest: HTTPRequestConfigurable {
  typealias ResultType = [Article]
  let environment: HTTPEnvironment

  var headerFields: HTTPFields = [.accept: "application/json"]
  var method: HTTPMethod { .get }
  var path: String { "/v1/articles" }
  var queryItems: [URLQueryItem] = [URLQueryItem(name: "limit", value: "20")]
}
```

## Paths built from values

When a path segment comes from a value, use `pathComponents`. Each segment is percent-encoded on its own,
so a value such as `"a/b"` is sent as `a%2Fb` and cannot add segments, and a segment of `.` or `..`
throws instead of reaching a different path:

```swift
@Endpoint
struct ArticleRequest: HTTPRequestConfigurable {
  typealias ResultType = Article
  let environment: HTTPEnvironment
  let id: Int

  var pathComponents: [String] { ["v1", "articles", String(id)] }
}
```

## Request bodies

Encode the body when the request is created, so encoding errors are thrown instead of lost:

```swift
struct Draft: Encodable, Sendable {
  let title: String
}

@Endpoint(.post, path: "/v1/articles", headerFields: [.contentType: "application/json"])
struct CreateArticleRequest: HTTPRequestConfigurable {
  typealias ResultType = Article
  let environment: HTTPEnvironment
  let httpBody: Data?

  init(environment: HTTPEnvironment, draft: Draft) throws {
    self.environment = environment
    self.httpBody = try JSONEncoder().encode(draft)
  }
}
```
