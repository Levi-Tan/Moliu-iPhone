import Foundation

/// A separate cookie jar per client prevents credentials leaking between instances.
@MainActor public final class MemosClient {
    public var account: Account
    public var credentialsChanged: ((Account) -> Void)?
    private let session: URLSession
    private let cookieStorage: HTTPCookieStorage?
    private var renewal: Task<String, Error>?

    public init(account: Account, configuration: URLSessionConfiguration = .ephemeral) {
        self.account = account
        configuration.timeoutIntervalForRequest = 25
        configuration.httpShouldSetCookies = true
        cookieStorage = configuration.httpCookieStorage
        session = URLSession(configuration: configuration)
        account.cookies.compactMap(\.cookie).forEach { cookieStorage?.setCookie($0) }
    }

    public static func serverURL(_ text: String) throws -> URL {
        guard var parts = URLComponents(string: text.trimmingCharacters(in: .whitespacesAndNewlines)),
              ["https", "http"].contains(parts.scheme?.lowercased() ?? ""),
              parts.host != nil, parts.user == nil, parts.password == nil,
              parts.query == nil, parts.fragment == nil else { throw ClientError.invalidServer }
        parts.path = parts.path.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        if !parts.path.isEmpty { parts.path = "/" + parts.path }
        guard let url = parts.url else { throw ClientError.invalidServer }
        return url
    }

    public static func login(server: String, username: String, password: String, token: String, useToken: Bool, apiPreference: String = "auto") async throws -> MemosClient {
        let url = try serverURL(server)
        let bases = apiPreference == "auto" ? ["/api/v1", "/api"] : [apiPreference]
        var lastError: Error = ClientError.unsupported
        for base in bases {
            let account = Account(server: url, api: base, token: useToken ? token.trimmingCharacters(in: .whitespacesAndNewlines) : "", passwordSession: !useToken, user: MemosUser(name: ""), cookies: [])
            let client = MemosClient(account: account)
            do {
                if useToken {
                    client.account.user = try await client.currentUser()
                } else {
                    let modern: [String: Any] = ["passwordCredentials": ["username": username, "password": password]]
                    let attempts: [(String, [String: Any])] = base == "/api" ? [("/auth/signin", modern)] : [
                        ("/auth/sessions", modern), ("/auth/signin", modern),
                        ("/auth/signin", ["username": username, "password": password, "neverExpire": true])
                    ]
                    var signedIn = false
                    for (path, body) in attempts {
                        do {
                            let data = try await client.request(path, method: "POST", body: body, refresh: false)
                            let response = try JSONSerialization.jsonObject(with: data) as? [String: Any] ?? [:]
                            if let accessToken = response["accessToken"] as? String { client.account.token = accessToken }
                            if let user = response["user"] {
                                client.account.user = try JSONDecoder().decode(MemosUser.self, from: JSONSerialization.data(withJSONObject: user))
                            } else {
                                client.account.user = try JSONDecoder().decode(MemosUser.self, from: data)
                            }
                            signedIn = true; break
                        } catch let error as ClientError {
                            // Only try another schema when the route/body is unsupported.
                            if case .http(let code, _) = error, [400, 404, 405, 410, 501].contains(code) { lastError = error; continue }
                            throw error
                        }
                    }
                    guard signedIn else { throw lastError }
                }
                guard !client.account.user.name.isEmpty else { throw ClientError.invalidResponse }
                client.captureCookies()
                return client
            } catch let error as ClientError {
                lastError = error
                if case .http(let code, _) = error, [404, 405, 410, 501].contains(code) { continue }
                throw error
            }
        }
        throw lastError
    }

    public func currentUser() async throws -> MemosUser {
        let paths: [(String, String)] = account.api == "/api" ? [("/auth/me", "GET")] : [
            ("/auth/sessions/current", "GET"), ("/auth/status", "POST"), ("/auth/me", "GET")
        ]
        for (path, method) in paths {
            do {
                let data = try await request(path, method: method, body: method == "POST" ? [:] : nil)
                if let object = try JSONSerialization.jsonObject(with: data) as? [String: Any], let user = object["user"] {
                    return try JSONDecoder().decode(MemosUser.self, from: JSONSerialization.data(withJSONObject: user))
                }
                return try JSONDecoder().decode(MemosUser.self, from: data)
            } catch let error as ClientError {
                if case .http(let code, _) = error, [404, 405, 410, 501].contains(code) { continue }
                throw error
            }
        }
        throw ClientError.unsupported
    }

