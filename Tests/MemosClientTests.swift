import XCTest
@testable import MoliuCore

final class MockURLProtocol: URLProtocol {
    static var handler: ((URLRequest) throws -> (Int, [String: Any]))?
    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func startLoading() {
        do {
            let (code, body) = try Self.handler!(request)
            let response = HTTPURLResponse(url: request.url!, statusCode: code, httpVersion: nil, headerFields: ["Content-Type": "application/json"])!
            client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
            client?.urlProtocol(self, didLoad: try JSONSerialization.data(withJSONObject: body))
            client?.urlProtocolDidFinishLoading(self)
        } catch { client?.urlProtocol(self, didFailWithError: error) }
    }
    override func stopLoading() {}
}

final class MemosClientTests: XCTestCase {
    @MainActor private func client(api: String = "/api", password: Bool = false) -> MemosClient {
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [MockURLProtocol.self]
        return MemosClient(account: Account(server: URL(string: "https://example.com/notes")!, api: api, token: "test-token", passwordSession: password, user: MemosUser(name: "users/1"), cookies: []), configuration: config)
    }
    @MainActor func testServerValidationAndSubpath() async throws {
        XCTAssertEqual(try MemosClient.serverURL("https://example.com/notes/").absoluteString, "https://example.com/notes")
    }
    @MainActor func testURLValidation() async throws {
        for bad in ["example.com", "file:///tmp/x", "https://user:password@example.com", "https://example.com/?token=x"] {
            XCTAssertThrowsError(try MemosClient.serverURL(bad))
        }
    }
    func testTagsAndFractionalTime() throws {
        let memo = Memo(name: "memos/a", content: "#日常/灵感 想法\n#阅读 #阅读\nhttps://x.test/#anchor", createTime: "2026-11-29T02:01:00.123Z")
        XCTAssertEqual(memo.extractedTags, ["日常/灵感", "阅读"])
        XCTAssertNotEqual(memo.date, .distantPast)
        XCTAssertNotNil(Memo.parseDate("2026-11-29T02:01:00Z"))
    }
    func testCancellationClassificationDoesNotHideFailures() {
        XCTAssertTrue(RequestFailure.isCancellation(CancellationError()))
        XCTAssertTrue(RequestFailure.isCancellation(URLError(.cancelled)))
        XCTAssertTrue(RequestFailure.isCancellation(NSError(domain: NSURLErrorDomain, code: -999)))
        XCTAssertFalse(RequestFailure.isCancellation(URLError(.timedOut)))
        XCTAssertFalse(RequestFailure.isCancellation(URLError(.notConnectedToInternet)))
        XCTAssertFalse(RequestFailure.isCancellation(ClientError.http(401, "expired")))
    }
    @MainActor func testServerVisibilityAndUnknownFallback() async throws {
        let client = client()
        for value in ["PUBLIC", "PROTECTED", "PRIVATE", "SPACE", "unexpected"] {
            MockURLProtocol.handler = { request in
                XCTAssertEqual(request.url?.path, "/notes/api/users/1/settings/GENERAL")
                return (200, ["generalSetting": ["memoVisibility": value]])
            }
            let actual = try await client.defaultVisibility()
            XCTAssertEqual(actual, ["PUBLIC", "PROTECTED", "PRIVATE"].contains(value) ? value : "PRIVATE")
        }
    }
    @MainActor func testOnlyOwnMemosAndPagination() async throws {
        let client = client()
        MockURLProtocol.handler = { request in
            XCTAssertEqual(request.url?.path, "/notes/api/memos")
            XCTAssertEqual(request.value(forHTTPHeaderField: "Authorization"), "Bearer test-token")
            let items = URLComponents(url: request.url!, resolvingAgainstBaseURL: false)!.queryItems!
            XCTAssertEqual(items.first { $0.name == "pageToken" }?.value, "next-one")
            XCTAssertTrue(items.first { $0.name == "filter" }!.value!.contains("parent == null"))
            return (200, ["memos": [["name": "memos/a", "content": "mine", "creator": "users/1"], ["name": "memos/b", "content": "other", "creator": "users/2"]], "nextPageToken": "next-two"])
        }
        let page = try await client.list(pageToken: "next-one")
        XCTAssertEqual(page.memos.map(\.content), ["mine"])
        XCTAssertEqual(page.next, "next-two")
    }
    @MainActor func testRetryUsesStableMemoID() async throws {
        let client = client()
        let pending = PendingMemo(content: "offline thought")
        MockURLProtocol.handler = { request in
            if request.httpMethod == "POST" {
                let id = URLComponents(url: request.url!, resolvingAgainstBaseURL: false)?.queryItems?.first { $0.name == "memoId" }?.value
                XCTAssertEqual(id, pending.id)
                return (409, ["message": "already exists"])
            }
            XCTAssertEqual(request.url?.lastPathComponent, pending.id)
            return (200, ["name": "memos/" + pending.id, "content": pending.content, "creator": "users/1"])
        }
        let memo = try await client.create(pending)
        XCTAssertEqual(memo.content, pending.content)
    }
    @MainActor func testRefreshAndRetryAfterExpiry() async throws {
        let client = client(password: true)
        var calls = 0
        MockURLProtocol.handler = { request in
            calls += 1
            if request.url!.path.hasSuffix("/RefreshToken") { return (200, ["accessToken": "renewed"]) }
            if request.value(forHTTPHeaderField: "Authorization") == "Bearer test-token" { return (401, ["message": "expired"]) }
            XCTAssertEqual(request.value(forHTTPHeaderField: "Authorization"), "Bearer renewed")
            return (200, ["user": ["name": "users/1", "username": "me"]])
        }
        let user = try await client.currentUser()
        XCTAssertEqual(user.name, "users/1")
        XCTAssertEqual(calls, 3)
    }
    @MainActor func testPATDoesNotAttemptRefresh() async throws {
        let client = client()
        var calls = 0
        MockURLProtocol.handler = { _ in calls += 1; return (401, ["message": "expired"]) }
        do { _ = try await client.currentUser(); XCTFail("Expected unauthorized") }
        catch { XCTAssertEqual(calls, 1) }
    }
    @MainActor func testUpdateMask() async throws {
        let client = client()
        MockURLProtocol.handler = { request in
            XCTAssertEqual(request.httpMethod, "PATCH")
            XCTAssertEqual(URLComponents(url: request.url!, resolvingAgainstBaseURL: false)?.queryItems?.first?.value, "pinned")
            return (200, ["name": "memos/a", "content": "original", "pinned": true])
        }
        let memo = try await client.update(Memo(name: "memos/a", content: "original"), pinned: true)
        XCTAssertEqual(memo.pinned, true)
    }
    func testInsightRejectsFabricatedAndDuplicateEvidence() throws {
        let good = Data(#"{"summary":"回顾","conflicts":[{"title":"差异","detail":"请复核","memoNames":["memos/a","memos/b"],"confidence":"low"}],"actions":[]}"#.utf8)
        let report = try JSONDecoder().decode(InsightReport.self, from: good)
        XCTAssertNoThrow(try report.validated(against: ["memos/a", "memos/b"]))
        XCTAssertThrowsError(try report.validated(against: ["memos/a"]))
        let duplicate = Data(String(decoding: good, as: UTF8.self).replacingOccurrences(of: "memos/b", with: "memos/a").utf8)
        XCTAssertThrowsError(try JSONDecoder().decode(InsightReport.self, from: duplicate).validated(against: ["memos/a"]))
    }
    @MainActor func testExternalAvatarDoesNotReceiveMemosToken() async throws {
        let client = client()
        client.account.user.avatarUrl = "https://avatar.example.net/photo.png"
        MockURLProtocol.handler = { request in
            XCTAssertNil(request.value(forHTTPHeaderField: "Authorization"))
            XCTAssertEqual(request.url?.host, "avatar.example.net")
            return (200, [:])
        }
        _ = try await client.avatarData()
    }
    @MainActor func testInlineWebAvatarIsDecodedWithoutNetwork() async throws {
        let client = client()
        client.account.user.avatarUrl = "data:image/png;base64,AAEC"
        MockURLProtocol.handler = { _ in XCTFail("Inline avatar must not use the network"); return (500, [:]) }
        let data = try await client.avatarData()
        XCTAssertEqual(data, Data([0, 1, 2]))
    }
}
