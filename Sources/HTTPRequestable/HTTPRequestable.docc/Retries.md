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
  `retriesNonIdempotentRequests`.
- The delay doubles from `initialDelay` up to `maxDelay`, with jitter so clients do not retry in step.
  A `Retry-After` header can lengthen it; one longer than `maxDelay` ends the retries.
- Every attempt runs the client's `interceptors` again, but not its `requestModifiers`. See <doc:Interceptors>.
- When the retries are used up, the last response is returned and `object(for:)` throws for its status.

The default is no retries. `RetryPolicy.default` is 3 retries starting at 1 second.
