import SwiftUI
import Network
import CryptoKit

@MainActor final class MemoStore: ObservableObject {
    @Published var account: Account?
    @Published var memos: [Memo] = []
    @Published var spaces: [MemosSpace] = []
    @Published var archived: [Memo] = []
    @Published var pending: [PendingMemo] = []
    @Published var loading = false
    @Published var syncing = false
    @Published var error: String?
    @Published var lastSync: Date?
    @Published var demo = false
    @Published var defaultVisibility = "PRIVATE"
    @Published var draftVisibility: String?
    @Published var draft = ""
    @Published var draftPhotos: [PendingPhoto] = []
    @Published var cacheSizeBytes: Int64 = 0
    private var client: MemosClient?
    private let monitor = NWPathMonitor()
    private var generation = UUID()
    private let imageCache = NSCache<NSString, NSData>()
    private var activeRefreshTask: Task<Void, Never>?
    private struct Cache: Codable { var accountKey: String; var memos: [Memo]; var spaces: [MemosSpace]?; var pending: [PendingMemo]; var draft: String; var lastSync: Date?; var draftPhotos: [PendingPhoto]?; var defaultVisibility: String?; var draftVisibility: String? }
    private var cacheURL: URL? {
        guard let account else { return nil }
        let directory = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("Moliu", isDirectory: true)
        let encoded = SHA256.hash(data: Data(account.key.utf8)).map { String(format: "%02x", $0) }.joined()
        return directory.appendingPathComponent(encoded + ".json")
    }
    init() {
        do { if let account = try Vault.load() { activate(MemosClient(account: account)) } }
        catch { self.error = error.localizedDescription }
        monitor.pathUpdateHandler = { [weak self] path in
            if path.status == .satisfied { Task { @MainActor in await self?.refresh() } }
        }
        monitor.start(queue: DispatchQueue(label: "app.moliu.network"))
        imageCache.totalCostLimit = 32 * 1024 * 1024
        Task { await refreshCacheSize() }
    }
    deinit { monitor.cancel() }

