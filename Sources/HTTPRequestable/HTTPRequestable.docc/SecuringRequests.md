# Security

Every request is protected by default:

- **Redirects**: a redirect to another origin drops the credential fields in `HTTPField.Name.credentialNames`
  (`Authorization`, `Proxy-Authorization`, `User-Authorization`, `Cookie`, `Set-Cookie`, `X-API-Key` and
  `DPoP`), and a redirect from `https` to `http` is not followed. See ``HTTPRedirectPolicy``.
- **Plain http**: a request for `http` to a host other than `localhost` or a loopback address throws
  `URLError(.appTransportSecurityRequiresSecureConnection)` on every platform. Return `true` from a request's
  `allowsInsecureHTTP` for a development server, such as the Android emulator's `10.0.2.2`; on Apple
  platforms it also needs an App Transport Security exception.
- **URLs**: path segments and query values are percent-encoded so they cannot add segments or parameters,
  `.` and `..` segments throw, and a user name or password in the environment is never sent. Use an
  `Authorization` header instead.
- **Header values**: ``KeyedItem``, ``Quality`` and ``HTTPContentType`` reject values that would produce invalid
  or injected headers.

## Choosing a session

The session you give a client decides what is kept between requests. `URLSessionConfiguration.default`
caches responses on disk and shares the app's cookies. Start from `.ephemeral`, which keeps nothing on disk,
and call `hardened()` on it:

```swift
let session = URLSession(configuration: .ephemeral.hardened())
```

`hardened()` returns a copy that sends and stores no cookies, caches no responses, and on Apple platforms
refuses connections older than TLS 1.3. If your API uses cookie sessions, or a server you must reach only
supports TLS 1.2, change that setting on the copy:

```swift
let configuration = URLSessionConfiguration.ephemeral.hardened()
configuration.tlsMinimumSupportedProtocolVersion = .TLSv12   // a server without TLS 1.3
```

On Linux and Android, Foundation has no setting for the TLS version, so the system's minimum applies there.

## Pinning and size limits

On Apple platforms, pass an ``HTTPSecurityDelegate`` to pin server keys or limit response and download
sizes. An ``HTTPPinningPolicy`` gives each host its own pins:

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

A pin is an ``HTTPPublicKeyPin``: the base64 SHA-256 of a certificate's public key, with or without a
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
trust handling, call `try policy.validate(trust, forHost: host)`: it throws an ``HTTPTrustError`` when the
connection must be refused, so a forgotten check cannot let one through. The error's `result` is an
``HTTPTrustResult``, whose `outcome` says why the check failed and whose `presentedPins` are the keys the
server sent, which is what you need when a certificate change breaks pinning. `policy.evaluate(trust,
forHost: host)` returns the same result without throwing, for code that logs every check.

To log or report pin failures, give the delegate an ``HTTPTrustReporter``. It hears about every connection the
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
