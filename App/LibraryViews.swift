import SwiftUI
import UniformTypeIdentifiers

struct TagsView: View {
    @EnvironmentObject private var store: MemoStore
    var select: (String) -> Void
    @State private var search = ""
    var body: some View {
        NavigationStack {
            List {
                Section {
                    VStack(alignment: .leading, spacing: 8) {
                        Text("使用 #标签 归类记录，/ 表示子标签。") .font(.subheadline).foregroundStyle(.secondary)
                    }.padding(.vertical, 10).listRowBackground(Color.clear)
                }
                Section("\(store.tags.count) 个标签") {
                    ForEach(store.tags.filter { search.isEmpty || $0.0.localizedCaseInsensitiveContains(search) }, id: \.0) { tag in
                        Button { select(tag.0) } label: {
                            HStack(spacing: 12) {
                                Image(systemName: "number").foregroundStyle(Theme.green)
                                Text(tag.0).foregroundStyle(.primary)
                                Spacer()
                                Text("\(tag.1)").font(.caption).foregroundStyle(.tertiary)
                                Image(systemName: "chevron.right").font(.caption2).foregroundStyle(.tertiary)
                            }.padding(.vertical, 7)
                        }
                    }
                    if store.tags.isEmpty { Text("写下第一条带 #标签 的记录吧。").foregroundStyle(.secondary) }
                }
            }.navigationTitle("标签").searchable(text: $search, prompt: "查找标签")
        }
    }
}

struct ReviewView: View {
    @EnvironmentObject private var store: MemoStore
    @State private var selection: Memo?
    @State private var selectedTag = ""
    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 24) {
                    VStack(alignment: .leading, spacing: 12) {
                        Text("随机回顾").font(.title2.weight(.semibold))
                        Text("按标签重新阅读以前的记录。") .font(.subheadline).foregroundStyle(.secondary)
                    }.padding(.horizontal, 6).padding(.top, 20)
                    scopePicker
                    if let memo = selection {
                        HStack {
                            Image(systemName: "sparkles").foregroundStyle(Theme.green)
                            Text("\(max(0, Calendar.current.dateComponents([.day], from: memo.date, to: Date()).day ?? 0)) 天前的想法").font(.caption).foregroundStyle(.secondary)
                            Spacer()
                        }.padding(.horizontal, 6)
                        MemoCard(memo: memo)
                    } else {
                        ContentUnavailableView("还没有可回顾的记录", systemImage: "clock", description: Text(selectedTag.isEmpty ? "从今天开始，为未来留下线索。" : "这个标签下还没有记录，试试其他标签。"))
                    }
                    Button { choose() } label: {
                        Label("再遇见一条", systemImage: "shuffle").font(.subheadline.weight(.medium)).frame(maxWidth: .infinity).padding(16)
                    }.buttonStyle(.plain).foregroundStyle(Theme.green).background(Theme.green.opacity(0.08), in: RoundedRectangle(cornerRadius: 16)).disabled(scopedMemos.isEmpty)
                    if !anniversaryMemos.isEmpty {
                        Text("那年今日").font(.headline).padding(.top, 10)
                        ForEach(anniversaryMemos) { memo in MemoCard(memo: memo) }
                    }
                }.padding(20)
            }.background(Theme.background).navigationTitle("回顾")
                .onAppear { if selection == nil { choose() } }
                .onChange(of: selectedTag) { _, _ in choose() }
                .onChange(of: store.memos) { _, _ in
                    if let id = selection?.id { selection = scopedMemos.first { $0.id == id } }
                    if selection == nil { choose() }
                }
        }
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
            Text(selectedTag.isEmpty ? "从全部 \(scopedMemos.count) 条记录中随机回顾" : "包含该标签及子标签，共 \(scopedMemos.count) 条记录")
                .font(.caption).foregroundStyle(.secondary)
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
                    NavigationLink("个人资料", destination: ProfileView())
                }
                Section {
                    NavigationLink { AIWorkspaceView() } label: { Label("AI 回顾与通知", systemImage: "sparkles") }
                    NavigationLink { ArchiveView() } label: { Label("归档记录", systemImage: "archivebox") }
                }
                Section("同步与数据") {
                    LabeledContent("登录方式", value: store.account?.passwordSession == true ? "账号密码" : "访问令牌")
                    LabeledContent("已加载记录", value: "\(store.memos.count) 条")
                    LabeledContent("本机待同步", value: "\(store.pending.count) 条")
                    if let date = store.lastSync { LabeledContent("最近同步", value: date.formatted(date: .abbreviated, time: .shortened)) }
                    Button("立即同步", systemImage: "arrow.triangle.2.circlepath") { Task { await store.refresh() } }.disabled(store.loading || store.syncing || store.demo)
                    Button("导出文字备份", systemImage: "square.and.arrow.up") { exporting = true }
                }
                Section("收集选中文字") {
                    Text("在快捷指令中新建：获取剪贴板 → 收集文字到墨流，将“剪贴板”传入文字参数。再到设置 → 辅助功能 → 触控 → 轻点背面，选中这条快捷指令。")
                        .font(.subheadline)
                    Text("之后在任意支持复制的 App 里，选中文字并复制，轻点背面即可打开墨流确认保存。也可把文字直接传给快捷指令；编辑器提供系统粘贴按钮。")
                        .font(.caption).foregroundStyle(.secondary)
                    Text("iOS 不允许普通 App 给其他 App 的“复制”菜单统一添加按钮。墨流不会在后台读取剪贴板。")
                        .font(.caption).foregroundStyle(.secondary)
                }
                Section("更快地记一条") {
                    Label("桌面 / 锁屏小组件：墨流 · 记一条", systemImage: "square.grid.2x2")
                    Label("快捷指令：搜索「记录一个想法」", systemImage: "command")
                    Label("操作按钮 / 轻点背面：运行该快捷指令", systemImage: "iphone.gen3.radiowaves.left.and.right")
                    Text("新记录跟随网页端的默认可见性，可在编辑器修改。离线时保留最近同步的默认值。") .font(.caption).foregroundStyle(.secondary)
                }
                Section {
                    Button(store.demo ? "结束体验，连接 Memos" : "退出登录", role: .destructive) { logout = true }
                } footer: {
                    Text("墨流 · 开源 Memos 客户端")
                }
            }.navigationTitle("设置").navigationBarTitleDisplayMode(.inline)
                .toolbar { ToolbarItem(placement: .confirmationAction) { Button("完成") { dismiss() } } }
                .confirmationDialog("退出后，本机草稿和待同步记录会保留，重新登录同一账号后可继续。", isPresented: $logout, titleVisibility: .visible) {
                    Button("退出登录", role: .destructive) { store.logout(); dismiss() }
                }
                .fileExporter(isPresented: $exporting, document: MarkdownExport(text: exportText), contentType: .plainText, defaultFilename: "墨流备份-\(Date().formatted(.iso8601.year().month().day().dateSeparator(.dash)))") { result in
                    if case .failure(let error) = result { store.error = error.localizedDescription }
                }
        }
    }
    private var exportText: String {
        let saved = store.memos.map { "## \($0.date.formatted(date: .complete, time: .shortened))\n\n\($0.content)" }
        let pending = store.pending.map { "## 待同步 · \($0.createdAt.formatted())\n\n\($0.content)" }
        let draft = store.draft.isEmpty ? [] : ["## 未发送草稿\n\n" + store.draft]
        return (["# 墨流文字备份\n\n附件原文件未包含在此导出中。"] + saved + pending + draft).joined(separator: "\n\n---\n\n")
    }
}
