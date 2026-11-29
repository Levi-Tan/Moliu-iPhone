import SwiftUI

struct HomeView: View {
    @EnvironmentObject private var store: MemoStore
    @EnvironmentObject private var route: CaptureRoute
    @EnvironmentObject private var ai: AIWorkspace
    @State private var tab = 0
    @State private var search = ""
    @State private var searching = false
    @FocusState private var searchFocused: Bool
    @State private var selectedTag: String?
    @State private var selectedDate: Date?
    @State private var settings = false
    @State private var statsExpanded = false
    @StateObject private var motion = ComposerMotion()
    @State private var composerHeight: CGFloat = 276
    var body: some View {
        GeometryReader { geometry in
            let lift = motion.presented ? composerHeight + motion.keyboardHeight : 0
            PushSurface(content: VStack(spacing: 0) {
                page
                    .padding(.bottom, motion.mounted ? 0 : motion.keyboardHeight)
                    .frame(width: geometry.size.width, height: geometry.size.height)
                    .allowsHitTesting(!motion.mounted)
                    .accessibilityHidden(motion.mounted)
                if motion.mounted {
                    ComposerView(initial: route.prefill, captureID: route.captureID, embedded: true,
                                 closeRequested: motion.closing, onClose: requestClose)
                        .frame(width: geometry.size.width)
                        .fixedSize(horizontal: false, vertical: true)
                        .background(Theme.card)
                        .overlay(alignment: .top) { Rectangle().fill(Color.primary.opacity(0.07)).frame(height: 0.5) }
                        .background {
                            GeometryReader { editor in
                                Color.clear.preference(key: ComposerHeightKey.self, value: editor.size.height)
                            }
                        }
                }
                Spacer(minLength: 0)
            }.frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
                .onPreferenceChange(ComposerHeightKey.self) { height in
                    if height > 0 { composerHeight = height }
                }
                .environmentObject(store).environmentObject(route).environmentObject(ai).tint(Theme.green),
                extraHeight: composerHeight, lift: lift, duration: motion.duration, curve: motion.curve)
            .frame(width: geometry.size.width, height: geometry.size.height, alignment: .topLeading)
            .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardDidHideNotification)) { _ in
                motion.keyboardHidden()
            }
            .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardWillChangeFrameNotification)) { event in
                motion.keyboardChanged(event, container: geometry.frame(in: .global))
            }
        }
        .ignoresSafeArea(.keyboard, edges: .bottom)
        .background(Theme.background)
        .onChange(of: route.compose) { _, open in
            if open { openEditor() } else { requestClose() }
        }
        .onAppear { if route.compose { openEditor() } }
        .onChange(of: motion.mounted) { _, mounted in if !mounted { route.prefill = "" } }
        .sheet(isPresented: $settings) { SettingsView() }
        .task {
            await store.refresh()
            #if DEBUG
            if ProcessInfo.processInfo.arguments.contains("--settings") { settings = true }
            #endif
        }
    }
    private func openEditor() {
        tab = 0; settings = false; searching = false; searchFocused = false
        motion.open()
    }
    private func requestClose() {
        motion.close()
        route.compose = false
    }
    private var page: some View {
        TabView(selection: $tab) {
            NavigationStack {
                VStack(spacing: 0) {
                    if searching { searchBar }
                    ScrollView {
                    LazyVStack(alignment: .leading, spacing: 16) {
                        if !store.pending.isEmpty { pendingSection }
                        if selectedTag != nil || selectedDate != nil {
                            HStack {
                                if let selectedTag { Text("# " + selectedTag).font(.subheadline) }
                                Spacer()
                                Text("\(filtered.count) 条").font(.caption).foregroundStyle(.secondary)
                                Button { selectedTag = nil; selectedDate = nil } label: { Image(systemName: "xmark").frame(width: 32, height: 32) }
                                    .accessibilityLabel("清除筛选")
                            }.foregroundStyle(Theme.green).padding(.horizontal, 4)
                        }
                        if statsExpanded { activityPanel }
                        if let selectedDate {
                            Label(selectedDate.formatted(date: .complete, time: .omitted), systemImage: "calendar").font(.caption).foregroundStyle(Theme.green).padding(.horizontal, 4)
                        }
                        if store.loading && store.memos.isEmpty { ProgressView("正在读取记录…").frame(maxWidth: .infinity).padding(40) }
                        else if filtered.isEmpty {
                            ContentUnavailableView(hasFilter ? "没有匹配的记录" : "还没有记录", systemImage: hasFilter ? "magnifyingglass" : "square.and.pencil")
                        }
                        ForEach(filtered) { memo in MemoCard(memo: memo, onTag: { selectedTag = $0; selectedDate = nil }) }
                    }.padding(.horizontal, Theme.pageInset).padding(.top, 12).padding(.bottom, 16)
                }
                .scrollDismissesKeyboard(.never)
                .background(Theme.background).refreshable { await store.refresh() }
                }
                .navigationTitle("墨流").navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .topBarLeading) {
                        Button { settings = true } label: {
                            AvatarView(user: store.account?.user, size: 32)
                        }.buttonStyle(.plain).accessibilityLabel("账户与设置")
                    }
                    ToolbarItem(placement: .principal) {
                        Menu {
                            Button("全部记录 · \(store.memos.count)") { selectedTag = nil; selectedDate = nil; statsExpanded = false }
                            Toggle("记录活动", isOn: $statsExpanded)
                        } label: {
                            HStack(spacing: 5) { Text("墨流").font(.headline); Image(systemName: "chevron.down").font(.system(size: 10, weight: .medium)) }
                                .foregroundStyle(.primary)
                        }.accessibilityLabel("记录视图")
                    }
                    ToolbarItem(placement: .topBarTrailing) {
                        Button {
                            withAnimation(.easeInOut(duration: 0.2)) { searching.toggle() }
                            searchFocused = searching
                            if !searching { search = "" }
                        } label: { Image(systemName: searching ? "xmark" : "magnifyingglass") }
                            .accessibilityLabel(searching ? "关闭搜索" : "搜索记录")
                    }
                }
                .safeAreaInset(edge: .bottom, spacing: 0) {
                    captureBar
                }
            }.tabItem { Label("记录", systemImage: "rectangle.stack") }.tag(0)
            TagsView { tag in selectedTag = tag; selectedDate = nil; tab = 0 }
                .tabItem { Label("标签", systemImage: "number") }.tag(1)
            ReviewView().tabItem { Label("回顾", systemImage: "clock.arrow.circlepath") }.tag(2)
        }
    }
    private var searchBar: some View {
        HStack(spacing: 10) {
            Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
            TextField("搜索记录与标签", text: $search).focused($searchFocused)
                .textInputAutocapitalization(.never).autocorrectionDisabled().submitLabel(.search)
            if !search.isEmpty {
                Button { search = "" } label: { Image(systemName: "xmark.circle.fill").foregroundStyle(.secondary) }.accessibilityLabel("清空搜索")
            }
        }.font(.subheadline).padding(12).background(Theme.card, in: RoundedRectangle(cornerRadius: 12))
            .padding(.horizontal, Theme.pageInset).padding(.bottom, 6)
    }
    private var hasFilter: Bool { !search.isEmpty || selectedTag != nil || selectedDate != nil }
    private var filtered: [Memo] {
        store.memos.filter { memo in
            (selectedTag == nil || memo.extractedTags.contains { $0 == selectedTag || $0.hasPrefix((selectedTag ?? "") + "/") }) &&
            (selectedDate == nil || Calendar.current.isDate(memo.date, inSameDayAs: selectedDate ?? memo.date)) &&
            (search.isEmpty || memo.content.localizedCaseInsensitiveContains(search))
        }.sorted {
            if ($0.pinned ?? false) != ($1.pinned ?? false) { return $0.pinned == true }
            return $0.date > $1.date
        }
    }
    private var activityPanel: some View {
        VStack(alignment: .leading, spacing: 12) {
            HeatmapView(memos: store.memos, select: { selectedDate = $0 })
            HStack {
                Text("\(Set(store.memos.map { Calendar.current.startOfDay(for: $0.date) }).count) 天有记录")
                Spacer()
                Text("\(store.tags.count) 个标签")
            }.font(.caption).foregroundStyle(.secondary)
        }.padding(16).background(Theme.card, in: RoundedRectangle(cornerRadius: 14))
    }
    private var captureBar: some View {
        Button { route.compose = true } label: {
            HStack(spacing: 12) {
                Image(systemName: "pencil.line").font(.system(size: 17)).foregroundStyle(Theme.green)
                Text(store.draft.isEmpty && store.draftPhotos.isEmpty ? "此刻，想记点什么？" : "继续上次的草稿")
                    .font(.subheadline).foregroundStyle(.secondary)
                Spacer()
                Image(systemName: "plus").font(.system(size: 15, weight: .medium)).foregroundStyle(Theme.green)
            }.padding(.horizontal, 19).padding(.vertical, 17)
                .background(Theme.card, in: RoundedRectangle(cornerRadius: 19))
                .overlay(RoundedRectangle(cornerRadius: 19).strokeBorder(Theme.green.opacity(0.12), lineWidth: 0.75))
                .padding(.horizontal, Theme.pageInset).padding(.top, 8).padding(.bottom, 12)
        }.buttonStyle(.plain).background(Theme.background)
    }
    private var pendingSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Label("\(store.pending.count) 条记录等待同步", systemImage: "icloud.and.arrow.up").font(.caption).foregroundStyle(.orange)
                Spacer()
                Button("重试") { Task { await store.syncPending() } }.font(.caption).disabled(store.syncing || store.loading)
            }
            ForEach(store.pending) { item in
                Text(item.content).font(.subheadline).textSelection(.enabled).frame(maxWidth: .infinity, alignment: .leading)
                if item.id != store.pending.last?.id { Divider() }
            }
        }.padding(18).background(Theme.card, in: RoundedRectangle(cornerRadius: 18))
    }
}