    func activate(_ client: MemosClient) {
        generation = UUID(); self.client = client; account = client.account; demo = false
        archived = []; imageCache.removeAllObjects()
        defaultVisibility = "PRIVATE"; draftVisibility = nil
        memos = []; spaces = []; pending = []; draft = ""; draftPhotos = []; lastSync = nil
        if let url = cacheURL, let data = try? Data(contentsOf: url) {
            do {
                let cache = try JSONDecoder().decode(Cache.self, from: data)
                guard cache.accountKey == account?.key else { return }
                memos = cache.memos; spaces = cache.spaces ?? []; pending = cache.pending; draft = cache.draft; lastSync = cache.lastSync
                draftPhotos = cache.draftPhotos ?? []
                defaultVisibility = cache.defaultVisibility ?? "PRIVATE"
                draftVisibility = cache.draftVisibility
            } catch { self.error = "本地缓存读取失败，原文件已保留：\(error.localizedDescription)" }
        }
        let run = generation
        client.credentialsChanged = { [weak self] account in
            guard self?.generation == run else { return }
            self?.account = account
            do { try Vault.save(account) } catch { self?.error = error.localizedDescription }
        }
    }
    func login(server: String, username: String, password: String, token: String, useToken: Bool, api: String) async throws {
        let client = try await MemosClient.login(server: server, username: username, password: password, token: token, useToken: useToken, apiPreference: api)
        try Vault.save(client.account)
        activate(client)
        await refresh()
    }
    @discardableResult func persist() -> Bool {
        guard !demo, let url = cacheURL, let account else { return demo }
        do {
            try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            let data = try JSONEncoder().encode(Cache(accountKey: account.key, memos: memos, spaces: spaces, pending: pending, draft: draft, lastSync: lastSync, draftPhotos: draftPhotos, defaultVisibility: defaultVisibility, draftVisibility: draftVisibility))
            try data.write(to: url, options: [.atomic, .completeFileProtection])
            return true
        } catch { self.error = "无法保存到本机，请保留编辑器中的文字：\(error.localizedDescription)"; return false }
    }
    func saveDraft(_ text: String, visibility: String? = nil) { draft = text; draftVisibility = visibility; _ = persist() }
    func saveDraftPhotos(_ photos: [PendingPhoto]) { draftPhotos = photos; _ = persist() }
    func refresh() async {
        if let activeRefreshTask {
            await activeRefreshTask.value
            return
        }
        guard !syncing, let client, !demo else { return }
        let run = generation
        let task = Task { @MainActor [weak self] in
            guard let self else { return }
            self.loading = true
            defer {
                if self.generation == run { self.loading = false }
                self.activeRefreshTask = nil
            }
            do {
                try await self.flush(client: client, run: run)
                guard self.generation == run else { return }

                // Fetch first page of memos, user profile, spaces, and default visibility in parallel.
                async let firstPageTask = client.list(pageToken: "")
                async let userTask = client.currentUser()
                async let spacesTask = client.listSpaces()
                async let visibilityTask = client.defaultVisibility()

                let firstPage = try await firstPageTask
                guard self.generation == run else { return }

                // Immediately show latest memos from page 1 so newly written web memos appear right away.
                if !firstPage.memos.isEmpty {
                    var merged = Dictionary(self.memos.map { ($0.name, $0) }, uniquingKeysWith: { _, new in new })
                    for item in firstPage.memos { merged[item.name] = item }
                    self.memos = merged.values.sorted { $0.date > $1.date }
                }

                if let user = try? await userTask, self.generation == run {
                    client.account.user = user; self.account = client.account
                    try? Vault.save(client.account)
                }
                if let value = try? await visibilityTask, self.generation == run {
                    self.defaultVisibility = value
                }
                if let fetchedSpaces = try? await spacesTask, self.generation == run {
                    self.spaces = fetchedSpaces
                }

                var all = firstPage.memos
                var token = firstPage.next
                var seen = Set<String>()
                while !token.isEmpty {
                    if !seen.insert(token).inserted { throw ClientError.invalidResponse }
                    let page = try await client.list(pageToken: token)
                    guard self.generation == run else { return }
                    all += page.memos; token = page.next
                }

                if !self.spaces.isEmpty {
                    let spaceNames = self.spaces.map(\.name)
                    await withTaskGroup(of: [Memo].self) { group in
                        for spaceName in spaceNames {
                            group.addTask {
                                var collected: [Memo] = []
                                var spaceToken = ""; var spaceSeen = Set<String>()
                                repeat {
                                    guard let page = try? await client.list(pageToken: spaceToken, space: spaceName) else { break }
                                    collected += page.memos; spaceToken = page.next
                                    if !spaceToken.isEmpty && !spaceSeen.insert(spaceToken).inserted { break }
                                } while !spaceToken.isEmpty
                                return collected
                            }
                        }
                        for await batch in group { all += batch }
                    }
                }

                guard self.generation == run else { return }
                self.memos = Dictionary(all.map { ($0.name, $0) }, uniquingKeysWith: { _, new in new }).values.sorted { $0.date > $1.date }
                self.lastSync = Date(); _ = self.persist()
            } catch {
                if self.generation == run && !RequestFailure.isCancellation(error) && !Task.isCancelled {
                    self.error = error.localizedDescription
                }
            }
        }
        activeRefreshTask = task
        await task.value
    }
    /// Keep the last known account default when offline or using an older server.
    func refreshDefaultVisibility() async {
        guard let client, !demo else { return }
        let run = generation
        guard let value = try? await client.defaultVisibility(), generation == run else { return }
        defaultVisibility = value; _ = persist()
    }
    func enqueue(_ content: String, photos: [PendingPhoto] = [], visibility: String = "PRIVATE", space: String? = nil, clearDraft: Bool = true) async -> Bool {
        var text = content.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty || !photos.isEmpty else { return false }
        if text.isEmpty { text = "📷" }
        let normalizedSpace = space?.isEmpty == true ? nil : space
        if demo {
            memos.insert(Memo(name: "demo/" + UUID().uuidString, content: text, createTime: ISO8601DateFormatter().string(from: Date()), visibility: visibility, space: normalizedSpace), at: 0)
            if clearDraft { draft = ""; draftPhotos = []; draftVisibility = nil }; return true
        }
        let item = PendingMemo(content: text, photos: photos, visibility: visibility, space: normalizedSpace)
        pending.append(item)
        let previousDraft = draft; let previousPhotos = draftPhotos; let previousVisibility = draftVisibility
        if clearDraft { draft = ""; draftPhotos = []; draftVisibility = nil }
        guard persist() else { pending.removeAll { $0.id == item.id }; draft = previousDraft; draftPhotos = previousPhotos; draftVisibility = previousVisibility; return false }
        Task { await syncPending() }
        return true
    }
    func syncPending() async {
        guard !loading, !syncing, let client else { return }
        let run = generation
        syncing = true
        defer { if generation == run { syncing = false } }
        do { try await flush(client: client, run: run) }
        catch { if generation == run && !RequestFailure.isCancellation(error) && !Task.isCancelled { self.error = "记录已保存在本机，尚未同步。\n" + error.localizedDescription } }
    }
    private func flush(client: MemosClient, run: UUID) async throws {
        while let item = pending.first {
            let memo = try await client.create(item)
            guard generation == run else { return }
            pending.removeAll { $0.id == item.id }
            memos.removeAll { $0.name == memo.name }; memos.insert(memo, at: 0)
            guard persist() else { throw ClientError.invalidResponse }
        }
    }
    func update(_ memo: Memo, content: String? = nil, pinned: Bool? = nil, state: String? = nil, visibility: String? = nil) async -> Bool {
        let run = generation
        do {
            var updated = memo
            if demo {
                if let content { updated.content = content }; if let pinned { updated.pinned = pinned }
                if let state { updated.state = state }; if let visibility { updated.visibility = visibility }
            }
            else { guard let client else { return false }; updated = try await client.update(memo, content: content, pinned: pinned, state: state, visibility: visibility) }
            guard generation == run else { return false }
            memos.removeAll { $0.id == memo.id }; archived.removeAll { $0.id == memo.id }
            if updated.state == "ARCHIVED" { archived.insert(updated, at: 0) }
            else { memos.append(updated); memos.sort { $0.date > $1.date } }
            _ = persist(); return true
        } catch { if generation == run && !RequestFailure.isCancellation(error) && !Task.isCancelled { self.error = error.localizedDescription }; return false }
    }
    func delete(_ memo: Memo) async {
        let run = generation
        do {
            if !demo { guard let client else { return }; try await client.delete(memo) }
            guard generation == run else { return }
            memos.removeAll { $0.id == memo.id }; _ = persist()
            archived.removeAll { $0.id == memo.id }
        } catch { if generation == run && !RequestFailure.isCancellation(error) && !Task.isCancelled { self.error = error.localizedDescription } }
    }
    func logout() {
        do { try Vault.clear() } catch { self.error = error.localizedDescription; return }
        _ = persist(); generation = UUID(); client = nil; account = nil
        memos = []; pending = []; draft = ""; draftPhotos = []; demo = false; loading = false; syncing = false; lastSync = nil
        archived = []; draftVisibility = nil; imageCache.removeAllObjects()
    }
    func startDemo() {
        generation = UUID(); demo = true; client = nil; pending = []; draft = ""; draftPhotos = []
        account = Account(server: URL(string: "https://demo.invalid")!, api: "/api/v1", token: "", passwordSession: false, user: MemosUser(name: "users/demo", username: "体验者", displayName: "记录生活的你"), cookies: [])
        let samples = ["今天散步时想到：记录不必等到想清楚。先留下一颗种子，时间会让它生长。\n\n#日常/灵感 #思考", "读到一句很喜欢的话：\n\n把注意力放在自己能够影响的事情上。\n\n#阅读 #长期主义", "让记录成为生活的呼吸。\n\n- 少一点整理的压力\n- 多一点真实的观察\n- 每天给自己留几句话\n\n#生活 #习惯", "咖啡馆靠窗的位置，阳光刚好落在书页上。这样的普通时刻，也值得被记住。\n\n#日常/片刻", "一个小想法：用提问代替结论。\n\n今天有什么让我改变了看法？\n\n#思考 #复盘"]
        let formatter = ISO8601DateFormatter()
        memos = (0..<32).map { (index: Int) -> Memo in
            let hours = Double(index * index + index)
            let date = Date().addingTimeInterval(-hours * 3600)
            let timestamp = formatter.string(from: date)
            return Memo(name: "demo/\(index)", content: samples[index % samples.count], createTime: timestamp, pinned: index == 0)
        }
    }
    var tags: [(String, Int)] {
        var counts: [String: Int] = [:]
        for memo in memos { for tag in memo.extractedTags { counts[tag, default: 0] += 1 } }
        return counts.map { ($0.key, $0.value) }.sorted { $0.0.localizedStandardCompare($1.0) == .orderedAscending }
    }
    func imageData(_ attachment: MemoAttachment) async throws -> Data {
        guard let client else { throw ClientError.invalidResponse }
        let key = (client.account.key + "|" + attachment.name) as NSString
        if let data = imageCache.object(forKey: key) { return data as Data }
        let data = try await client.download(attachment)
        guard account?.key == client.account.key else { throw CancellationError() }
        imageCache.setObject(data as NSData, forKey: key, cost: data.count)
        return data
    }
    private static var attachmentCacheDirs: [URL] {
        let caches = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0].appendingPathComponent("MoliuAttachments", isDirectory: true)
        let legacyTmp = FileManager.default.temporaryDirectory.appendingPathComponent("MoliuAttachments", isDirectory: true)
        return [caches, legacyTmp]
    }
    func attachmentFileURL(_ attachment: MemoAttachment) async throws -> URL {
        guard let client else { throw ClientError.invalidResponse }
        let safeID = attachment.name.replacingOccurrences(of: "/", with: "_")
        let safeName = attachment.filename.isEmpty ? "attachment" : URL(fileURLWithPath: attachment.filename).lastPathComponent
        let root = Self.attachmentCacheDirs[0]
        let dir = root.appendingPathComponent(safeID, isDirectory: true)
        let destination = dir.appendingPathComponent(safeName)
        if FileManager.default.fileExists(atPath: destination.path) {
            try? FileManager.default.setAttributes([.modificationDate: Date()], ofItemAtPath: destination.path)
            return destination
        }
        let data = try await client.download(attachment)
        guard account?.key == client.account.key else { throw CancellationError() }
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        try data.write(to: destination, options: .atomic)
        Task { await trimAttachmentCacheIfNeeded() }
        return destination
    }
    func refreshCacheSize() async {
        let dirs = Self.attachmentCacheDirs
        let total = await Task.detached(priority: .utility) { () -> Int64 in
            let fm = FileManager.default
            var sum: Int64 = 0
            for dir in dirs {
                guard let enumerator = fm.enumerator(at: dir, includingPropertiesForKeys: [.fileSizeKey, .isRegularFileKey]) else { continue }
                for case let url as URL in enumerator {
                    if let values = try? url.resourceValues(forKeys: [.fileSizeKey, .isRegularFileKey]),
                       values.isRegularFile == true, let size = values.fileSize {
                        sum += Int64(size)
                    }
                }
            }
            return sum
        }.value
        cacheSizeBytes = total
    }
    func clearCache() async {
        imageCache.removeAllObjects()
        let dirs = Self.attachmentCacheDirs
        await Task.detached(priority: .utility) {
            let fm = FileManager.default
            for dir in dirs { try? fm.removeItem(at: dir) }
        }.value
        cacheSizeBytes = 0
    }
    private func trimAttachmentCacheIfNeeded(limitBytes: Int64 = 150 * 1024 * 1024) async {
        let dirs = Self.attachmentCacheDirs
        let total = await Task.detached(priority: .utility) { () -> Int64 in
            let fm = FileManager.default
            var files: [(url: URL, size: Int64, date: Date)] = []
            for dir in dirs {
                guard let enumerator = fm.enumerator(at: dir, includingPropertiesForKeys: [.fileSizeKey, .contentModificationDateKey, .isRegularFileKey]) else { continue }
                for case let url as URL in enumerator {
                    if let values = try? url.resourceValues(forKeys: [.fileSizeKey, .contentModificationDateKey, .isRegularFileKey]),
                       values.isRegularFile == true {
                        files.append((url, Int64(values.fileSize ?? 0), values.contentModificationDate ?? .distantPast))
                    }
                }
            }
            var sum = files.reduce(Int64(0)) { $0 + $1.size }
            if sum > limitBytes {
                for file in files.sorted(by: { $0.date < $1.date }) {
                    guard sum > limitBytes * 8 / 10 else { break }
                    try? fm.removeItem(at: file.url)
                    sum -= file.size
                }
            }
            return max(0, sum)
        }.value
        cacheSizeBytes = total
    }
    func avatarData() async throws -> Data {
        guard let client else { throw ClientError.invalidResponse }
        let key = (client.account.key + "|avatar|" + (account?.user.avatarUrl ?? "")) as NSString
        if let data = imageCache.object(forKey: key) { return data as Data }
        let data = try await client.avatarData()
        guard account?.key == client.account.key else { throw CancellationError() }
        imageCache.setObject(data as NSData, forKey: key, cost: data.count)
        return data
    }
    func saveProfile(username: String? = nil, displayName: String? = nil, email: String? = nil, description: String? = nil, avatarUrl: String? = nil, password: String? = nil) async throws {
        guard let client else { return }
        let user = try await client.updateProfile(username: username, displayName: displayName, email: email, description: description, avatarUrl: avatarUrl, password: password)
        guard account?.key == client.account.key else { throw CancellationError() }
        if avatarUrl != nil { imageCache.removeAllObjects() }
        account?.user = user; try Vault.save(client.account)
    }
    func loadGeneralSetting() async throws -> UserGeneralSetting {
        guard let client else { return UserGeneralSetting(memoVisibility: defaultVisibility) }
        return try await client.generalSetting()
    }
    func saveGeneralSetting(memoVisibility: String?, locale: String?, theme: String?) async throws -> UserGeneralSetting {
        guard let client else { return UserGeneralSetting(locale: locale, memoVisibility: memoVisibility, theme: theme) }
        let updated = try await client.updateGeneralSetting(memoVisibility: memoVisibility, locale: locale, theme: theme)
        if let v = updated.memoVisibility, ["PRIVATE", "PROTECTED", "PUBLIC"].contains(v) {
            defaultVisibility = v
            _ = persist()
        }
        return updated
    }
    func listAccessTokens() async throws -> [PersonalAccessToken] {
        guard let client else { return [] }
        return try await client.listAccessTokens()
    }
    func createAccessToken(description: String, expiresInDays: Int) async throws -> (token: String, item: PersonalAccessToken?) {
        guard let client else { throw ClientError.invalidResponse }
        return try await client.createAccessToken(description: description, expiresInDays: expiresInDays)
    }
    func deleteAccessToken(name: String) async throws {
        guard let client else { return }
        try await client.deleteAccessToken(name: name)
    }
    func loadArchived() async throws {
        guard let client else { return }
        let run = generation
        var records: [Memo] = []; var token = ""; var seen = Set<String>()
        repeat {
            let page = try await client.list(pageToken: token, state: "ARCHIVED")
            guard run == generation else { return }
            records += page.memos; token = page.next
            if !token.isEmpty && !seen.insert(token).inserted { throw ClientError.invalidResponse }
        } while !token.isEmpty
        archived = records
    }
    func serverInsights(names: [String], kind: String) async throws -> InsightReport {
        guard let client else { throw ClientError.invalidResponse }
        do {
            let data = try await client.request("/ai:insights", method: "POST", body: ["memoNames": names, "kind": kind])
            return try JSONDecoder().decode(InsightReport.self, from: data)
        } catch ClientError.http(let code, _) where [404, 405, 501].contains(code) {
            throw NSError(domain: "Moliu", code: code, userInfo: [NSLocalizedDescriptionKey: "此 Memos 服务尚未安装墨流 AI 扩展，请先部署公开 fork 中的扩展。现有 AI 配置可以直接复用。"])
        }
    }
    func spaceTitle(for spaceName: String?) -> String? {
        guard let spaceName, !spaceName.isEmpty else { return nil }
        return spaces.first { $0.name == spaceName }?.title
    }
    func createSpace(title: String, description: String = "") async -> MemosSpace? {
        let trimmed = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        if demo {
            let space = MemosSpace(name: "spaces/demo-\(UUID().uuidString.prefix(6))", title: trimmed, description: description, currentUserRole: "ADMIN", memberCount: 1)
            spaces.append(space)
            return space
        }
        guard let client else { return nil }
        let run = generation
        do {
            let created = try await client.createSpace(title: trimmed, description: description)
            guard generation == run else { return nil }
            spaces.removeAll { $0.name == created.name }
            spaces.append(created)
            _ = persist()
            return created
        } catch {
            if generation == run && !RequestFailure.isCancellation(error) { self.error = error.localizedDescription }
            return nil
        }
    }
    func suggestedTags(content: String) async throws -> [String] {
        guard let client else { throw ClientError.invalidResponse }
        let data = try await client.request("/ai:suggestTags", method: "POST", body: ["content": content, "candidateTags": tags.prefix(64).map(\.0)])
        struct Response: Decodable { var tags: [String]? }
        return try JSONDecoder().decode(Response.self, from: data).tags ?? []
    }
}
