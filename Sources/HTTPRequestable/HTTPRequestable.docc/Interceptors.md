# Request modifiers and interceptors

## Request modifiers

Modifiers change every request a client sends, before it goes out. ``HTTPRequestHeadersModifier`` adds
header fields; `defaultHeaderModifier` adds `Accept-Encoding`, `Accept-Language` and `User-Agent`.
Restrict credentials to the hosts that need them with `allowedHosts`, as in the
[quick start](https://github.com/wmalloc/HTTPRequestable#quick-start). For anything else, conform to ``HTTPRequestModifier``.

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

### Refreshing tokens

``HTTPAuthenticationInterceptor`` adds an access token to requests for your API and refreshes it when the
server rejects it. Give it an ``HTTPTokenProvider`` that reads the current token and fetches a new one:

```swift
actor SessionTokens: HTTPTokenProvider {
  func currentToken() async throws -> String {
    try keychain.accessToken()                       // throw when signed out
  }

  func refreshToken() async throws -> String {
    let tokens = try await authClient.object(for: RefreshRequest(refreshToken: keychain.refreshToken()))
    try keychain.store(tokens)
    return tokens.accessToken
  }
}

let interceptors: [any HTTPInterceptor] = [
  HTTPAuthenticationInterceptor(tokenProvider: SessionTokens(), allowedHosts: ["api.example.com"])
]
```

- The token is sent as `Authorization: Bearer <token>` only to `allowedHosts`, over `https` or over plain
  `http` to a loopback address. There is no default for `allowedHosts`, so the token never reaches a host
  you didn't list. `headerField` and `fieldValue` change how it is sent, for example as a raw `X-API-Key`.
- On a `401`, the token is refreshed and the request sent once more with the new one. A second `401` is
  returned as it is, so a rejected token never loops; `refreshStatuses` changes which statuses refresh.
- Requests rejected at the same time share one refresh, and `refreshToken()` never runs twice at once.
- When the refresh throws, for example because the user must sign in again, every waiting request fails
  with that error, and the next request asks for `currentToken()` again.

Put it first in `interceptors`, so a retried request also goes through the interceptors after it.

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
