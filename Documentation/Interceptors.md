[HTTPRequestable](../README.md) › Request modifiers and interceptors

# Request modifiers and interceptors

## Request modifiers

Modifiers change every request a client sends, before it goes out. `HTTPRequestHeadersModifier` adds
header fields; `defaultHeaderModifier` adds `Accept-Encoding`, `Accept-Language` and `User-Agent`.
Restrict credentials to the hosts that need them with `allowedHosts`, as in the
[quick start](../README.md#quick-start). For anything else, conform to `HTTPRequestModifier`.

## Interceptors

Interceptors wrap each request and its response. They run after the request modifiers, in the order they
are listed: the first interceptor sees the request first and the response last. An interceptor can change
the request, return its own response, or retry by calling `next` again:

```swift
extension HTTPField.Name {
  static let xRequestID = #HTTPFieldName("X-Request-ID")
}

struct RequestIDInterceptor: HTTPInterceptor {
  func intercept(_ request: HTTPRequest, next: @escaping HTTPInterceptor.NextHandler,
                 delegate: (any URLSessionTaskDelegate)?) async throws -> HTTPClientResponse {
    var request = request
    request.headerFields[.xRequestID] = UUID().uuidString
    return try await next(request, delegate)
  }
}
```

- If an interceptor sends the request to a different origin, credential headers the request already
  carried, such as `Authorization`, are removed, and moving an `https` request to `http` fails.
- Interceptors do not run for `bytes(for:)`, which streams the response; request modifiers do.

### Logging without credentials

No logging interceptor is included. If you write one, log `request.redactedDescription`, the method and
URL without query values, path parameter values, user name, password or fragment, and
`response.redactedDescription`, the status before the same. Log header fields with
`redactedDescription()`, which hides the values of `HTTPField.Name.credentialNames` and of any field
whose name looks like a credential, such as `X-Auth-Token`, while keeping what helps debugging:
`Authorization: Bearer <redacted>`, cookie names, and the URLs in `Location`, `Content-Location`,
`Referer` and `Link` without their query values, so an OAuth `code` in a redirect isn't logged.
Interceptors run after request modifiers, so the request already carries the `Authorization` header a
modifier added:

```swift
struct LoggingInterceptor: HTTPInterceptor {
  func intercept(_ request: HTTPRequest, next: @escaping HTTPInterceptor.NextHandler,
                 delegate: (any URLSessionTaskDelegate)?) async throws -> HTTPClientResponse {
    print("→ \(request.redactedDescription)\n\(request.headerFields.redactedDescription())")
    let response = try await next(request, delegate)
    print("← \(response.redactedDescription)\n\(response.headerFields.redactedDescription())")
    return response
  }
}
```

The path is kept, so for endpoints with a secret in the path, such as `/reset/<token>`, log
`request.redactedDescription(includingPath: false)` instead. `URL` and `URLRequest` have the same
`redactedDescription` for code that logs from Foundation types. Pass `redactedDescription(redacting:)` a
larger set for other fields your API uses for secrets, and avoid logging request or response bodies.
