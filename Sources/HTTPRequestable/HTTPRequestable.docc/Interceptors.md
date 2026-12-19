# Request modifiers and interceptors

## Request modifiers

Modifiers change every request a client sends, before it goes out. ``HTTPRequestHeadersModifier`` adds
header fields; `defaultHeaderModifier` adds `Accept-Encoding`, `Accept-Language` and `User-Agent`.
Restrict credentials to the hosts that need them with `allowedHosts`, as in the
[quick start](https://github.com/wmalloc/HTTPRequestable#quick-start). For anything else, conform to ``HTTPRequestModifier``.

Modifiers run once for each request, however often it is retried, so add values that must stay the same
across attempts, such as an idempotency key (see <doc:Retries>), here. `allowedHosts` is checked against the host the request
has when the modifier runs, after any change an earlier modifier made.

If a modifier sends the request to a different origin, credential headers the request already carried are
removed, so change the host before adding credentials for it. Moving an `https` request to `http` fails.

## Interceptors

Interceptors wrap each request and its response. They run after the request modifiers, in the order they
are listed: the first interceptor sees the request first and the response last. An interceptor can change
the request, return its own response, or retry by calling `next` again:

```swift
extension HTTPField.Name {
  static let xRequestID = #HTTPFieldName("X-Request-ID")
}

struct RequestIDInterceptor: HTTPInterceptor {
  func intercept(_ request: HTTPRequest, body: HTTPClientResponse.Body, next: @escaping HTTPInterceptor.NextHandler,
                 delegate: (any URLSessionTaskDelegate)?) async throws -> HTTPClientResponse {
    var request = request
    request.headerFields[.xRequestID] = UUID().uuidString
    return try await next(request, delegate)
  }
}
```

- If an interceptor sends the request to a different origin, credential headers the request already
  carried, such as `Authorization`, are removed, and moving an `https` request to `http` fails.
- With a `retryPolicy`, every attempt goes through all the interceptors again, so a signature or DPoP proof
  is made fresh each time, and a logging interceptor logs every attempt. Errors an interceptor throws and
  responses it returns can be retried too.
- `body` is the body that will be sent, for example to sign it. It is read-only, and `.file` for a file
  upload.
- Interceptors do not run for `bytes(for:)`, which streams the response; request modifiers do.

### Refreshing credentials

``HTTPAuthenticationInterceptor`` adds credentials to requests for your API and refreshes them when the
server rejects them. Give it an ``HTTPCredentialProvider``, which returns the fields to send and updates
them after a rejection. A bearer token is one field:

```swift
actor SessionCredentials: HTTPCredentialProvider {
  func headerFields(for request: HTTPRequest) async throws -> HTTPFields {
    [.authorization: "Bearer \(try keychain.accessToken())"]   // throw when signed out
  }

  func refresh(after response: HTTPClientResponse) async throws {
    let tokens = try await authClient.object(for: RefreshRequest(refreshToken: keychain.refreshToken()))
    try keychain.store(tokens)
  }
}

let interceptors: [any HTTPInterceptor] = [
  HTTPAuthenticationInterceptor(credentialProvider: SessionCredentials(), allowedHosts: ["api.example.com"])
]
```

Return several fields when your server needs them, such as a `Cookie` alongside `Authorization`. Each field
replaces any field of the same name on the request. `headerFields(for:)` is called before every attempt, retries included,
so a per-request value is made fresh each time. A DPoP proof (RFC 9449), for example, covers the request's
method and URL, and `refresh(after:)` can store the nonce from a `use_dpop_nonce` challenge instead of
fetching a new token:

```swift
actor DPoPCredentials: HTTPCredentialProvider {
  private var nonce: String?

  func headerFields(for request: HTTPRequest) async throws -> HTTPFields {
    let token = try keychain.accessToken()
    let proof = try signer.proof(method: request.method, url: request.url, accessToken: token, nonce: nonce)
    return [.authorization: "DPoP \(token)", .dpop: proof]
  }

  func refresh(after response: HTTPClientResponse) async throws {
    if let nonce = response.headerFields[HTTPField.Name("DPoP-Nonce")!],
       response.headerFields[.wwwAuthenticate]?.contains("use_dpop_nonce") == true {
      self.nonce = nonce                                  // retry with the server's nonce
    } else {
      try await refreshAccessToken()                      // the token itself expired
    }
  }
}
```

- Credentials are sent only to `allowedHosts`, over `https` or over plain `http` to a loopback address.
  There is no default for `allowedHosts`, so they never reach a host you didn't list.
- On a `401`, the provider refreshes and the request is sent once more with new fields. A second `401` is
  returned as it is, so rejected credentials never loop; `refreshStatuses` changes which statuses refresh.
- Requests rejected at the same time share one refresh, and `refresh(after:)` never runs twice at once.
- When the refresh throws, for example because the user must sign in again, every waiting request fails
  with that error.
- `Cookie` and `DPoP` are credential fields, so `redactedDescription()` hides them in logs and a redirect
  to another origin removes them.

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
  func intercept(_ request: HTTPRequest, body: HTTPClientResponse.Body, next: @escaping HTTPInterceptor.NextHandler,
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
