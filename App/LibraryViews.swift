import SwiftUI
import UniformTypeIdentifiers

struct TagsView: View {
    @EnvironmentObject private var store: MemoStore
    var select: (String) -> Void
    @State private var search = ""
    private var matchingTags: [(String, Int)] {
        store.tags.filter { search.isEmpty || $0.0.localizedCaseInsensitiveContains(search) }
    }
    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 12) {
                HStack(spacing: 8) {
                    Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
                    TextField("查找标签", text: $search)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                    if !search.isEmpty {
                        Button { search = "" } label: { Image(systemName: "xmark.circle.fill").foregroundStyle(.secondary) }
                            .accessibilityLabel("清空标签搜索")
                    }
                }
                .font(.subheadline)
                .padding(.horizontal, 14).padding(.vertical, 11)
                .background(Theme.card, in: RoundedRectangle(cornerRadius: 14, style: .continuous))

                if matchingTags.isEmpty {
                    ContentUnavailableView(store.tags.isEmpty ? "暂无标签" : "没有匹配的标签", systemImage: "number")
                        .padding(.top, 36)
                } else {
                    VStack(spacing: 0) {
                        ForEach(Array(matchingTags.enumerated()), id: \.element.0) { index, tag in
                            Button { select(tag.0) } label: {
                                HStack(spacing: 12) {
                                    Image(systemName: "number").foregroundStyle(Theme.green)
                                    Text(tag.0).foregroundStyle(.primary)
                                    Spacer()
                                    Text("\(tag.1)").font(.caption).foregroundStyle(.tertiary)
                                    Image(systemName: "chevron.right").font(.caption2).foregroundStyle(.tertiary)
                                }
                                .padding(.horizontal, 16).padding(.vertical, 14)
                                .contentShape(Rectangle())
                            }.buttonStyle(.plain)
                            if index < matchingTags.count - 1 {
                                Divider().padding(.leading, 44)
                            }
                        }
                    }
                    .background(Theme.card, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
                }
            }
            .padding(.horizontal, Theme.pageInset).padding(.vertical, 12)
        }
        .scrollDismissesKeyboard(.interactively)
        .background(Theme.background)
    }
}

