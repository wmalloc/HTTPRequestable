[HTTPRequestable](../README.md) › Uploads

# Uploads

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
