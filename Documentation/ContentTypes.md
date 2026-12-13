[HTTPRequestable](../README.md) › Content types

# Content types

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