struct ReviewView: View {
    @EnvironmentObject private var store: MemoStore
    @EnvironmentObject private var ai: AIWorkspace
    @EnvironmentObject private var route: CaptureRoute
    var onTag: ((String) -> Void)? = nil
    var onToast: ((String) -> Void)? = nil
    @State private var selection: Memo?
    @State private var selectedTag = ""
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                scopePicker
                if let memo = selection {
                    HStack {
                        Image(systemName: "sparkles").foregroundStyle(Theme.green)
                        Text("\(max(0, Calendar.current.dateComponents([.day], from: memo.date, to: Date()).day ?? 0)) 天前的想法").font(.caption).foregroundStyle(.secondary)
                        Spacer()
                    }.padding(.horizontal, 6)
                    MemoCard(memo: memo, onTag: onTag, onToast: onToast)
                } else {
                    ContentUnavailableView("没有可回顾的记录", systemImage: "clock")
                }
                Button { choose() } label: {
                    Label("再遇见一条", systemImage: "shuffle").font(.subheadline.weight(.medium)).frame(maxWidth: .infinity).padding(16)
                }.buttonStyle(.plain).foregroundStyle(Theme.green).background(Theme.green.opacity(0.08), in: RoundedRectangle(cornerRadius: 16)).disabled(scopedMemos.isEmpty)
                weekendCard
                if !anniversaryMemos.isEmpty {
                    Text("那年今日").font(.headline).padding(.top, 10)
                    ForEach(anniversaryMemos) { memo in MemoCard(memo: memo, onTag: onTag, onToast: onToast) }
                }
            }.padding(.horizontal, Theme.pageInset).padding(.vertical, 12)
        }.background(Theme.background)
            .onAppear { if selection == nil { choose() } }
            .onChange(of: selectedTag) { _, _ in choose() }
            .onChange(of: store.memos) { _, _ in
                if let id = selection?.id { selection = scopedMemos.first { $0.id == id } }
                if selection == nil { choose() }
            }
    }
    private var weekendCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            Toggle(isOn: Binding(
                get: { ai.preferences.notifications && ai.preferences.weekendReminders },
                set: { value in Task { await ai.setWeekendReminders(value, memos: store.memos) } }
            )) {
                Label("周末随意提醒（2–3 次）", systemImage: "bell.badge")
                    .font(.subheadline)
            }.tint(Theme.green)
            if ai.preferences.enabled && !store.demo {
                Divider()
                Button {
                    route.insights = true
                } label: {
                    HStack {
                        Label("AI 回顾与提问", systemImage: "sparkles")
                            .font(.subheadline.weight(.medium))
                            .foregroundStyle(Theme.green)
                        Spacer()
                        Image(systemName: "chevron.right").font(.caption2).foregroundStyle(.tertiary)
                    }
                    .contentShape(Rectangle())
                }.buttonStyle(.plain)
            }
        }
        .padding(16)
        .background(Theme.card, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
    }
    private var scopePicker: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Label("回顾范围", systemImage: "line.3.horizontal.decrease.circle").font(.subheadline)
                Spacer(minLength: 8)
                Picker("回顾范围", selection: $selectedTag) {
                    Text("全部记录").tag("")
                    ForEach(store.tags, id: \.0) { tag in
                        Text("#" + tag.0).tag(tag.0)
                    }
                    if !selectedTag.isEmpty && !store.tags.contains(where: { $0.0 == selectedTag }) {
                        Text("#" + selectedTag).tag(selectedTag)
                    }
                }.pickerStyle(.menu).tint(Theme.green).lineLimit(1)
            }
        }.padding(16).background(Theme.card, in: RoundedRectangle(cornerRadius: 16))
    }
    private var scopedMemos: [Memo] {
        guard !selectedTag.isEmpty else { return store.memos }
        let childPrefix = selectedTag + "/"
        return store.memos.filter { memo in
            memo.extractedTags.contains { $0 == selectedTag || $0.hasPrefix(childPrefix) }
        }
    }
    private var anniversaryMemos: [Memo] {
        let calendar = Calendar.current
        let now = Date()
        let today = calendar.dateComponents([.month, .day], from: now)
        return scopedMemos.filter { memo in
            calendar.dateComponents([.month, .day], from: memo.date) == today && !calendar.isDate(memo.date, inSameDayAs: now)
        }.sorted { $0.date > $1.date }
    }
    private func choose() {
        let candidates = scopedMemos
        selection = candidates.filter { $0.id != selection?.id }.randomElement() ?? candidates.first
    }
}

struct MarkdownExport: FileDocument {
    static var readableContentTypes: [UTType] { [.plainText] }
    var text: String
    init(text: String) { self.text = text }
    init(configuration: ReadConfiguration) throws { text = String(decoding: configuration.file.regularFileContents ?? Data(), as: UTF8.self) }
    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper { FileWrapper(regularFileWithContents: Data(text.utf8)) }
}

