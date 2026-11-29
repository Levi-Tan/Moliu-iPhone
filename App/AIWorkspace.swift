import SwiftUI
import UserNotifications
import CryptoKit

@MainActor final class AIWorkspace: ObservableObject {
    struct Preferences: Codable {
        var enabled = false
        var automatic = false
        var notifications = false
        var weekendReminders = true
        var lastAttempt: Date?
        var knownReportNames: [String]?
    }
    struct Item: Codable, Identifiable {
        var id = UUID()
        var createdAt = Date()
        var report: InsightReport
        var memoNames: [String]
    }
    @Published var preferences = Preferences()
    @Published var items: [Item] = []
    @Published var running = false
    @Published var error: String?
    private var accountKey: String?
    private var storageKey = ""
    private var url: URL? {
        guard !storageKey.isEmpty else { return nil }
        return FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("Moliu/insights-" + storageKey + ".json")
    }
    func activate(_ key: String?) {
        guard key != accountKey else { return }
        accountKey = key; running = false; items = []; preferences = Preferences(); error = nil
        guard let key else { storageKey = ""; return }
        storageKey = SHA256.hash(data: Data(key.utf8)).map { String(format: "%02x", $0) }.joined()
        if let data = UserDefaults.standard.data(forKey: "ai." + storageKey), let saved = try? JSONDecoder().decode(Preferences.self, from: data) { preferences = saved }
        if let url, let data = try? Data(contentsOf: url), let saved = try? JSONDecoder().decode([Item].self, from: data) { items = saved }
    }
    func savePreferences() {
        guard !storageKey.isEmpty else { return }
        if let data = try? JSONEncoder().encode(preferences) { UserDefaults.standard.set(data, forKey: "ai." + storageKey) }
    }
    func setNotifications(_ enabled: Bool, knownMemos: [Memo] = []) async {
        if enabled {
            do {
                preferences.notifications = try await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound, .badge])
                if preferences.notifications {
                    preferences.knownReportNames = knownMemos.filter { $0.extractedTags.contains("墨流/AI通知") }.map(\.name)
                    await refreshWeekendReminders(memos: knownMemos)
                }
                if !preferences.notifications { error = "通知未获授权，可在 iPhone 设置中为墨流开启通知。" }
            } catch { self.error = error.localizedDescription }
        } else {
            preferences.notifications = false
            clearWeekendReminders()
        }
        savePreferences()
    }
    func setWeekendReminders(_ enabled: Bool, memos: [Memo] = []) async {
        preferences.weekendReminders = enabled
        if enabled && !preferences.notifications {
            await setNotifications(true, knownMemos: memos)
        } else if enabled {
            await refreshWeekendReminders(memos: memos)
        } else {
            clearWeekendReminders()
        }
        savePreferences()
    }
    private func clearWeekendReminders() {
        let ids = (0..<3).map { "moliu.weekend.review.\($0)" }
        UNUserNotificationCenter.current().removePendingNotificationRequests(withIdentifiers: ids)
    }
    /// Schedules 2–3 casual weekend check-in reminders at relaxed, varied times.
    func refreshWeekendReminders(memos: [Memo]) async {
        clearWeekendReminders()
        guard preferences.notifications, preferences.weekendReminders else { return }
        let center = UNUserNotificationCenter.current()
        let count = Int.random(in: 2...3)
        // Weekday: 7 = Saturday, 1 = Sunday. Pick varied relaxed slots across the weekend.
        let candidates: [(Int, Int)] = [(7, 10), (7, 15), (7, 20), (1, 11), (1, 16), (1, 21)]
        let slots = Array(candidates.shuffled().prefix(count))
        let prompts = [
            "周末慢下来看看：翻翻最近记下的想法，哪一条现在看有了新感觉？",
            "随便问问自己：这周记下的事里，有哪些还想继续往下想？",
            "周末小回看：打开墨流随机遇见一条旧记录，或者让 AI 帮你聊聊近期变化。"
        ]
        let recent = memos.filter { !$0.extractedTags.contains("墨流/AI回顾") }.prefix(12)
        for (index, slot) in slots.enumerated() {
            var components = DateComponents()
            components.weekday = slot.0
            components.hour = slot.1
            components.minute = Int.random(in: 5...52)
            let content = UNMutableNotificationContent()
            content.title = "墨流 · 周末随手回顾"
            if let sample = recent.randomElement() {
                let snippet = sample.content
                    .replacingOccurrences(of: "\n", with: " ")
                    .trimmingCharacters(in: .whitespacesAndNewlines)
                    .prefix(34)
                content.body = snippet.isEmpty ? prompts[index % prompts.count] : "之前写过「\(snippet)…」，现在再看有什么新想法？"
            } else {
                content.body = prompts[index % prompts.count]
            }
            content.sound = .default
            content.userInfo = ["moliu": "review"]
            let trigger = UNCalendarNotificationTrigger(dateMatching: components, repeats: true)
            let request = UNNotificationRequest(identifier: "moliu.weekend.review.\(index)", content: content, trigger: trigger)
            try? await center.add(request)
        }
    }
    func maybeAutomatic(store: MemoStore) async {
        await notifySynchronizedReports(store: store)
        await refreshWeekendReminders(memos: store.memos)
        guard preferences.enabled, preferences.automatic, !store.demo, !running,
              Date().timeIntervalSince(preferences.lastAttempt ?? .distantPast) >= 86400,
              !store.memos.isEmpty else { return }
        await generate(store: store)
    }
    private func notifySynchronizedReports(store: MemoStore) async {
        guard preferences.notifications, accountKey == store.account?.key, !store.demo else { return }
        let reports = store.memos.filter { $0.extractedTags.contains("墨流/AI通知") }
        let known = Set(preferences.knownReportNames ?? [])
        let unseen = reports.filter { !known.contains($0.name) }
        guard !unseen.isEmpty else { return }
        let content = UNMutableNotificationContent()
        content.title = "墨流 · 网页 AI 回顾已同步"
        content.body = "新增 \(unseen.count) 条私密回顾，打开墨流查看摘要与需要复核的观点差异。"
        content.sound = .default; content.userInfo = ["moliu": "insights"]
        do {
            try await UNUserNotificationCenter.current().add(UNNotificationRequest(identifier: "moliu.web-review." + (unseen.first?.name ?? "new"), content: content, trigger: nil))
            preferences.knownReportNames = Array(Set(reports.map(\.name)).union(known)).sorted().suffix(1000).map { $0 }
            savePreferences()
        } catch { self.error = error.localizedDescription }
    }
    func generate(store: MemoStore) async {
        guard !running, let key = store.account?.key, key == accountKey, !store.demo else { return }
        let candidates = store.memos.filter { !$0.extractedTags.contains("墨流/AI回顾") }.sorted { $0.date > $1.date }
        let names = Array(candidates.prefix(30).map(\.name))
        guard !names.isEmpty else { error = "先记录一些内容，再生成回顾。"; return }
        running = true; error = nil; preferences.lastAttempt = Date(); savePreferences()
        defer { if accountKey == key { running = false } }
        do {
            let result = try await store.serverInsights(names: names, kind: "review").validated(against: Set(names))
            guard accountKey == key else { return }
            let item = Item(report: result, memoNames: names)
            items.insert(item, at: 0); items = Array(items.prefix(20))
            if let url {
                try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
                try JSONEncoder().encode(items).write(to: url, options: [.atomic, .completeFileProtection])
            }
            if preferences.notifications {
                let content = UNMutableNotificationContent()
                content.title = "墨流 · AI 回顾已生成"
                let count = result.conflicts?.count ?? 0
                content.body = count == 0 ? "近期记录的摘要已就绪，打开墨流查看。" : "发现 \(count) 处可能需要复核的观点差异，打开墨流查看原文。"
                content.sound = .default; content.userInfo = ["moliu": "insights"]
                try await UNUserNotificationCenter.current().add(UNNotificationRequest(identifier: item.id.uuidString, content: content, trigger: nil))
            }
        } catch { if accountKey == key { self.error = error.localizedDescription } }
    }
}