    /// Read the same account setting the web composer uses. Never infer PUBLIC from an unknown value.
    public func defaultVisibility() async throws -> String {
        let data = try await request("/" + account.user.name + "/settings/GENERAL")
        struct Setting: Decodable {
            struct General: Decodable { var memoVisibility: String? }
            var generalSetting: General?
        }
        let setting = try JSONDecoder().decode(Setting.self, from: data)
        let value = setting.generalSetting?.memoVisibility ?? "PRIVATE"
        return ["PRIVATE", "PROTECTED", "PUBLIC"].contains(value) ? value : "PRIVATE"
    }

    public func listSpaces() async throws -> [MemosSpace] {
        guard account.api == "/api" else { return [] }
        do {
            let data = try await request("/spaces", query: [URLQueryItem(name: "pageSize", value: "50")])
            struct Page: Decodable { var spaces: [MemosSpace]? }
            return try JSONDecoder().decode(Page.self, from: data).spaces ?? []
        } catch let error as ClientError {
            if case .http(let code, _) = error, [404, 405, 501].contains(code) { return [] }
            throw error
        }
    }

    public func createSpace(title: String, description: String = "") async throws -> MemosSpace {
        guard account.api == "/api" else { throw ClientError.unsupported }
        let data = try await request("/spaces", method: "POST", body: ["title": title, "description": description])
        return try JSONDecoder().decode(MemosSpace.self, from: data)
    }

    public func list(pageToken: String = "", state: String = "NORMAL", space: String? = nil) async throws -> (memos: [Memo], next: String) {
        let user = account.user.name.split(separator: "/").last.map(String.init) ?? ""
        // creator_id is used by the stable /api/v1 filter grammar.
        let filter: String
        if account.api == "/api/v1" {
            filter = "creator_id == \(user)"
        } else if let space, !space.isEmpty {
            filter = "space == \"\(space)\" && parent == null"
        } else {
            filter = "creator == \"\(account.user.name)\" && parent == null"
        }
        let data = try await request("/memos", query: [URLQueryItem(name: "pageSize", value: "100"), URLQueryItem(name: "pageToken", value: pageToken), URLQueryItem(name: "state", value: state), URLQueryItem(name: "filter", value: filter)])
        struct Page: Decodable { var memos: [Memo]?; var nextPageToken: String? }
        let page = try JSONDecoder().decode(Page.self, from: data)
        let items = (page.memos ?? []).filter { memo in
            let stateMatches = state == "ARCHIVED" ? memo.state == "ARCHIVED" : memo.state != "ARCHIVED"
            if let space, !space.isEmpty { return memo.space == space && stateMatches }
            return memo.creator == account.user.name && stateMatches
        }
        return (items, page.nextPageToken ?? "")
    }

    public func create(_ pending: PendingMemo) async throws -> Memo {
        // A stable client ID makes retrying a timed-out write safe.
        var created: Memo
        var body: [String: Any] = ["content": pending.content, "visibility": pending.visibility ?? "PRIVATE"]
        if let space = pending.space, !space.isEmpty { body["space"] = space }
        do {
            let data = try await request("/memos", method: "POST", body: body, query: [URLQueryItem(name: "memoId", value: pending.id)])
            created = try JSONDecoder().decode(Memo.self, from: data)
        } catch {
            let original = error
            if let data = try? await request("/memos/\(pending.id)"), let memo = try? JSONDecoder().decode(Memo.self, from: data), memo.content == pending.content, memo.creator == account.user.name { created = memo }
            else { throw original }
        }
        for photo in pending.photos ?? [] { try await upload(photo, memo: created.name) }
        if !(pending.photos ?? []).isEmpty {
            created = try JSONDecoder().decode(Memo.self, from: await request("/" + created.name))
        }
        return created
    }