struct SettingsView: View {
    @EnvironmentObject private var store: MemoStore
    @Environment(\.dismiss) private var dismiss
    @State private var logout = false
    @State private var exporting = false
    var body: some View {
        NavigationStack {
            List {
                Section {
                    HStack(spacing: 14) {
                        AvatarView(user: store.account?.user, size: 55)
                        VStack(alignment: .leading, spacing: 5) {
                            Text(store.account?.user.title ?? "墨流").font(.headline)
                            Text(store.demo ? "正在体验界面" : (store.account?.server.absoluteString ?? "")).font(.caption).foregroundStyle(.secondary)
                        }
                    }.padding(.vertical, 8)
                    NavigationLink { ProfileView() } label: { Label("个人资料与密码", systemImage: "person.circle") }
                    NavigationLink { AccessTokensView() } label: { Label("访问令牌", systemImage: "key.horizontal") }
                }
                Section {
                    NavigationLink { AIWorkspaceView() } label: { Label("AI 回顾与通知", systemImage: "sparkles") }
                    NavigationLink { ArchiveView() } label: { Label("归档记录", systemImage: "archivebox") }
                }
                Section("同步与数据") {
                    Picker("默认可见性", selection: Binding(
                        get: { store.defaultVisibility },
                        set: { next in
                            store.defaultVisibility = next
                            Task { _ = try? await store.saveGeneralSetting(memoVisibility: next, locale: nil, theme: nil) }
                        }
                    )) {
                        Text("仅自己可见").tag("PRIVATE")
                        Text("登录用户可见").tag("PROTECTED")
                        Text("公开").tag("PUBLIC")
                    }.disabled(store.demo)
                    LabeledContent("登录方式", value: store.account?.passwordSession == true ? "账号密码" : "访问令牌")
                    LabeledContent("已加载记录", value: "\(store.memos.count) 条")
                    LabeledContent("本机待同步", value: "\(store.pending.count) 条")
                    if let date = store.lastSync { LabeledContent("最近同步", value: date.formatted(date: .abbreviated, time: .shortened)) }
                    Button {
                        Task { await store.refresh() }
                    } label: {
                        HStack(spacing: 10) {
                            if store.loading || store.syncing {
                                ProgressView().controlSize(.small).tint(Theme.green)
                            } else {
                                Image(systemName: "arrow.triangle.2.circlepath")
                            }
                            Text(store.loading || store.syncing ? "正在同步…" : "立即同步")
                        }
                        .foregroundStyle(store.loading || store.syncing || store.demo ? Color.secondary : Theme.green)
                    }
                    .buttonStyle(.plain)
                    .disabled(store.loading || store.syncing || store.demo)
                    Button {
                        exporting = true
                    } label: {
                        Label("导出文字备份", systemImage: "square.and.arrow.up")
                            .foregroundStyle(Theme.green)
                    }
                    .buttonStyle(.plain)
                    Button {
                        Task { await store.clearCache() }
                    } label: {
                        HStack {
                            Label("清除附件缓存", systemImage: "trash")
                                .foregroundStyle(store.cacheSizeBytes > 0 ? Theme.green : Color.secondary)
                            Spacer()
                            Text(ByteCountFormatter.string(fromByteCount: store.cacheSizeBytes, countStyle: .file))
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }
                    .buttonStyle(.plain)
                    .disabled(store.cacheSizeBytes == 0)
                }
                Section {
                    NavigationLink { AboutView() } label: { Label("关于墨流", systemImage: "info.circle") }
                }
                Section {
                    Button(store.demo ? "结束体验，连接 Memos" : "退出登录", role: .destructive) { logout = true }
                }
            }.tint(Theme.green).navigationTitle("设置").navigationBarTitleDisplayMode(.inline)
                .toolbar { ToolbarItem(placement: .confirmationAction) { Button("完成") { dismiss() } } }
                .confirmationDialog("退出登录？", isPresented: $logout, titleVisibility: .visible) {
                    Button("退出登录", role: .destructive) { store.logout(); dismiss() }
                }
                .fileExporter(isPresented: $exporting, document: MarkdownExport(text: exportText), contentType: .plainText, defaultFilename: "墨流备份-\(Date().formatted(.iso8601.year().month().day().dateSeparator(.dash)))") { result in
                    if case .failure(let error) = result { store.error = error.localizedDescription }
                }
        }.tint(Theme.green)
            .task { await store.refreshCacheSize() }
    }
    private var exportText: String {
        let saved = store.memos.map { "## \($0.date.formatted(date: .complete, time: .shortened))\n\n\($0.content)" }
        let pending = store.pending.map { "## 待同步 · \($0.createdAt.formatted())\n\n\($0.content)" }
        let draft = store.draft.isEmpty ? [] : ["## 未发送草稿\n\n" + store.draft]
        return (["# 墨流文字备份\n\n附件原文件未包含在此导出中。"] + saved + pending + draft).joined(separator: "\n\n---\n\n")
    }
}
