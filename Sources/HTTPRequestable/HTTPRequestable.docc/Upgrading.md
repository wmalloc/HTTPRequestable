# Upgrading

## Upgrading to 2.0.0

2.0.0 removes everything that was deprecated. Build with 1.1.0 first and fix its deprecation warnings;
each one names the replacement. Then:

- **`HTTPError.unacceptableStatusCode` is removed.** Catch ``HTTPStatusError`` and read its `status`.
- **Certificate pinning is removed.** `HTTPPublicKeyPinning`, `HTTPSecurityDelegate(pinning:)` and its
  `pinning` property, `TrustError`, `HTTPServerTrustEvaluating`, and the certificate helpers on `Bundle`,
  `SecCertificate` and `SecKey` are gone. Write each pin as an ``HTTPPublicKeyPin`` hash in an
  ``HTTPPinningPolicy``, and pass it with `HTTPSecurityDelegate(pinningPolicy:)`:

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
  <doc:SecuringRequests> instead of `Bundle.certificates`.
- **`HTTPEnvironment.setUser(_:)`, `setPassword(_:)`, `setPercentEncodedUser(_:)` and
  `setPercentEncodedPassword(_:)` are removed.** Requests never sent URL credentials; add an
  `Authorization` header instead.
- **Unused and duplicate extensions are removed.** Use `isEmpty` instead of `url_validateNotEmptyData()`,
  Foundation's `URL.appending(queryItems:)` instead of `URL.appendQueryItems(_:)`, HTTPTypes'
  `HTTPURLResponse.httpResponse` instead of `URLResponse.httpResponse`, `value(forHTTPHeaderField:)` with a
  field's `rawName` instead of the `HTTPField.Name` overloads, `contentType` instead of
  `HTTPResponse.contentTypes`, and `HTTPField.defaultUserAgent` instead of `String.url_userAgent`. The
  [changelog](https://github.com/wmalloc/HTTPRequestable/blob/main/CHANGELOG.md) lists every one.
- **`URLRequest.setHttpShouldUsePipelining(_:)` is removed**, as Foundation deprecates
  `httpShouldUsePipelining`.

- **Plain `http` is refused on Apple platforms too.** A request for `http` to a host other than `localhost`
  or a loopback address throws `URLError(.appTransportSecurityRequiresSecureConnection)`, even when App
  Transport Security allows it. Return `true` from `allowsInsecureHTTP` on requests to a development server.
- **Requests are `Sendable`.** ``HTTPRequestConfigurable`` inherits `Sendable` and ``Transformer`` is `@Sendable`,
  so requests can cross into task groups and actors. A request type that stores a non-`Sendable` value, or
  whose `responseDataTransformer` captures one, no longer compiles: store `Sendable` values, such as a
  struct of settings instead of a class, and create a decoder inside the closure rather than capturing one.
- **Interceptors receive the body.** Add the parameter to each ``HTTPInterceptor``, as
  `intercept(_ request: HTTPRequest, body: HTTPClientResponse.Body, next:delegate:)`; call `next` as before.
  The method no longer has a default implementation, so a wrong signature doesn't compile.
- **Every retry runs the interceptors.** Request modifiers still run once. If an interceptor adds a value that
  must stay the same across attempts, such as an idempotency key, move it to an ``HTTPRequestModifier``. A
  timeout an interceptor enforces now covers each attempt.
- **``HTTPRequestModifier`` only changes an `HTTPRequest`.** Remove `modify(_: inout URLRequest, for:)`, which
  clients never called, and implement the `HTTPRequest` version, which no longer has a default.
  `URLRequest.modify(_:for:)` is removed: modify the `HTTPRequest` before converting it.
- **Modifiers that change the origin drop credentials.** When a modifier changes a request's scheme, host or
  port, credential headers the request already carried are removed, and a move from `https` to `http` throws
  `URLError(.appTransportSecurityRequiresSecureConnection)`. List modifiers that change the host before ones
  that add credentials.
- **An invalid header name in an ``HTTPRequestHeadersModifier`` dictionary literal stops the app** instead of
  being dropped. Use `init(headers:)`, which still ignores invalid names, for names only known at runtime.

``HTTPSecurityDelegate`` now has a single initializer, `init(redirectPolicy:pinningPolicy:maxResponseSize:maxDownloadSize:delegate:reporter:)`,
with every parameter optional, so existing calls keep compiling.

## Upgrading to 1.1.0

1.1.0 has one breaking change:

- **A status outside `2xx` throws ``HTTPStatusError``.** `object(for:)`, `validateStatus()` and the default
  `validateResponse(_:)` throw ``HTTPStatusError``, which carries the response body as `data` as well as the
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
  ``HTTPContentType`` versions of `setHttpBody(_:contentType:)` and `setContentType(_:)`.
  `setMaindocumentURL(_:)` is now `setMainDocumentURL(_:)`, and `setAllowsConstraintNetworkAccess(_:)` is
  now `setAllowsConstrainedNetworkAccess(_:)`.

See [CHANGELOG.md](https://github.com/wmalloc/HTTPRequestable/blob/main/CHANGELOG.md) for everything else in this release.
