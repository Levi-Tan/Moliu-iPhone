import Foundation

private func check(_ condition: @autoclosure () -> Bool, _ message: String) throws {
    if !condition() { throw NSError(domain: "SmokeCheck", code: 1, userInfo: [NSLocalizedDescriptionKey: message]) }
}
private final class MockProtocol: URLProtocol {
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

@main struct SmokeCheck {
    @MainActor static func main() async throws {
        let url = try MemosClient.serverURL("https://example.com/notes/")
        try check(url.absoluteString == "https://example.com/notes", "Subpath normalization")
        for bad in ["example.com", "file:///tmp/file", "https://user:pass@example.com", "https://example.com/?token=a"] {
            do { _ = try MemosClient.serverURL(bad); throw NSError(domain: "Accepted invalid server", code: 1) }
            catch ClientError.invalidServer {} // Other errors remain failures.
        }
        let memo = Memo(name: "memos/a", content: "#日常/灵感\n#阅读 #阅读\nhttps://a/#ignore", createTime: "2026-11-29T02:01:00.123Z")
        try check(memo.extractedTags == ["日常/灵感", "阅读"], "Tags and duplicate removal")
        try check(memo.date != .distantPast, "Fractional date")
        try check(Memo.parseDate("2026-11-29T02:01:00Z") != nil, "Plain ISO date")
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [MockProtocol.self]
        let account = Account(server: url, api: "/api", token: "initial", passwordSession: true, user: MemosUser(name: "users/1"), cookies: [])
        let client = MemosClient(account: account, configuration: config)
        var calls = 0
        MockProtocol.handler = { request in
            calls += 1
            if request.url!.path.hasSuffix("/RefreshToken") { return (200, ["accessToken": "renewed"]) }
            if request.value(forHTTPHeaderField: "Authorization") == "Bearer initial" { return (401, ["message": "expired"]) }
            try check(request.value(forHTTPHeaderField: "Authorization") == "Bearer renewed", "Token refresh")
            return (200, ["user": ["name": "users/1"]])
        }
        let user = try await client.currentUser()
        try check(user.name == "users/1" && calls == 3, "401 refresh exactly once")
        let concurrent = MemosClient(account: account, configuration: config)
        let counterLock = NSLock()
        var refreshCount = 0
        MockProtocol.handler = { request in
            counterLock.lock(); defer { counterLock.unlock() }
            if request.url!.path.hasSuffix("/RefreshToken") {
                refreshCount += 1
                return (200, ["accessToken": "renewed"])
            }
            if request.value(forHTTPHeaderField: "Authorization") == "Bearer initial" { return (401, ["message": "expired"]) }
            return (200, ["user": ["name": "users/1"]])
        }
        async let first = concurrent.currentUser()
        async let second = concurrent.currentUser()
        _ = try await (first, second)
        try check(refreshCount == 1, "Concurrent expired requests share one refresh")
        MockProtocol.handler = { request in
            try check(request.url?.path == "/notes/api/memos", "Subpath preserved")
            let query = URLComponents(url: request.url!, resolvingAgainstBaseURL: false)!.queryItems!
            try check(query.first { $0.name == "pageToken" }?.value == "page-two", "Page cursor preserved")
            return (200, ["memos": [["name": "memos/a", "content": "mine", "creator": "users/1"], ["name": "memos/b", "content": "other", "creator": "users/2"]], "nextPageToken": "page-three"])
        }
        let page = try await client.list(pageToken: "page-two")
        try check(page.memos.count == 1 && page.next == "page-three", "Account isolation and pagination")
        let pending = PendingMemo(content: "offline")
        MockProtocol.handler = { request in
            if request.httpMethod == "POST" {
                let id = URLComponents(url: request.url!, resolvingAgainstBaseURL: false)?.queryItems?.first { $0.name == "memoId" }?.value
                try check(id == pending.id, "Stable memo ID on retry")
                return (409, ["message": "exists"])
            }
            return (200, ["name": "memos/" + pending.id, "content": pending.content, "creator": "users/1"])
        }
        let recovered = try await client.create(pending)
        try check(recovered.content == pending.content, "Recover already committed write")
        print("PASS: URL validation, subpaths, tags, dates, serial/concurrent token refresh, account isolation, pagination, safe write retry")

        let env = ProcessInfo.processInfo.environment
        if let server = env["MOLIU_TEST_SERVER"], let username = env["MOLIU_TEST_USERNAME"], let password = env["MOLIU_TEST_PASSWORD"] {
            let signedIn = try await MemosClient.login(server: server, username: username, password: password, token: "", useToken: false)
            var restored = try JSONDecoder().decode(Account.self, from: JSONEncoder().encode(signedIn.account))
            restored.token = "expired-token-probe"
            let live = MemosClient(account: restored)
            let restoredUser = try await live.currentUser()
            try check(restoredUser.name == signedIn.account.user.name, "Live persisted session and refresh cookie")
            let page = try await live.list()
            print("PASS: live password login, API detection (\(live.account.api)), authenticated list (\(page.memos.count) records in first page)")
            print("PASS: live session restore and refresh after expired access token")
            // Read-only by default. Enable the temporary CRUD probe explicitly.
            if env["MOLIU_TEST_WRITE"] == "1" {
                let photos = try env["MOLIU_TEST_PHOTO"].map { [PendingPhoto(data: try Data(contentsOf: URL(fileURLWithPath: $0)))] } ?? []
                let item = PendingMemo(content: "墨流连接测试 · 临时记录，将自动删除。\n#墨流测试", photos: photos)
                let created = try await live.create(item)
                do {
                    if !photos.isEmpty {
                        guard let attachment = created.attachments?.first else { throw ClientError.invalidResponse }
                        let data = try await live.download(attachment)
                        try check(!data.isEmpty, "Live private attachment download")
                        print("PASS: live photo chunk upload, attachment association, authenticated download")
                    }
                    let retry = try await live.create(item)
                    try check(retry.name == created.name, "Live idempotent create")
                    let updated = try await live.update(created, content: item.content + "\n同步正常。", pinned: true)
                    try check(updated.pinned == true && updated.content.contains("同步正常"), "Live update and pin")
                    try await live.delete(updated)
                    print("PASS: live private create, update, pin, idempotent retry, delete; temporary test note removed")
                } catch {
                    try? await live.delete(created)
                    throw error
                }
            }
        }
    }
}
