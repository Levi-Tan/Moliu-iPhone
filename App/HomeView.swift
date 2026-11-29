import SwiftUI

struct HomeView: View {
    @EnvironmentObject private var store: MemoStore
    @EnvironmentObject private var route: CaptureRoute
    @EnvironmentObject private var ai: AIWorkspace
    @State private var tab = 0
    @State private var search = ""
    @State private var searchVisible = false
    @FocusState private var searchFocused: Bool
    @State private var selectedTag: String?
    @State private var selectedDate: Date?
    @State private var settings = false
    @State private var statsExpanded = false
    @StateObject private var motion = ComposerMotion()
    @State private var dragOffset: CGFloat = 0

    var body: some View {
        GeometryReader { geometry in
            ZStack(alignment: .bottom) {
                page
                    .allowsHitTesting(!motion.mounted)
                    .accessibilityHidden(motion.mounted)

                if motion.mounted {
                    Color.black.opacity(motion.presented ? 0.42 : 0)
                        .ignoresSafeArea()
                        .onTapGesture(perform: requestClose)

                    floatingComposer
                        .padding(.horizontal, Theme.pageInset)
                        .padding(.bottom, motion.presented ? max(10, motion.keyboardHeight + 10) : 12)
                        .offset(y: max(0, dragOffset))
                        .gesture(
                            DragGesture(minimumDistance: 12)
                                .onChanged { value in
                                    if value.translation.height > 0 {
                                        dragOffset = value.translation.height
                                    }
                                }
                                .onEnded { value in
                                    if value.translation.height > 56 || value.predictedEndTranslation.height > 120 {
                                        dragOffset = 0
                                        requestClose()
                                    } else {
                                        withAnimation(.spring(response: 0.25, dampingFraction: 0.85)) {
                                            dragOffset = 0
                                        }
                                    }
                                }
                        )
                }
            }
            .frame(width: geometry.size.width, height: geometry.size.height)
            .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardDidHideNotification)) { _ in
                motion.keyboardHidden()
            }
            .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardWillChangeFrameNotification)) { event in
                motion.keyboardChanged(event, container: geometry.frame(in: .global))
            }
        }
        .ignoresSafeArea(.keyboard, edges: .bottom)
        .background(Theme.background)
        .tint(Theme.green)
        .onChange(of: route.compose) { _, open in
            if open { openEditor() } else { requestClose() }
        }
        .onAppear { if route.compose { openEditor() } }
        .onChange(of: motion.mounted) { _, mounted in
            if !mounted {
                route.prefill = ""
                dragOffset = 0
            }
        }
        .onChange(of: statsExpanded) { _, expanded in
            if expanded && tab != 0 { tab = 0 }
        }
        .sheet(isPresented: $settings) { SettingsView() }
        .task {
            await store.refresh()
            #if DEBUG
            if ProcessInfo.processInfo.arguments.contains("--settings") { settings = true }
            #endif
        }
    }

    private func openEditor() {
        tab = 0; settings = false; searchFocused = false
        motion.open()
    }

    private func requestClose() {
        motion.close()
        route.compose = false
    }

    private var sectionTitle: String {
        switch tab {
        case 1: return "标签"
        case 2: return "回顾"
        default: return "墨流"
        }
    }

    private var floatingComposer: some View {
        ComposerView(initial: route.prefill, captureID: route.captureID, embedded: true,
                     closeRequested: motion.closing, onClose: requestClose)
            .frame(maxWidth: .infinity)
            .frame(maxHeight: motion.presented ? nil : 56, alignment: .top)
            .background(Theme.card)
            .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 20, style: .continuous)
                    .strokeBorder(Color.primary.opacity(0.08), lineWidth: 0.75)
            )
            .shadow(color: Color.black.opacity(motion.presented ? 0.18 : 0.04), radius: motion.presented ? 22 : 4, y: motion.presented ? 8 : 2)
            .opacity(motion.presented ? 1 : 0.01)
    }

    private var page: some View {
        NavigationStack {
            Group {
                switch tab {
                case 1:
                    TagsView { tag in selectedTag = tag; selectedDate = nil; tab = 0 }
                case 2:
                    ReviewView()
                default:
                    memosTimeline
                }
            }
            .navigationTitle(sectionTitle)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button { settings = true } label: {
                        AvatarView(user: store.account?.user, size: 32)
                    }.buttonStyle(.plain).accessibilityLabel("账户与设置")
                }
                ToolbarItem(placement: .principal) {
                    Menu {
                        Button {
                            tab = 0; selectedTag = nil; selectedDate = nil; statsExpanded = false
                        } label: {
                            Label("全部记录 · \(store.memos.count)", systemImage: tab == 0 && selectedTag == nil && selectedDate == nil ? "checkmark" : "rectangle.stack")
                        }
                        Button { tab = 1 } label: {
                            Label("标签 · \(store.tags.count)", systemImage: tab == 1 ? "checkmark" : "number")
                        }
                        Button { tab = 2 } label: {
                            Label("回顾", systemImage: tab == 2 ? "checkmark" : "clock.arrow.circlepath")
                        }
                        Divider()
                        Toggle("记录活动", isOn: $statsExpanded)
                    } label: {
                        HStack(spacing: 5) {
                            Text(sectionTitle).font(.headline)
                            Image(systemName: "chevron.down").font(.system(size: 10, weight: .medium))
                        }
                        .foregroundStyle(.primary)
                    }.accessibilityLabel("切换视图")
                }
            }
        }
    }

    private var memosTimeline: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 16) {
                if searchVisible {
                    pullSearchBar
                        .transition(.move(edge: .top).combined(with: .opacity))
                }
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
                .background {
                    GeometryReader { proxy in
                        Color.clear.preference(key: TimelineOffsetKey.self, value: proxy.frame(in: .named("timelineScroll")).minY)
                    }
                }
        }
        .coordinateSpace(name: "timelineScroll")
        .onPreferenceChange(TimelineOffsetKey.self) { minY in
            if minY > 26 && !searchVisible {
                withAnimation(.easeOut(duration: 0.2)) { searchVisible = true }
            } else if minY < -28 && searchVisible && search.isEmpty && !searchFocused {
                withAnimation(.easeOut(duration: 0.2)) { searchVisible = false }
            }
        }
        .scrollDismissesKeyboard(.interactively)
        .background(Theme.background)
        .refreshable { await store.refresh() }
        .safeAreaInset(edge: .bottom, spacing: 0) {
            captureBar
                .opacity(motion.mounted ? 0 : 1)
                .allowsHitTesting(!motion.mounted)
        }
    }

    private var pullSearchBar: some View {
        HStack(spacing: 10) {
            HStack(spacing: 8) {
                Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
                TextField("搜索记录与标签", text: $search)
                    .focused($searchFocused)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .submitLabel(.search)
                if !search.isEmpty {
                    Button { search = "" } label: {
                        Image(systemName: "xmark.circle.fill").foregroundStyle(.secondary)
                    }.accessibilityLabel("清空搜索")
                }
            }
            .font(.subheadline)
            .padding(.horizontal, 12).padding(.vertical, 10)
            .background(Theme.card, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            if searchFocused || !search.isEmpty {
                Button("取消") {
                    search = ""
                    searchFocused = false
                    withAnimation(.easeOut(duration: 0.2)) { searchVisible = false }
                }
                .font(.subheadline)
                .foregroundStyle(Theme.green)
            }
        }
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
                Image(systemName: "plus").font(.system(size: 16, weight: .semibold)).foregroundStyle(Theme.green)
                Text(store.draft.isEmpty && store.draftPhotos.isEmpty ? "此刻，想记点什么？" : "继续上次的草稿")
                    .font(.subheadline).foregroundStyle(.secondary)
                Spacer()
            }
            .padding(.horizontal, 18).padding(.vertical, 16)
            .background(Theme.card, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 20, style: .continuous).strokeBorder(Theme.green.opacity(0.14), lineWidth: 0.75))
            .shadow(color: Color.black.opacity(0.05), radius: 8, y: 2)
            .padding(.horizontal, Theme.pageInset).padding(.top, 10).padding(.bottom, 12)
        }
        .buttonStyle(.plain)
        .background(
            LinearGradient(colors: [Theme.background.opacity(0), Theme.background.opacity(0.94), Theme.background],
                           startPoint: .top, endPoint: .bottom)
                .ignoresSafeArea(edges: .bottom)
        )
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

private struct TimelineOffsetKey: PreferenceKey {
    static var defaultValue: CGFloat = 0
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) { value = nextValue() }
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
