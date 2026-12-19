# Retries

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
  `retriesNonIdempotentRequests`, or `retriesRequestsWithIdempotencyKey` as described below.
- The delay doubles from `initialDelay` up to `maxDelay`, with jitter so clients do not retry in step.
  A `Retry-After` header can lengthen it; one longer than `maxDelay` ends the retries.
- Every attempt runs the client's `interceptors` again, but not its `requestModifiers`. See <doc:Interceptors>.
- When the retries are used up, the last response is returned and `object(for:)` throws for its status.

The default is no retries. `RetryPolicy.default` is 3 retries starting at 1 second.

`upload(for:…)`, `download(for:…)` and `bytes(for:)` send the request once, whatever the policy.

## Retrying POST with an idempotency key

A `POST` whose response was lost may already have taken effect, so sending it again can, for example, charge
a customer twice. If your server supports the `Idempotency-Key` header field, give the request an
`idempotencyKey`, and have the client retry requests that have one:

```swift
@Endpoint(.post, path: "/v1/payments")
struct PaymentRequest: HTTPRequestConfigurable {
  typealias ResultType = Payment
  let environment: HTTPEnvironment
  let httpBody: Data?
  let idempotencyKey: String? = UUID().uuidString
}

final class PaymentsClient: HTTPTransferable, Sendable {
  let session = URLSession(configuration: .default)
  let requestModifiers: [any HTTPRequestModifier] = []
  let interceptors: [any HTTPInterceptor] = []
  let retryPolicy: RetryPolicy? = RetryPolicy(retriesRequestsWithIdempotencyKey: true)
}
```

- `idempotencyKey` is `nil` by default, so only the requests that set it send a key. `APIRequest` takes it
  as an argument.
- Every retry sends the same key, and so does sending the same request value again. If the user can repeat
  an operation, such as by tapping "Pay" again after an error, send the same request or create a new one
  with the same key, so both count as one.
- Store the key, as above. A computed `idempotencyKey` that makes a UUID gives each call a new key.
- If an interceptor adds, changes or removes the key, the request is not retried.
- Do not set `retriesRequestsWithIdempotencyKey` for a server that ignores the field: it can repeat the
  side effect.
