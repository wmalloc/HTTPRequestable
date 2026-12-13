[HTTPRequestable](../README.md) › Downloads

# Downloads

`download(for:)` writes the response body to a temporary file and returns its location in the response's
`responseFileURL`. The file is not removed for you, so move or delete it when you are done.

To keep the file, download it straight to where it belongs with `download(for:to:)`:

```swift
let documents = try FileManager.default.url(for: .documentDirectory, in: .userDomainMask,
                                            appropriateFor: nil, create: true)
let report = documents.appendingPathComponent("report.pdf")
let response = try await client.download(for: ReportRequest(environment: client.environment), to: report)
```

- A status outside `2xx` throws `HTTPStatusError`, carrying the start of the body, and nothing is written,
  so an error page never takes the place of the file.
- A file already at the destination is kept, and the call throws `CocoaError(.fileWriteFileExists)`, unless
  you pass `replacingExisting: true`. On Apple platforms the replacement is atomic.
- The destination's directory must already exist.
- The temporary file is removed whenever the call throws.

Downloads go through the client's interceptors and redirect protection like any other request. To stop a
server from filling the disk, give the request an `HTTPSecurityDelegate` with a `maxDownloadSize`; see
[Security](Security.md).
