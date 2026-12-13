[HTTPRequestable](../README.md) › Platforms

# Platforms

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
