![](https://img.shields.io/github/v/tag/wmalloc/HTTPRequestable?label=Version&sort=semver)
[![CI](https://github.com/wmalloc/HTTPRequestable/actions/workflows/ci.yml/badge.svg?branch=main)](https://github.com/wmalloc/HTTPRequestable/actions/workflows/ci.yml)
[![Swift](https://img.shields.io/badge/Swift-6.3-orange?style=flat-square)](https://swift.org)
[![Platforms](https://img.shields.io/badge/Platforms-macOS%20%7C%20iOS%20%7C%20tvOS%20%7C%20watchOS%20%7C%20visionOS%20%7C%20Linux%20%7C%20Android-yellowgreen?style=flat-square)](Sources/HTTPRequestable/HTTPRequestable.docc/Platforms.md)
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
- [Documentation](#documentation)
- [Running the tests](#running-the-tests)

## Requirements

- Swift 6.3 or later
- iOS 18, tvOS 18, macOS 15, watchOS 11, Mac Catalyst 18, visionOS 2, Linux or Android (see [Platforms](Sources/HTTPRequestable/HTTPRequestable.docc/Platforms.md))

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

`MockURLProtocol` is only needed by tests; see [Testing](Sources/HTTPRequestable/HTTPRequestable.docc/Testing.md).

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

  init(session: URLSession = URLSession(configuration: .ephemeral.hardened()), token: String) {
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

## Documentation

Browse the documentation, with every type and guide, on the
[Swift Package Index](https://swiftpackageindex.com/wmalloc/HTTPRequestable/documentation/httprequestable),
or build it in Xcode with **Product › Build Documentation**. The guides are also readable here:

- [Defining requests](Sources/HTTPRequestable/HTTPRequestable.docc/DefiningRequests.md): endpoints as value types, paths, query items and bodies
- [Responses and errors](Sources/HTTPRequestable/HTTPRequestable.docc/ResponsesAndErrors.md): validation, `HTTPStatusError` and error bodies
- [Request modifiers and interceptors](Sources/HTTPRequestable/HTTPRequestable.docc/Interceptors.md): shared headers, interceptors, and
  logging without credentials
- [Retries](Sources/HTTPRequestable/HTTPRequestable.docc/Retries.md): retry policies and `Retry-After`
- [Security](Sources/HTTPRequestable/HTTPRequestable.docc/SecuringRequests.md): redirects, plain `http`, public key pinning and size limits
- [Uploads](Sources/HTTPRequestable/HTTPRequestable.docc/Uploads.md): multipart forms
- [Downloads](Sources/HTTPRequestable/HTTPRequestable.docc/Downloads.md): downloading to a file, and where it ends up
- [Content types](Sources/HTTPRequestable/HTTPRequestable.docc/ContentTypes.md): `HTTPContentType` and checking responses
- [Macros](Sources/HTTPRequestable/HTTPRequestable.docc/Macros.md): `@Endpoint`, `#URL` and `#HTTPFieldName`
- [Testing with MockURLProtocol](Sources/HTTPRequestable/HTTPRequestable.docc/Testing.md): tests that never reach the network
- [Platforms](Sources/HTTPRequestable/HTTPRequestable.docc/Platforms.md): Apple platforms, Linux and Android
- [Upgrading](Sources/HTTPRequestable/HTTPRequestable.docc/Upgrading.md): moving to 2.0.0, 1.1.0 and 1.0.0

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