    private func upload(_ photo: PendingPhoto, memo: String) async throws {
        if let data = try? await request("/attachments/" + photo.id),
           let existing = try? JSONDecoder().decode(MemoAttachment.self, from: data), existing.memo == memo { return }
        let metadata: [String: Any] = ["filename": "\(photo.id).jpg", "type": "image/jpeg", "memo": memo]
        if account.api == "/api/v1" {
            var body = metadata; body["content"] = photo.data.base64EncodedString()
            _ = try await request("/attachments", method: "POST", body: body, query: [URLQueryItem(name: "attachmentId", value: photo.id)])
            return
        }
        struct Upload: Decodable { var uploadId: String?; var maxChunkSize: Int? }
        let start = try await request("/attachments:upload", method: "POST", body: ["spec": ["attachment": metadata, "attachmentId": photo.id, "totalSize": String(photo.data.count)], "writeOffset": "0"])
        let upload = try JSONDecoder().decode(Upload.self, from: start)
        guard let id = upload.uploadId, let size = upload.maxChunkSize, size > 0 else { throw ClientError.invalidResponse }
        var offset = 0
        while offset < photo.data.count {
            let end = min(offset + size, photo.data.count)
            _ = try await request("/attachments:upload", method: "POST", body: ["uploadId": id, "writeOffset": String(offset), "data": photo.data.subdata(in: offset..<end).base64EncodedString(), "finishWrite": end == photo.data.count])
            offset = end
        }
    }

    public func download(_ attachment: MemoAttachment, retry: Bool = true) async throws -> Data {
        if let text = attachment.externalLink, !text.isEmpty, let url = URL(string: text), ["http", "https"].contains(url.scheme?.lowercased() ?? "") {
            let (data, response) = try await URLSession.shared.data(from: url)
            guard let response = response as? HTTPURLResponse, (200..<300).contains(response.statusCode) else { throw ClientError.invalidResponse }
            return data
        }
        guard attachment.name.hasPrefix("attachments/"), !attachment.name.contains("..") else { throw ClientError.invalidResponse }
        let url = account.server.appendingPathComponent("file").appendingPathComponent(attachment.name).appendingPathComponent(attachment.filename)
        var request = URLRequest(url: url)
        request.setValue("Mozilla/5.0 (iPhone) Moliu/1.0", forHTTPHeaderField: "User-Agent")
        if !account.token.isEmpty { request.setValue("Bearer " + account.token, forHTTPHeaderField: "Authorization") }
        let (data, response) = try await session.data(for: request)
        guard let response = response as? HTTPURLResponse else { throw ClientError.invalidResponse }
        if response.statusCode == 401 && retry && account.passwordSession && !account.token.isEmpty {
            _ = try await currentUser()
            return try await download(attachment, retry: false)
        }
        guard (200..<300).contains(response.statusCode) else { throw ClientError.http(response.statusCode, "附件暂时无法读取") }
        return data
    }

    public func update(_ memo: Memo, content: String? = nil, pinned: Bool? = nil, state: String? = nil, visibility: String? = nil) async throws -> Memo {
        var body: [String: Any] = ["name": memo.name]
        var mask: [String] = []
        if let content { body["content"] = content; mask.append("content") }
        if let pinned { body["pinned"] = pinned; mask.append("pinned") }
        if let state { body["state"] = state; mask.append("state") }
        if let visibility { body["visibility"] = visibility; mask.append("visibility") }
        let data = try await request("/" + memo.name, method: "PATCH", body: body, query: [URLQueryItem(name: "updateMask", value: mask.joined(separator: ","))])
        return try JSONDecoder().decode(Memo.self, from: data)
    }
    public func delete(_ memo: Memo) async throws { _ = try await request("/" + memo.name, method: "DELETE") }

