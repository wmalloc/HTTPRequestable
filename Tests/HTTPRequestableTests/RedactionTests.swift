//
//  RedactionTests.swift
//
//  Created by Waqar Malik on 12/7/26.
//

import Foundation
@testable import HTTPRequestable
import HTTPTypes
import HTTPTypesFoundation
import Testing
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

struct RedactionTests {
  @Test("Credential fields are redacted, others are kept, in order")
  func redactsCredentialFields() {
    let fields: HTTPFields = [
      .authorization: "Bearer secret",
      .accept: "application/json",
      .proxyAuthorization: "Basic c2VjcmV0",
      .userAuthorization: "user-secret",
      .cookie: "session=1",
      .setCookie: "session=2",
      .xAPIKey: "key",
      .dpop: "proof"
    ]
    #expect(fields.redactedDescription() == """
    Authorization: Bearer <redacted>
    Accept: application/json
    Proxy-Authorization: Basic <redacted>
    User-Authorization: <redacted>
    Cookie: session=<redacted>
    Set-Cookie: session=<redacted>
    X-API-Key: <redacted>
    DPoP: <redacted>
    """)
  }

  @Test("Names are compared ignoring case")
  func redactsIgnoringCase() throws {
    let name = try #require(HTTPField.Name("authorization"))
    let fields = HTTPFields([HTTPField(name: name, value: "Bearer secret")])
    #expect(fields.redactedDescription() == "authorization: Bearer <redacted>")
  }

  @Test("Other fields can be redacted too")
  func redactsCustomFields() throws {
    let payload = try #require(HTTPField.Name("X-Signed-Payload"))
    let fields: HTTPFields = [payload: "abc", .authorization: "Bearer secret", .accept: "*/*"]
    #expect(fields.redactedDescription() == """
    X-Signed-Payload: abc
    Authorization: Bearer <redacted>
    Accept: */*
    """)
    #expect(fields.redactedDescription(redacting: HTTPField.Name.credentialNames.union([payload])) == """
    X-Signed-Payload: <redacted>
    Authorization: Bearer <redacted>
    Accept: */*
    """)
  }

  @Test("Fields whose names look like credentials are redacted", arguments: [
    "X-Auth-Token", "X-Amz-Security-Token", "x-csrf-token", "X-XSRF-TOKEN", "X-Session-Id", "X-Client-Secret",
    "Idempotency-Key", "X-Request-Signature", "X-Upstream-Credentials", "X-Password", "WWW-Authenticate"
  ])
  func redactsCredentialLikeNames(_ rawName: String) throws {
    let name = try #require(HTTPField.Name(rawName))
    #expect(HTTPFields([HTTPField(name: name, value: "value")]).redactedDescription() == "\(rawName): <redacted>")
  }

  @Test("Ordinary fields are kept", arguments: [
    "Accept", "Content-Type", "Content-Length", "X-Request-ID", "Keep-Alive", "User-Agent", "Retry-After", "ETag"
  ])
  func keepsOrdinaryFields(_ rawName: String) throws {
    let name = try #require(HTTPField.Name(rawName))
    #expect(HTTPFields([HTTPField(name: name, value: "value")]).redactedDescription() == "\(rawName): value")
  }

  @Test("An empty field list is an empty string")
  func emptyFields() {
    #expect(HTTPFields().redactedDescription() == "")
  }

  @Test("Redirects and interceptors strip the same fields logs redact")
  func redirectPolicyUsesCredentialNames() {
    #expect(HTTPRedirectPolicy.defaultSensitiveHeaders == HTTPField.Name.credentialNames)
    #expect(HTTPField.Name.dpop.rawName == "DPoP")
  }

  @Test("A request is described by its method and URL, without query values or credentials")
  func describesRequestWithoutQueryValues() {
    var request = HTTPRequest(method: .post, scheme: "https", authority: "api.example.com:8443",
                              path: "/v1/items?access_token=secret&page=2&flag")
    request.headerFields[.authorization] = "Bearer secret"
    #expect(request.redactedDescription == "POST https://api.example.com:8443/v1/items?access_token&page&flag")
  }

  @Test("A request without a query has no question mark")
  func describesRequestWithoutQuery() {
    let request = HTTPRequest(method: .get, scheme: "https", authority: "api.example.com", path: "/v1/items")
    #expect(request.redactedDescription == "GET https://api.example.com/v1/items")
  }

  @Test("A request without a URL is described by its method and path, up to the query")
  func describesRequestWithoutURL() {
    let request = HTTPRequest(method: .get, scheme: nil, authority: nil, path: "/v1/items;sid=secret?token=secret")
    #expect(request.redactedDescription == "GET /v1/items;sid")
    #expect(request.redactedDescription(includingPath: false) == "GET <redacted>")
  }

  @Test("URL descriptions leave out secrets", arguments: [
    ("user:pass@api.example.com", "/v1?token=abc", "GET https://api.example.com/v1?token"),
    ("api.example.com", "/v1/items;jsessionid=SECRET;v=2?x=1", "GET https://api.example.com/v1/items;jsessionid;v?x"),
    ("api.example.com", "/a;p=1/b;q=2", "GET https://api.example.com/a;p/b;q"),
    ("api.example.com", "/v1?x=1#frag=secret", "GET https://api.example.com/v1?x"),
    ("api.example.com", "/v1?", "GET https://api.example.com/v1"),
    ("api.example.com", "/v1?a=1&a=2&flag", "GET https://api.example.com/v1?a&a&flag"),
    ("api.example.com", "/v1?a%20b=1", "GET https://api.example.com/v1?a%20b"),
    ("api.example.com", "/", "GET https://api.example.com/")
  ])
  func describesURL(authority: String, path: String, expected: String) {
    let request = HTTPRequest(method: .get, scheme: "https", authority: authority, path: path)
    #expect(request.redactedDescription == expected)
  }

  @Test("includingPath: false leaves out the whole path but keeps query names")
  func describesWithoutPath() {
    let request = HTTPRequest(method: .post, scheme: "https", authority: "api.example.com:8443",
                              path: "/reset/SECRETTOKEN?lang=en&code=123")
    #expect(request.redactedDescription(includingPath: false) == "POST https://api.example.com:8443/<redacted>?lang&code")
    #expect(!request.redactedDescription(includingPath: false).contains("SECRET"))

    let noQuery = HTTPRequest(method: .get, scheme: "https", authority: "api.example.com", path: "/reset/SECRETTOKEN")
    #expect(noQuery.redactedDescription(includingPath: false) == "GET https://api.example.com/<redacted>")
  }

  // MARK: Values

  private func line(_ rawName: String, _ value: String) throws -> String {
    let name = try #require(HTTPField.Name(rawName))
    return HTTPFields([HTTPField(name: name, value: value)]).redactedDescription()
  }

  @Test("Authorization keeps its scheme", arguments: [
    ("Bearer eyJhbGciOi.abc.def", "Bearer <redacted>"),
    ("Basic dXNlcjpwYXNz", "Basic <redacted>"),
    ("  DPoP token  ", "DPoP <redacted>"),
    ("Digest username=\"u\", response=\"r\"", "Digest <redacted>"),
    ("rawtokenwithoutscheme", "<redacted>"),
    ("Bearer", "<redacted>"),
    ("abc/def+ghi== more", "<redacted>"),
    ("", "<redacted>")
  ])
  func authorizationScheme(value: String, expected: String) throws {
    #expect(try line("Authorization", value) == "Authorization: \(expected)")
    #expect(try line("Proxy-Authorization", value) == "Proxy-Authorization: \(expected)")
  }

  @Test("Other credential fields are replaced whole, even with a space")
  func otherCredentialsWhole() throws {
    #expect(try line("DPoP", "eyJ abc") == "DPoP: <redacted>")
    #expect(try line("X-Auth-Token", "Bearer abc") == "X-Auth-Token: <redacted>")
  }

  @Test("Cookie keeps cookie names", arguments: [
    ("session=abc; theme=dark", "session=<redacted>; theme=<redacted>"),
    ("a=1;b=2", "a=<redacted>; b=<redacted>"),
    ("a=1; junk; =x", "a=<redacted>; <redacted>; <redacted>"),
    ("novalue", "<redacted>")
  ])
  func cookieNames(value: String, expected: String) throws {
    #expect(try line("Cookie", value) == "Cookie: \(expected)")
  }

  @Test("Set-Cookie keeps only the first cookie's name", arguments: [
    ("session=abc; Path=/; Secure; HttpOnly", "session=<redacted>"),
    ("session=abc; Expires=Wed, 21 Oct 2026 07:28:00 GMT, other=secret; Path=/", "session=<redacted>"),
    ("garbage", "<redacted>")
  ])
  func setCookieName(value: String, expected: String) throws {
    let description = try line("Set-Cookie", value)
    #expect(description == "Set-Cookie: \(expected)")
    #expect(!description.contains("secret") && !description.contains("abc"))
  }

  @Test("URL-valued fields lose query values and other secrets", arguments: [
    ("Location", "https://app.example.com/callback?code=SECRET&state=xyz", "https://app.example.com/callback?code&state"),
    ("Location", "/login;jsessionid=SECRET?next=%2Fhome", "/login;jsessionid?next"),
    ("Location", "https://user:SECRET@example.com/#access_token=SECRET", "https://example.com/"),
    ("Content-Location", "/items/1?sig=SECRET", "/items/1?sig"),
    ("Referer", "https://example.com/reset?token=SECRET", "https://example.com/reset?token"),
    ("Location", "https://example.com/plain", "https://example.com/plain"),
    ("Location", "http://[bad?token=SECRET", "<redacted>")
  ])
  func urlValuedFields(name: String, value: String, expected: String) throws {
    #expect(try line(name, value) == "\(name): \(expected)")
  }

  @Test("A loosely formed URL never shows its query values")
  func looseURL() throws {
    // Some Foundation versions percent-encode the spaces and parse this; others reject it.
    #expect(try !line("Location", "not a url?token=SECRET").contains("SECRET"))
  }

  @Test("Link targets lose query values; parameters are kept", arguments: [
    (#"<https://api.example.com/items?cursor=SECRET>; rel="next""#, #"<https://api.example.com/items?cursor>; rel="next""#),
    (#"<https://a.example/?p=1>; rel="prev", <https://a.example/?p=3>; rel="next""#,
     #"<https://a.example/?p>; rel="prev", <https://a.example/?p>; rel="next""#),
    ("<https://a.example/?token=SECRET", "<<redacted>>"),
    (#"rel="none""#, #"rel="none""#)
  ])
  func linkTargets(value: String, expected: String) throws {
    #expect(try line("Link", value) == "Link: \(expected)")
  }

  @Test("A field in redacting: is replaced whole, even when it holds a URL")
  func explicitNamesWin() {
    let fields: HTTPFields = [.location: "https://example.com/?a=1"]
    #expect(fields.redactedDescription(redacting: [.location]) == "Location: <redacted>")
  }

  // MARK: URL, URLRequest and responses

  @Test("URL.redactedDescription matches the request description")
  func urlDescription() throws {
    let url = try #require(URL(string: "https://user:pw@api.example.com/v1/items;sid=SECRET?token=SECRET#frag"))
    #expect(url.redactedDescription == "https://api.example.com/v1/items;sid?token")
    #expect(url.redactedDescription(includingPath: false) == "https://api.example.com/<redacted>?token")
    let relative = try #require(URL(string: "/callback?code=SECRET"))
    #expect(relative.redactedDescription == "/callback?code")
    #expect(relative.redactedDescription(includingPath: false) == "<redacted>?code")
  }

  @Test("URLRequest.redactedDescription is the method and redacted URL")
  func urlRequestDescription() throws {
    var request = URLRequest(url: try #require(URL(string: "https://api.example.com/reset/SECRET?token=SECRET")))
    request.httpMethod = "POST"
    request.setValue("Bearer SECRET", forHTTPHeaderField: "Authorization")
    #expect(request.redactedDescription == "POST https://api.example.com/reset/SECRET?token")
    #expect(request.redactedDescription(includingPath: false) == "POST https://api.example.com/<redacted>?token")
    #expect(!request.redactedDescription.contains("Bearer"))
    #expect(request.httpRequest?.headerFields.redactedDescription() == "Authorization: Bearer <redacted>")
  }

  @Test("HTTPClientResponse.redactedDescription is the status and the request")
  func responseDescription() {
    let request = HTTPRequest(method: .get, scheme: "https", authority: "api.example.com", path: "/v1/items/SECRET?page=2")
    let response = HTTPClientResponse(request: request, response: HTTPResponse(status: .notFound),
                                      responseData: Data("token=SECRET".utf8))
    #expect(response.redactedDescription == "404 GET https://api.example.com/v1/items/SECRET?page")
    #expect(response.redactedDescription(includingPath: false) == "404 GET https://api.example.com/<redacted>?page")
  }
}