struct HeatmapView: View {
    var memos: [Memo]
    var select: ((Date) -> Void)?
    private let calendar = Calendar.current
    var body: some View {
        let counts = Dictionary(grouping: memos, by: { calendar.startOfDay(for: $0.date) }).mapValues(\.count)
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .top, spacing: 4) {
                ForEach(0..<16, id: \.self) { week in
                    VStack(spacing: 4) {
                        ForEach(0..<7, id: \.self) { day in
                            let date = calendar.date(byAdding: .day, value: -(111 - week * 7 - day), to: calendar.startOfDay(for: Date()))!
                            let count = counts[date, default: 0]
                            Button { select?(date) } label: {
                                RoundedRectangle(cornerRadius: 2)
                                    .fill(count == 0 ? Color.secondary.opacity(0.08) : Theme.green.opacity(min(0.25 + Double(count) * 0.18, 1)))
                                    .aspectRatio(1, contentMode: .fit)
                            }.buttonStyle(.plain)
                                .accessibilityLabel("\(date.formatted(date: .abbreviated, time: .omitted))，\(count) 条记录")
                        }
                    }
                }
            }
            HStack { Text("最近 112 天"); Spacer(); Text("少"); ForEach(0..<4, id: \.self) { i in RoundedRectangle(cornerRadius: 2).fill(Theme.green.opacity(0.15 + Double(i) * 0.25)).frame(width: 8, height: 8) }; Text("多") }.font(.system(size: 9)).foregroundStyle(.tertiary)
        }
    }
}
