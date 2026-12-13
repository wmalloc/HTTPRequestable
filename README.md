![](https://img.shields.io/github/v/tag/wmalloc/HTTPRequestable?label=Version&sort=semver)
[![CI](https://github.com/wmalloc/HTTPRequestable/actions/workflows/ci.yml/badge.svg?branch=main)](https://github.com/wmalloc/HTTPRequestable/actions/workflows/ci.yml)
[![Swift](https://img.shields.io/badge/Swift-6.3-orange?style=flat-square)](https://swift.org)
[![Platforms](https://img.shields.io/badge/Platforms-macOS%20%7C%20iOS%20%7C%20tvOS%20%7C%20watchOS%20%7C%20visionOS%20%7C%20Linux%20%7C%20Android-yellowgreen?style=flat-square)](#platforms)
[![Swift Package Manager](https://img.shields.io/badge/Swift_Package_Manager-compatible-orange?style=flat-square)](https://swift.org/package-manager)
![License](https://img.shields.io/badge/License-MIT-blue.svg?style=flat)

# HTTPRequestable

A lightweight, type-safe HTTP client for [Swift](https://swift.org), built on `URLSession`,
[Structured Concurrency](https://developer.apple.com/documentation/swift/concurrency) and Apple's
[HTTPTypes](https://github.com/apple/swift-http-types).

You describe each endpoint as a small value type, and the library builds the URL, sends the request,
checks the response and decodes the result. It is secure by default: it strips credentials on
cross-origin redirects, refuses `https` to `http` downgrades, encodes paths and query values so they
cannot change the request, and optionally pins server keys and limits response sizes.

- [Requirements](#requirements)
- [Installation](#installation)
- [Quick start](#quick-start)
- [Defining requests](#defining-requests)
- [Responses and errors](#responses-and-errors)
- [Request modifiers](#request-modifiers)
- [Interceptors](#interceptors)
  - [Logging without credentials](#logging-without-credentials)
- [Retries](#retries)
- [Security](#security)
- [Uploads](#uploads)
- [Content types](#content-types)
- [Macros](#macros)
- [Testing with MockURLProtocol](#testing-with-mockurlprotocol)
- [Platforms](#platforms)
- [Upgrading to 2.0.0](#upgrading-to-200)
- [Upgrading to 1.1.0](#upgrading-to-110)
- [Upgrading to 1.0.0](#upgrading-to-100)

## Requirements

- Swift 6.3 or later
- iOS 18, tvOS 18, macOS 15, watchOS 11, Mac Catalyst 18, visionOS 2, Linux or Android (see [Platforms](#platforms))

## Installation

Add the package to the `dependencies` of your `Package.swift`, and the `HTTPRequestable` product to your
target:

```swift
dependencies: [
  .package(url: "https://github.com/wmalloc/HTTPRequestable.git", from: "2.0.0")
],
targets: [
  .target(name: "MyApp", dependencies: [.product(name: "HTTPRequestable", package: "HTTPRequestable")]),
  .testTarget(name: "MyAppTests", dependencies: ["MyApp", .product(name: "MockURLProtocol", package: "HTTPRequestable")])
]
```

`MockURLProtocol` is only needed by tests; see [Testing](#testing-with-mockurlprotocol).

## Quick start

Define the response, a request that returns it, and a client that sends requests:

```swift
import HTTPRequestable

struct Article: Codable, Sendable {
  let id: Int
  let title: String
}

@Endpoint(path: "/v1/articles")
struct ArticlesRequest: HTTPRequestConfigurable {
  typealias ResultType = [Article]
  let environment: HTTPEnvironment
}

final class APIClient: HTTPTransferable, Sendable {
  let environment = HTTPEnvironment(authority: "api.example.com")
  let session: URLSession
  let requestModifiers: [any HTTPRequestModifier]
  let interceptors: [any HTTPInterceptor] = []

  init(session: URLSession = URLSession(configuration: .default), token: String) {
    self.session = session
    self.requestModifiers = [
      HTTPRequestHeadersModifier.defaultHeaderModifier,
      // Sent only to api.example.com, never to another host.
      HTTPRequestHeadersModifier(fields: [.authorization(bearerToken: token)], allowedHosts: ["api.example.com"]),
    ]
  }

  func articles() async throws -> [Article] {
    try await object(for: ArticlesRequest(environment: environment))
  }
}

let articles = try await APIClient(token: "…").articles()
```

`object(for:)` sends `GET https://api.example.com/v1/articles`, throws unless the status is `2xx`, and
decodes the JSON body into `[Article]`.

## Defining requests

A request conforms to `HTTPRequestConfigurable`. It declares its `ResultType` and `environment`, and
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

### Paths built from values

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

### Request bodies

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

## Responses and errors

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

## Request modifiers

Modifiers change every request a client sends, before it goes out. `HTTPRequestHeadersModifier` adds
header fields; `defaultHeaderModifier` adds `Accept-Encoding`, `Accept-Language` and `User-Agent`.
Restrict credentials to the hosts that need them with `allowedHosts`, as in the
[quick start](#quick-start). For anything else, conform to `HTTPRequestModifier`.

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

## Retries

Give a client a `retryPolicy` to retry transient failures:

```swift
final class RetryingClient: HTTPTransferable, Sendable {
  let session = URLSession(configuration: .default)
  let requestModifiers: [any HTTPRequestModifier] = []
  let interceptors: [any HTTPInterceptor] = []
  let retryPolicy: RetryPolicy? = RetryPolicy(maxRetries: 3, initialDelay: 0.5, maxDelay: 10)
}
```

- Network errors such as timeouts and lost connections are retried, and so are `429 Too Many Requests` and
  `503 Service Unavailable` (set `retryableStatuses` to change this). Cancellation and TLS failures are not.
- Only idempotent methods (`GET`, `HEAD`, `PUT`, `DELETE`, `OPTIONS`, `TRACE`) are retried, unless you set
  `retriesNonIdempotentRequests`.
- The delay doubles from `initialDelay` up to `maxDelay`, with jitter so clients do not retry in step.
  A `Retry-After` header can lengthen it; one longer than `maxDelay` ends the retries.
- When the retries are used up, the last response is returned and `object(for:)` throws for its status.

The default is no retries. `RetryPolicy.default` is 3 retries starting at 1 second.

## Security

Every request is protected by default:

- **Redirects**: a redirect to another origin drops the credential fields in `HTTPField.Name.credentialNames`
  (`Authorization`, `Proxy-Authorization`, `User-Authorization`, `Cookie`, `Set-Cookie`, `X-API-Key` and
  `DPoP`), and a redirect from `https` to `http` is not followed. See `HTTPRedirectPolicy`.
- **Plain http**: a request for `http` to a host other than `localhost` or a loopback address throws
  `URLError(.appTransportSecurityRequiresSecureConnection)` on every platform. Return `true` from a request's
  `allowsInsecureHTTP` for a development server, such as the Android emulator's `10.0.2.2`; on Apple
  platforms it also needs an App Transport Security exception.
- **URLs**: path segments and query values are percent-encoded so they cannot add segments or parameters,
  `.` and `..` segments throw, and a user name or password in the environment is never sent. Use an
  `Authorization` header instead.
- **Header values**: `KeyedItem`, `Quality` and `HTTPContentType` reject values that would produce invalid
  or injected headers.

On Apple platforms, pass an `HTTPSecurityDelegate` to pin server keys or limit response and download
sizes. An `HTTPPinningPolicy` gives each host its own pins:

```swift
let policy = HTTPPinningPolicy([
  "api.example.com": [
    "LxpGyHQz+lJx1MwgSvOeNq/n1gW/kPEqMibyLAvUOiM=",  // current key
    "uZGT1Bd4NO7pMnuqcMFUcoJsfm3K9XqKNzR+O1qHDtw="   // backup key
  ]
], includingSubdomainsOf: [
  "cdn.example.net": ["sha256/uZGT1Bd4NO7pMnuqcMFUcoJsfm3K9XqKNzR+O1qHDtw="]
])
let delegate = HTTPSecurityDelegate(pinningPolicy: policy, maxResponseSize: 5_000_000)
let articles = try await client.object(for: ArticlesRequest(environment: client.environment), delegate: delegate)
```

The most specific entry for a host applies: an exact host, then the longest domain it is under. Hosts
are compared ignoring case and a trailing dot. Hosts not listed get the system's usual validation; pass
`otherHosts: .reject` when the app must only connect to pinned hosts.

A pin is an `HTTPPublicKeyPin`: the base64 SHA-256 of a certificate's public key, with or without a
`sha256/` prefix. A string literal that isn't a valid pin traps, so a typo is caught the first time the
code runs; use `HTTPPublicKeyPin(_:)`, which returns `nil`, for pins read from configuration. Pins are
always written as hashes, so the app ships no certificates. Always include a backup pin, such as the key
of your next certificate, so a certificate change does not lock users out:

```sh
openssl s_client -connect api.example.com:443 -servername api.example.com </dev/null \
  | openssl x509 -pubkey -noout | openssl pkey -pubin -outform der | openssl dgst -sha256 -binary | base64
```

`maxResponseSize` limits responses loaded into memory, and `maxDownloadSize` limits files written by
`download(for:)`: a larger response or download fails with `URLError(.dataLengthExceedsMaximum)` as soon as
it passes the limit, and a partial download is deleted, so a server cannot exhaust memory or fill the disk.

Pinning applies only when the session's own delegate does not handle server trust challenges. In your own
trust handling, `policy.evaluate(trust, forHost: host)` returns an `HTTPTrustResult`: allow the connection
only when its `isAccepted` is `true`. Its `outcome` says why a check failed, and its `presentedPins` are the
keys the server sent, which is what you need when a certificate change breaks pinning.

To log or report pin failures, give the delegate an `HTTPTrustReporter`. It hears about every connection the
policy decides, but can't change the outcome. Ready-made ones log to a `Logger`, pass on only failures, or
combine others:

```swift
let delegate = HTTPSecurityDelegate(pinningPolicy: policy, reporter: .combined([
  .logger(logger),                                               // failures at .error, the rest at .debug
  .failuresOnly(.handler { result in analytics.track("pin_failure", result.description) })
]))
```

A reporter runs while the connection waits, so hand slow work, such as sending a report, to a task of its
own.

## Uploads

Build a multipart form and upload it:

```swift
@Endpoint(.post, path: "/v1/uploads")
struct UploadRequest: HTTPRequestConfigurable {
  typealias ResultType = Data
  let environment: HTTPEnvironment
}

let form = MultipartForm()
form.append(data: Data("A short note".utf8), withName: "note")
form.append(data: imageData, withName: "photo", fileName: "photo.png", mimeType: "image/png")
let response = try await client.upload(for: UploadRequest(environment: client.environment), multipartForm: form)
try response.validateStatus()
```

`upload(for:from:)` and `upload(for:fromFile:)` send a body from memory or from a file, and
`download(for:)` saves the response to a file.

## Content types

`HTTPContentType` parses and checks media types:

```swift
let contentType = HTTPContentType(rawValue: "application/json; charset=utf-8")  // nil if invalid
contentType?.mimeType                                // "application/json"
contentType?.parameters["charset"]                   // "utf-8"
HTTPContentType("text/*").matches(.html)             // true
HTTPContentType(pathExtension: "png")                // image/png
```

Common types are available as constants, such as `.json`, `.html`, `.png` and `.pdf`.
`HTTPClientResponse.validate()` checks the status and that the `Content-Type` matches the request's
`Accept` header.

## Macros

### @Endpoint
Adds a request's members; see [Defining requests](#defining-requests).

### #URL
Creates a `URL` from a string literal that is checked when you build, so it needs no `!` or `try`:

```swift
let base = #URL("https://api.example.com/v1")
```

The build fails if the literal isn't a valid URL with a scheme and a host, contains interpolation or
unencoded characters such as spaces, or includes a user name or password.

### #HTTPFieldName
Creates an `HTTPField.Name` from a string literal that is checked when you build, so it needs no `!`:

```swift
extension HTTPField.Name {
  static let requestID = #HTTPFieldName("X-Request-ID")
}
```

The build fails if the literal is empty, contains interpolation, or has a character not allowed in a
field name, such as a space, a colon or a line break.

## Testing with MockURLProtocol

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

## Platforms

Everything works on Apple platforms. On Linux and Android the package builds and its tests pass in CI,
but these need Apple-only Foundation APIs and are not available there:

- `bytes(for:)` (streamed responses)
- `HTTPSecurityDelegate`, `HTTPPinningPolicy`, `HTTPPublicKeyPin`, `HTTPTrustReporter` and the response and
  download size limits
- The `URLRequest` setters `setAttribution(_:)`, `setAllowsConstrainedNetworkAccess(_:)`,
  `setAllowsExpensiveNetworkAccess(_:)` and `setAssumesHTTP3Capable(_:)`

Redirect protection still applies on Linux and Android, but a delegate you pass replaces it instead of
being wrapped.

Android builds use the [Swift SDK for Android](https://www.swift.org/documentation/articles/swift-sdk-for-android-getting-started.html).

## Upgrading to 2.0.0

2.0.0 removes everything that was deprecated. Build with 1.1.0 first and fix its deprecation warnings;
each one names the replacement. Then:

- **`HTTPError.unacceptableStatusCode` is removed.** Catch `HTTPStatusError` and read its `status`.
- **Certificate pinning is removed.** `HTTPPublicKeyPinning`, `HTTPSecurityDelegate(pinning:)` and its
  `pinning` property, `TrustError`, `HTTPServerTrustEvaluating`, and the certificate helpers on `Bundle`,
  `SecCertificate` and `SecKey` are gone. Write each pin as an `HTTPPublicKeyPin` hash in an
  `HTTPPinningPolicy`, and pass it with `HTTPSecurityDelegate(pinningPolicy:)`:

  ```swift
  // Before
  let pins = HTTPPublicKeyPinning(publicKeyHashes: [primary, backup], hosts: ["api.example.com"])
  let delegate = HTTPSecurityDelegate(pinning: pins)

  // After
  let policy = HTTPPinningPolicy(["api.example.com": [primary, backup]])  // HTTPPublicKeyPin values
  let delegate = HTTPSecurityDelegate(pinningPolicy: policy)
  ```

  `HTTPPublicKeyPinning(publicKeyHashes:hosts:includesSubdomains: true)` becomes
  `HTTPPinningPolicy([:], includingSubdomainsOf: [host: pins])`, and pins for every host become
  `otherHosts: .pinned(pins)`. To compute a pin from a certificate, use the `openssl` command under
  [Security](#security) instead of `Bundle.certificates`.
- **`HTTPEnvironment.setUser(_:)`, `setPassword(_:)`, `setPercentEncodedUser(_:)` and
  `setPercentEncodedPassword(_:)` are removed.** Requests never sent URL credentials; add an
  `Authorization` header instead.
- **`URLRequest.setHttpShouldUsePipelining(_:)` is removed**, as Foundation deprecates
  `httpShouldUsePipelining`.

- **Plain `http` is refused on Apple platforms too.** A request for `http` to a host other than `localhost`
  or a loopback address throws `URLError(.appTransportSecurityRequiresSecureConnection)`, even when App
  Transport Security allows it. Return `true` from `allowsInsecureHTTP` on requests to a development server.
- **Requests are `Sendable`.** `HTTPRequestConfigurable` inherits `Sendable` and `Transformer` is `@Sendable`,
  so requests can cross into task groups and actors. A request type that stores a non-`Sendable` value, or
  whose `responseDataTransformer` captures one, no longer compiles: store `Sendable` values, such as a
  struct of settings instead of a class, and create a decoder inside the closure rather than capturing one.

`HTTPSecurityDelegate` now has a single initializer, `init(redirectPolicy:pinningPolicy:maxResponseSize:maxDownloadSize:delegate:reporter:)`,
with every parameter optional, so existing calls keep compiling.

## Upgrading to 1.1.0

1.1.0 has one breaking change:

- **A status outside `2xx` throws `HTTPStatusError`.** `object(for:)`, `validateStatus()` and the default
  `validateResponse(_:)` throw `HTTPStatusError`, which carries the response body as `data` as well as the
  `status`. `HTTPError.unacceptableStatusCode` is deprecated and no longer thrown: code that uses it
  still compiles, with a warning, but `catch HTTPError.unacceptableStatusCode(let status)` no longer
  catches anything. Replace it with `catch let error as HTTPStatusError` and read `error.status`. `HTTPResponse.error` and
  `HTTPClientResponse.error` now return `HTTPStatusError?` instead of `(any Error)?`.

## Upgrading to 1.0.0

1.0.0 has two breaking changes:

- **`object(for:)` checks the status.** A response outside `2xx` now throws
  `HTTPError.unacceptableStatusCode` instead of being decoded. If an API returns useful bodies with other
  statuses, implement `validateResponse(_:)` on the request.
- **The `URLRequest` builder keeps only typed setters.** Use `setMethod(_:)` instead of
  `setHttpMethod(_: String?)`, `setHttpHeader(_:forField:)` or `setHeader(_:)` instead of the `forName:`
  versions, `setHttpHeaderFields(_:)` instead of `setHttpHeaders(_: [String: String])`, and the
  `HTTPContentType` versions of `setHttpBody(_:contentType:)` and `setContentType(_:)`.
  `setMaindocumentURL(_:)` is now `setMainDocumentURL(_:)`, and `setAllowsConstraintNetworkAccess(_:)` is
  now `setAllowsConstrainedNetworkAccess(_:)`.

See [CHANGELOG.md](CHANGELOG.md) for everything else in this release.

## Running the tests

```sh
swift test                                       # the package, without network access
(cd Sample/Modules/HackerNewsKit && swift test)  # the sample client
HTTPREQUESTABLE_LIVE_TESTS=1 swift test          # also call the live Hacker News API
```

Tests that call the live API are tagged `live` and skipped unless `HTTPREQUESTABLE_LIVE_TESTS=1` is set,
so the suite passes offline. CI runs these on macOS and Linux, and builds and tests the package on an
Android emulator; see `.github/workflows/ci.yml`.

## License

**HTTPRequestable** is released under the MIT license. See LICENSE for details.

## Support

If you would like to support this project, please consider donating.\
Bitcoin: [bc1qzxs3wk29vfxlr9e4frq9cdmgkvrp62m5xhm93l](./Images/bitcoin_qr_code.jpeg)\
Ethereum: [0xa824353280d2A0F32b2d258904509EFAEaE6603d](./Images/ethereum_qr_code.jpeg)