    public func updateProfile(username: String? = nil, displayName: String? = nil, email: String? = nil, description: String? = nil, avatarUrl: String? = nil, password: String? = nil) async throws -> MemosUser {
        var body: [String: Any] = ["name": account.user.name]
        var mask: [String] = []
        if let username { body["username"] = username; mask.append("username") }
        if let displayName { body["displayName"] = displayName; mask.append("display_name") }
        if let email { body["email"] = email; mask.append("email") }
        if let description { body["description"] = description; mask.append("description") }
        if let avatarUrl { body["avatarUrl"] = avatarUrl; mask.append("avatar_url") }
        if let password { body["password"] = password; mask.append("password") }
        guard !mask.isEmpty else { return account.user }
        let data = try await request("/" + account.user.name, method: "PATCH", body: body, query: [URLQueryItem(name: "updateMask", value: mask.joined(separator: ","))])
        let user = try JSONDecoder().decode(MemosUser.self, from: data)
        account.user = user; captureCookies(); return user
    }

    public func generalSetting() async throws -> UserGeneralSetting {
        let data = try await request("/" + account.user.name + "/settings/GENERAL")
        struct Wrapper: Decodable { var generalSetting: UserGeneralSetting? }
        return try JSONDecoder().decode(Wrapper.self, from: data).generalSetting ?? UserGeneralSetting()
    }

    public func updateGeneralSetting(memoVisibility: String? = nil, locale: String? = nil, theme: String? = nil) async throws -> UserGeneralSetting {
        var general: [String: Any] = [:]
        if let memoVisibility { general["memoVisibility"] = memoVisibility }
        if let locale { general["locale"] = locale }
        if let theme { general["theme"] = theme }
        let settingName = account.user.name + "/settings/GENERAL"
        let body: [String: Any] = ["name": settingName, "generalSetting": general]
        let data = try await request("/" + settingName, method: "PATCH", body: body, query: [URLQueryItem(name: "updateMask", value: "general_setting")])
        struct Wrapper: Decodable { var generalSetting: UserGeneralSetting? }
        return try JSONDecoder().decode(Wrapper.self, from: data).generalSetting ?? UserGeneralSetting(locale: locale, memoVisibility: memoVisibility, theme: theme)
    }

    public func listAccessTokens() async throws -> [PersonalAccessToken] {
        let data = try await request("/" + account.user.name + "/personalAccessTokens")
        struct Response: Decodable { var personalAccessTokens: [PersonalAccessToken]? }
        return try JSONDecoder().decode(Response.self, from: data).personalAccessTokens ?? []
    }

    public func createAccessToken(description: String, expiresInDays: Int) async throws -> (token: String, item: PersonalAccessToken?) {
        var body: [String: Any] = ["description": description]
        if expiresInDays > 0 { body["expiresInDays"] = expiresInDays }
        let data = try await request("/" + account.user.name + "/personalAccessTokens", method: "POST", body: body)
        struct Response: Decodable { var personalAccessToken: PersonalAccessToken?; var token: String? }
        let decoded = try JSONDecoder().decode(Response.self, from: data)
        guard let token = decoded.token, !token.isEmpty else { throw ClientError.invalidResponse }
        return (token, decoded.personalAccessToken)
    }

    public func deleteAccessToken(name: String) async throws {
        _ = try await request("/" + name, method: "DELETE")
    }

    public func listWebhooks() async throws -> [UserWebhook] {
        let data = try await request("/" + account.user.name + "/webhooks")
        struct Response: Decodable { var webhooks: [UserWebhook]? }
        return try JSONDecoder().decode(Response.self, from: data).webhooks ?? []
    }

    public func createWebhook(displayName: String, url: String) async throws -> UserWebhook {
        let data = try await request("/" + account.user.name + "/webhooks", method: "POST", body: ["displayName": displayName, "url": url])
        return try JSONDecoder().decode(UserWebhook.self, from: data)
    }

    public func deleteWebhook(name: String) async throws {
        _ = try await request("/" + name, method: "DELETE")
    }

