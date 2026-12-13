[HTTPRequestable](../README.md) › Responses and errors

# Responses and errors

`object(for:)` throws `HTTPStatusError` for any status outside `2xx`, so an error page is never decoded
as a result. The error carries the `response`, so its `status` and header fields such as `Retry-After`,
and up to 64 KiB of the body as `data` (set a request's `maxErrorBodySize` to keep more or less);
`decode(_:)` decodes that body. Error pages aren't always JSON: check `contentType` first, and read an
HTML or plain-text body with `text`, which follows the `charset` and falls back to UTF-8. `isClientError`,
`isServerError` and `isRetryable(under:)` sort statuses without spelling out ranges. The body is never
part of the error's description, so logging the error doesn't log it. A `Void` result accepts an empty
body, such as a `204 No Content`:

```swift
do {
  let article = try await client.object(for: ArticleRequest(environment: client.environment, id: 42))
  print(article.title)
} catch let error as HTTPStatusError where error.status == .notFound {
  print("No such article: \(String(decoding: error.data, as: UTF8.self))")
}
```

To turn an API's error body into an error of your own, implement `validateResponse(_:)`:

```swift
struct APIError: Error, Decodable {
  let message: String
}

@Endpoint(path: "/v1/me")
struct ProfileRequest: HTTPRequestConfigurable {
  typealias ResultType = Article
  let environment: HTTPEnvironment

  func validateResponse(_ response: HTTPClientResponse) throws {
    guard let error = response.error(maxBodySize: maxErrorBodySize) else {
      return
    }
    if let apiError = try? error.decode(APIError.self) {
      throw apiError
    }
    throw error
  }
}
```

For the raw response, without validation or decoding, use `performRequest(_:)`. It returns an
`HTTPClientResponse` with the `request` that was sent, the `response` (status and headers) and the
`responseData`.