struct AIWorkspaceView: View {
    @EnvironmentObject private var ai: AIWorkspace
    @EnvironmentObject private var store: MemoStore
    @State private var saved: UUID?
    var body: some View {
        List {
            Section {
                Toggle("启用墨流 AI", isOn: $ai.preferences.enabled).onChange(of: ai.preferences.enabled) { _, _ in ai.savePreferences() }
            }
            Section("回顾提醒") {
                Toggle("周末随意提醒（2–3 次）", isOn: Binding(
                    get: { ai.preferences.notifications && ai.preferences.weekendReminders },
                    set: { value in Task { await ai.setWeekendReminders(value, memos: store.memos) } }
                ))
            }
            if ai.preferences.enabled {
                Section("AI 分析") {
                    Toggle("同步时自动回顾", isOn: $ai.preferences.automatic).onChange(of: ai.preferences.automatic) { _, _ in ai.savePreferences() }
                    Toggle("完成后通知我", isOn: Binding(get: { ai.preferences.notifications }, set: { value in Task { await ai.setNotifications(value, knownMemos: store.memos) } }))
                    Button { Task { await ai.generate(store: store) } } label: {
                        HStack { Label(ai.running ? "正在生成回顾…" : "现在生成回顾", systemImage: "sparkles"); Spacer(); if ai.running { ProgressView() } }
                    }.disabled(ai.running || store.demo || store.memos.isEmpty)
                }
            }
            if let error = ai.error { Section { Text(error).font(.footnote).foregroundStyle(.secondary) } }
            let webReports = store.memos.filter { $0.extractedTags.contains("墨流/AI通知") }
            if !webReports.isEmpty {
                Section("网页端同步的回顾") {
                    ForEach(Array(webReports.prefix(20))) { memo in
                        NavigationLink { ScrollView { MemoCard(memo: memo).padding() }.background(Theme.background) } label: {
                            VStack(alignment: .leading, spacing: 4) { Text(memo.date, format: .dateTime.month().day().hour().minute()).font(.caption).foregroundStyle(.secondary); Text(memo.content).lineLimit(2) }
                        }
                    }
                }
            }
            ForEach(ai.items) { item in
                Section(item.createdAt.formatted(date: .abbreviated, time: .shortened)) {
                    Text(item.report.summary).textSelection(.enabled)
                    ForEach(item.report.conflicts ?? []) { conflict in
                        VStack(alignment: .leading, spacing: 8) {
                            Label(conflict.title, systemImage: "arrow.triangle.branch").font(.headline)
                            Text(conflict.detail).font(.subheadline)
                            ForEach(conflict.memoNames ?? [], id: \.self) { name in
                                if let memo = store.memos.first(where: { $0.name == name }) {
                                    NavigationLink { ScrollView { MemoCard(memo: memo).padding() }.background(Theme.background) } label: { Text(memo.content).font(.caption).lineLimit(2) }
                                }
                            }
                        }.padding(.vertical, 6)
                    }
                    ForEach(item.report.actions ?? [], id: \.self) { Text("• " + $0).font(.subheadline) }
                    Button(saved == item.id ? "已保存到 Memos" : "保存为私密记录", systemImage: "square.and.arrow.down") {
                        Task { if await store.enqueue(item.report.markdown, clearDraft: false) { saved = item.id } }
                    }.disabled(saved == item.id)
                    ShareLink(item: item.report.markdown) { Label("分享回顾", systemImage: "square.and.arrow.up") }
                }
            }
        }.navigationTitle("AI 回顾与通知").navigationBarTitleDisplayMode(.inline)
    }
}