    public func avatarData(retry: Bool = true) async throws -> Data {
        guard let text = account.user.avatarUrl, !text.isEmpty else { throw ClientError.invalidResponse }
        if text.hasPrefix("data:image/"), text.utf8.count <= 8 * 1024 * 1024,
           let comma = text.firstIndex(of: ","), text[..<comma].hasSuffix(";base64"),
           let data = Data(base64Encoded: String(text[text.index(after: comma)...])) { return data }
        guard
              let url = URL(string: text, relativeTo: account.server)?.absoluteURL,
              ["https", "http"].contains(url.scheme?.lowercased() ?? "") else { throw ClientError.invalidResponse }
        var request = URLRequest(url: url)
        request.setValue("Mozilla/5.0 Moliu/1.1", forHTTPHeaderField: "User-Agent")
        // Never forward a Memos credential to an external avatar host.
        let sameOrigin = url.host == account.server.host && url.port == account.server.port && url.scheme == account.server.scheme
        if sameOrigin && !account.token.isEmpty {
            request.setValue("Bearer " + account.token, forHTTPHeaderField: "Authorization")
        }
        let (data, response) = try await session.data(for: request)
        if let response = response as? HTTPURLResponse, response.statusCode == 401 && sameOrigin && retry && account.passwordSession {
            _ = try await currentUser()
            return try await avatarData(retry: false)
        }
        guard let response = response as? HTTPURLResponse, (200..<300).contains(response.statusCode) else { throw ClientError.invalidResponse }
        return data
    }

    private func captureCookies() {
        account.cookies = (cookieStorage?.cookies ?? []).map(StoredCookie.init)
        credentialsChanged?(account)
    }

    private func renewAccessToken() async throws {
        if let renewal { account.token = try await renewal.value; return }
        let task = Task { @MainActor in
            let data = try await self.request("/auth/refresh", method: "POST", body: [:], refresh: false)
            guard let object = try JSONSerialization.jsonObject(with: data) as? [String: Any], let token = object["accessToken"] as? String else { throw ClientError.invalidResponse }
            return token
        }
        renewal = task
        defer { renewal = nil }
        account.token = try await task.value
        captureCookies()
    }

    public func request(_ path: String, method: String = "GET", body: [String: Any]? = nil, query: [URLQueryItem] = [], refresh: Bool = true) async throws -> Data {
        guard var components = URLComponents(url: account.server, resolvingAgainstBaseURL: false) else { throw ClientError.invalidServer }
        // The 26.x REST gateway does not consistently forward Set-Cookie.
        // Connect unary JSON preserves the refresh cookie on authentication RPCs.
        let authRPCs = ["/auth/signin": "SignIn", "/auth/refresh": "RefreshToken", "/auth/me": "GetCurrentUser"]
        let rpc = account.api == "/api" && account.passwordSession ? authRPCs[path] : nil
        components.path += rpc.map { "/memos.api.AuthService/" + $0 } ?? (account.api + path)
        components.queryItems = query.isEmpty ? nil : query
        guard let url = components.url else { throw ClientError.invalidServer }
        var request = URLRequest(url: url)
        request.httpMethod = rpc == nil ? method : "POST"
        if path.hasPrefix("/ai:") { request.timeoutInterval = 90 }
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        request.setValue("Mozilla/5.0 (iPhone) Moliu/1.0", forHTTPHeaderField: "User-Agent")
        if !account.token.isEmpty { request.setValue("Bearer " + account.token, forHTTPHeaderField: "Authorization") }
        if rpc != nil { request.setValue("1", forHTTPHeaderField: "Connect-Protocol-Version") }
        if let body = body ?? (rpc == nil ? nil : [:]) {
            request.httpBody = try JSONSerialization.data(withJSONObject: body)
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        }
        let (data, response) = try await session.data(for: request)
        guard let response = response as? HTTPURLResponse else { throw ClientError.invalidResponse }
        captureCookies()
        if response.statusCode == 401 && refresh && account.passwordSession && !account.token.isEmpty {
            if request.value(forHTTPHeaderField: "Authorization") == "Bearer " + account.token {
                try await renewAccessToken()
            }
            return try await self.request(path, method: method, body: body, query: query, refresh: false)
        }
        guard (200..<300).contains(response.statusCode) else {
            let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any]
            throw ClientError.http(response.statusCode, object?["message"] as? String ?? HTTPURLResponse.localizedString(forStatusCode: response.statusCode))
        }
        if !data.isEmpty && !(response.mimeType?.contains("json") ?? false) { throw ClientError.http(404, "该路径未返回 JSON API 数据") }
        return data
    }
}
