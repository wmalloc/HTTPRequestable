# ``HTTPRequestable``

A lightweight, type-safe HTTP client built on `URLSession`, structured concurrency and HTTPTypes.

## Overview

You describe each endpoint as a small value type that conforms to ``HTTPRequestConfigurable``, and a
client that conforms to ``HTTPTransferable`` builds the URL, sends the request, checks the response and
decodes the result:

```swift
@Endpoint(path: "/v1/articles")
struct ArticlesRequest: HTTPRequestConfigurable {
  typealias ResultType = [Article]
  let environment: HTTPEnvironment
}

let articles = try await client.object(for: ArticlesRequest(environment: client.environment))
```

It is secure by default. It strips credentials on cross-origin redirects, refuses `https` to `http`
downgrades and plain `http` to other machines, and encodes paths and query values so they cannot change
the request. It can also pin server keys by host and limit response and download sizes.

## Topics

### Essentials

- <doc:DefiningRequests>
- <doc:ResponsesAndErrors>
- <doc:Upgrading>

### Requests

- ``HTTPRequestConfigurable``
- ``APIRequest``
- ``HTTPEnvironment``
- ``HTTPMethod``
- ``Transformer``
- ``HTTPRequestConvertible``
- ``URLConvertible``
- ``URLRequestConvertible``

### Sending requests

- ``HTTPTransferable``
- ``HTTPTransportable``
- ``HTTPClientResponse``

### Responses and errors

- ``HTTPStatusError``
- ``HTTPError``
- ``HTTPFieldValueError``

### Modifiers, interceptors and retries

- <doc:Interceptors>
- <doc:Retries>
- ``HTTPRequestModifier``
- ``HTTPRequestHeadersModifier``
- ``HTTPIdempotencyKeyModifier``
- ``HTTPInterceptor``
- ``HTTPAuthenticationInterceptor``
- ``HTTPCredentialProvider``
- ``RetryPolicy``

### Security

- <doc:SecuringRequests>
- ``HTTPSecurityDelegate``
- ``HTTPRedirectPolicy``
- ``HTTPPinningPolicy``
- ``HTTPPublicKeyPin``
- ``HTTPTrustResult``
- ``HTTPTrustError``

### Reporting trust checks

- ``HTTPTrustReporter``
- ``HTTPTrustReportHandler``
- ``HTTPTrustFailureReporter``
- ``HTTPTrustReporterGroup``
- ``HTTPTrustLogReporter``

### Uploads and downloads

- <doc:Uploads>
- <doc:Downloads>
- ``MultipartForm``
- ``MultipartFormBodyPart``
- ``AnyMultipartFormBodyPart``
- ``MultipartFormError``

### Content types and header values

- <doc:ContentTypes>
- ``HTTPContentType``
- ``KeyedItem``
- ``Quality``

### Macros

- <doc:Macros>
- ``Endpoint(_:path:headerFields:queryItems:)``
- ``URL(_:)``
- ``HTTPFieldName(_:)``

### Testing and platforms

- <doc:Testing>
- <doc:Platforms>
