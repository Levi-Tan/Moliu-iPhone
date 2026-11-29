import SwiftUI

struct HomeView: View {
    @EnvironmentObject private var store: MemoStore
    @EnvironmentObject private var route: CaptureRoute
    @EnvironmentObject private var ai: AIWorkspace
    @Environment(\.scenePhase) private var scenePhase
    private enum SpaceScope: Equatable {
        case all
        case personal
        case space(String)
        var spaceName: String? {
            if case .space(let name) = self { return name }
            return nil
        }
    }

    @State private var tab = 0
    @State private var search = ""
    @State private var searchVisible = false
    @FocusState private var searchFocused: Bool
    @State private var selectedTag: String?
    @State private var selectedDate: Date?
    @State private var spaceScope: SpaceScope = .all
    @State private var creatingSpace = false
    @State private var newSpaceTitle = ""
    @State private var settings = false
    @State private var statsExpanded = false
    @StateObject private var motion = ComposerMotion()
    @State private var composerHeight: CGFloat = 212
    @State private var composerFullScreen = false
    @State private var dragOffset: CGFloat = 0
    @State private var toast: String?
    @State private var toastTask: Task<Void, Never>?

    private let collapsedBarHeight: CGFloat = 54

    var body: some View {
        GeometryReader { geometry in
            ZStack(alignment: .bottom) {
                page
                    .allowsHitTesting(!motion.mounted)
                    .accessibilityHidden(motion.mounted)

                if motion.mounted {
                    Color.black.opacity(motion.presented ? 0.40 : 0)
                        .ignoresSafeArea()
                        .onTapGesture(perform: requestClose)

                    morphingComposer(containerHeight: geometry.size.height)
                        .padding(.horizontal, composerFullScreen ? 0 : Theme.pageInset)
                        .padding(.bottom, motion.presented ? (composerFullScreen ? motion.keyboardHeight : max(10, motion.keyboardHeight + 10)) : 12)
                        .offset(y: dragOffset)
                        .gesture(
                            DragGesture(minimumDistance: 12)
                                .onChanged { value in
                                    if value.translation.height > 0 {
                                        dragOffset = value.translation.height
                                    } else if !composerFullScreen {
                                        dragOffset = max(-42, value.translation.height * 0.35)
                                    }
                                }
                                .onEnded { value in
                                    if !composerFullScreen && (value.translation.height < -48 || value.predictedEndTranslation.height < -100) {
                                        UIImpactFeedbackGenerator(style: .light).impactOccurred()
                                        withAnimation(.spring(response: 0.32, dampingFraction: 0.88)) {
                                            dragOffset = 0
                                            composerFullScreen = true
                                        }
                                    } else if value.translation.height > 56 || value.predictedEndTranslation.height > 120 {
                                        if composerFullScreen {
                                            UIImpactFeedbackGenerator(style: .light).impactOccurred()
                                            withAnimation(.spring(response: 0.30, dampingFraction: 0.88)) {
                                                dragOffset = 0
                                                composerFullScreen = false
                                            }
                                        } else {
                                            dragOffset = 0
                                            requestClose()
                                        }
                                    } else {
                                        withAnimation(.spring(response: 0.25, dampingFraction: 0.85)) {
                                            dragOffset = 0
                                        }
                                    }
                                }
                        )
                }

                if let toast {
                    Text(toast)
                        .font(.caption.weight(.medium))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 14).padding(.vertical, 8)
                        .background(Color.black.opacity(0.78), in: Capsule())
                        .padding(.bottom, 86)
                        .transition(.move(edge: .bottom).combined(with: .opacity))
                        .allowsHitTesting(false)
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
        .onChange(of: route.review) { _, open in
            if open {
                switchTab(2)
                route.review = false
            }
        }
        .onAppear {
            if route.compose { openEditor() }
            if route.review { switchTab(2); route.review = false }
        }
        .onChange(of: motion.mounted) { _, mounted in
            if !mounted {
                route.prefill = ""
                dragOffset = 0
                composerFullScreen = false
            }
        }
        .onChange(of: statsExpanded) { _, expanded in
            if expanded && tab != 0 { switchTab(0) }
        }
        .sheet(isPresented: $settings) { SettingsView() }
        .alert("新建空间", isPresented: $creatingSpace) {
            TextField("空间名称，例如 日程", text: $newSpaceTitle)
            Button("取消", role: .cancel) { newSpaceTitle = "" }
            Button("创建") {
                let title = newSpaceTitle.trimmingCharacters(in: .whitespacesAndNewlines)
                newSpaceTitle = ""
                guard !title.isEmpty else { return }
                Task {
                    if let created = await store.createSpace(title: title) {
                        withAnimation(.spring(response: 0.30, dampingFraction: 0.90)) {
                            spaceScope = .space(created.name)
                            selectedTag = nil
                            selectedDate = nil
                            tab = 0
                        }
                    }
                }
            }
        }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active {
                Task { await store.refresh() }
            }
        }
        .task {
            await store.refresh()
            #if DEBUG
            if ProcessInfo.processInfo.arguments.contains("--settings") { settings = true }
            #endif
        }
    }

    private func switchTab(_ next: Int) {
        UISelectionFeedbackGenerator().selectionChanged()
        withAnimation(.spring(response: 0.30, dampingFraction: 0.90)) {
            tab = next
        }
    }

    private func showToast(_ message: String) {
        toastTask?.cancel()
        withAnimation(.easeOut(duration: 0.2)) { toast = message }
        toastTask = Task { @MainActor in
            try? await Task.sleep(for: .seconds(1.5))
            guard !Task.isCancelled else { return }
            withAnimation(.easeIn(duration: 0.2)) { toast = nil }
        }
    }

    private func openEditor() {
        if tab != 0 { switchTab(0) }
        settings = false; searchFocused = false
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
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
        default:
            switch spaceScope {
            case .all: return "墨流"
            case .personal: return "个人"
            case .space(let name): return store.spaceTitle(for: name) ?? "空间"
            }
        }
    }

    /// Clean bottom-anchored box expansion before the keyboard rises; pull grabber up for full-screen editing.
    private func morphingComposer(containerHeight: CGFloat) -> some View {
        let fullHeight = max(280, containerHeight - motion.keyboardHeight)
        let expandedHeight = composerFullScreen ? fullHeight : max(composerHeight, 232)
        let cornerRadius: CGFloat = composerFullScreen ? 16 : 20
        return ZStack(alignment: .top) {
            ComposerView(initial: route.prefill, captureID: route.captureID, defaultSpace: spaceScope.spaceName, embedded: true,
                         fullScreen: composerFullScreen, closeRequested: motion.closing, onClose: requestClose)
                .fixedSize(horizontal: false, vertical: !composerFullScreen)
                .background {
                    GeometryReader { proxy in
                        Color.clear
                            .onAppear { if !composerFullScreen && proxy.size.height > 120 { composerHeight = proxy.size.height } }
                            .onChange(of: proxy.size.height) { _, h in
                                if !composerFullScreen && h > 120 && motion.presented {
                                    withAnimation(.easeOut(duration: 0.18)) { composerHeight = h }
                                }
                            }
                    }
                }
                .opacity(motion.presented ? 1 : 0)

            captureBarLabel
                .frame(height: collapsedBarHeight)
                .opacity(motion.presented ? 0 : 1)
                .allowsHitTesting(false)
        }
        .frame(maxWidth: .infinity)
        .frame(height: motion.presented ? expandedHeight : collapsedBarHeight, alignment: .top)
        .background(Theme.card)
        .clipShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                .strokeBorder(motion.presented ? Color.primary.opacity(0.08) : Theme.green.opacity(0.14), lineWidth: 0.75)
        )
        .shadow(color: Color.black.opacity(motion.presented ? 0.16 : 0.05), radius: motion.presented ? 20 : 8, y: motion.presented ? 8 : 2)
    }

    private var page: some View {
        NavigationStack {
            ZStack {
                memosTimeline
                    .opacity(tab == 0 ? 1 : 0)
                    .offset(y: tab == 0 ? 0 : 8)
                    .allowsHitTesting(tab == 0)
                    .accessibilityHidden(tab != 0)

                if tab == 1 {
                    TagsView { tag in
                        withAnimation(.spring(response: 0.30, dampingFraction: 0.90)) {
                            selectedTag = tag; selectedDate = nil; spaceScope = .all; tab = 0
                        }
                    }
                    .transition(.opacity.combined(with: .offset(y: 10)))
                }

                if tab == 2 {
                    ReviewView(
                        onTag: { tag in
                            withAnimation(.spring(response: 0.30, dampingFraction: 0.90)) {
                                selectedTag = tag; selectedDate = nil; spaceScope = .all; tab = 0
                            }
                        },
                        onToast: showToast
                    )
                    .transition(.opacity.combined(with: .offset(y: 10)))
                }
            }
            .animation(.spring(response: 0.30, dampingFraction: 0.90), value: tab)
            .background(Theme.background)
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
                            withAnimation(.spring(response: 0.30, dampingFraction: 0.90)) {
                                tab = 0; spaceScope = .all; selectedTag = nil; selectedDate = nil; statsExpanded = false
                            }
                        } label: {
                            Label("全部记录 · \(store.memos.count)", systemImage: tab == 0 && spaceScope == .all && selectedTag == nil && selectedDate == nil ? "checkmark" : "rectangle.stack")
                        }
                        Button { switchTab(1) } label: {
                            Label("标签 · \(store.tags.count)", systemImage: tab == 1 ? "checkmark" : "number")
                        }
                        Button { switchTab(2) } label: {
                            Label("回顾", systemImage: tab == 2 ? "checkmark" : "clock.arrow.circlepath")
                        }
                        if !store.spaces.isEmpty || store.account?.api == "/api" {
                            Section("空间") {
                                let personalCount = store.memos.filter { $0.space == nil || $0.space?.isEmpty == true }.count
                                Button {
                                    withAnimation(.spring(response: 0.30, dampingFraction: 0.90)) {
                                        spaceScope = .personal; selectedTag = nil; selectedDate = nil; tab = 0
                                    }
                                } label: {
                                    Label("个人 · \(personalCount)", systemImage: tab == 0 && spaceScope == .personal ? "checkmark" : "person")
                                }
                                ForEach(store.spaces) { space in
                                    let count = store.memos.filter { $0.space == space.name }.count
                                    Button {
                                        withAnimation(.spring(response: 0.30, dampingFraction: 0.90)) {
                                            spaceScope = .space(space.name); selectedTag = nil; selectedDate = nil; tab = 0
                                        }
                                    } label: {
                                        Label("\(space.title) · \(count)", systemImage: tab == 0 && spaceScope == .space(space.name) ? "checkmark" : "square.stack.3d.up")
                                    }
                                }
                                Button {
                                    newSpaceTitle = ""
                                    creatingSpace = true
                                } label: {
                                    Label("新建空间…", systemImage: "plus")
                                }
                            }
                        }
                        Divider()
                        Toggle("记录活动", isOn: $statsExpanded)
                    } label: {
                        HStack(spacing: 5) {
                            Text(sectionTitle).font(.headline).contentTransition(.numericText())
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
                if selectedTag != nil || selectedDate != nil || spaceScope != .all || !search.isEmpty {
                    HStack(spacing: 8) {
                        if spaceScope == .personal {
                            Label("个人", systemImage: "person").font(.caption.weight(.medium))
                                .padding(.horizontal, 10).padding(.vertical, 5)
                                .background(Theme.green.opacity(0.10), in: Capsule())
                        } else if let spaceTitle = store.spaceTitle(for: spaceScope.spaceName) {
                            Label(spaceTitle, systemImage: "square.stack.3d.up").font(.caption.weight(.medium))
                                .padding(.horizontal, 10).padding(.vertical, 5)
                                .background(Theme.green.opacity(0.10), in: Capsule())
                        }
                        if let selectedTag {
                            Text("# " + selectedTag).font(.caption.weight(.medium))
                                .padding(.horizontal, 10).padding(.vertical, 5)
                                .background(Theme.green.opacity(0.10), in: Capsule())
                        }
                        if !search.isEmpty {
                            Text("搜索「\(search)」").font(.caption.weight(.medium))
                        }
                        Spacer()
                        Text("\(filtered.count) 条").font(.caption).foregroundStyle(.secondary)
                        if selectedTag != nil || selectedDate != nil || spaceScope != .all {
                            Button {
                                withAnimation(.spring(response: 0.28, dampingFraction: 0.90)) {
                                    selectedTag = nil; selectedDate = nil; spaceScope = .all
                                }
                            } label: { Image(systemName: "xmark.circle.fill").font(.system(size: 16)) }
                                .accessibilityLabel("清除筛选")
                        }
                    }.foregroundStyle(Theme.green).padding(.horizontal, 2)
                }
                if statsExpanded { activityPanel }
                if let selectedDate {
                    Label(selectedDate.formatted(date: .complete, time: .omitted), systemImage: "calendar").font(.caption).foregroundStyle(Theme.green).padding(.horizontal, 4)
                }
                if store.loading && store.memos.isEmpty { ProgressView("正在读取记录…").frame(maxWidth: .infinity).padding(40) }
                else if filtered.isEmpty {
                    VStack(spacing: 14) {
                        ContentUnavailableView(
                            hasFilter ? (spaceScope.spaceName != nil && search.isEmpty && selectedTag == nil ? "这个空间还没有记录" : "没有匹配的记录") : "还没有记录",
                            systemImage: hasFilter ? (spaceScope.spaceName != nil && search.isEmpty && selectedTag == nil ? "square.stack.3d.up" : "magnifyingglass") : "square.and.pencil"
                        )
                        if let spaceTitle = store.spaceTitle(for: spaceScope.spaceName), search.isEmpty, selectedTag == nil {
                            Button { route.compose = true } label: {
                                Label("在「\(spaceTitle)」中写第一条", systemImage: "plus")
                                    .font(.subheadline.weight(.medium))
                                    .padding(.horizontal, 16).padding(.vertical, 10)
                                    .foregroundStyle(.white)
                                    .background(Theme.green, in: Capsule())
                            }.buttonStyle(.plain)
                        }
                    }.padding(.top, 20)
                }
                ForEach(filtered) { memo in
                    MemoCard(memo: memo,
                             onTag: { selectedTag = $0; selectedDate = nil },
                             onSpace: { space in
                                 UISelectionFeedbackGenerator().selectionChanged()
                                 withAnimation(.spring(response: 0.30, dampingFraction: 0.90)) {
                                     spaceScope = .space(space); selectedTag = nil; selectedDate = nil
                                 }
                             },
                             onToast: showToast)
                }
            }.padding(.horizontal, Theme.pageInset).padding(.top, 10).padding(.bottom, 16)
                .background {
                    GeometryReader { proxy in
                        Color.clear.preference(key: TimelineOffsetKey.self, value: proxy.frame(in: .named("timelineScroll")).minY)
                    }
                }
        }
        .modifier(PullSearchScrollModifier(searchVisible: $searchVisible, search: $search, searchFocused: searchFocused, isRefreshing: store.loading))
        .scrollDismissesKeyboard(.interactively)
        .background(Theme.background)
        .refreshable {
            await store.refresh()
        }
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
            Button("取消") {
                search = ""
                searchFocused = false
                withAnimation(.easeOut(duration: 0.2)) { searchVisible = false }
            }
            .font(.subheadline)
            .foregroundStyle(Theme.green)
        }
    }

    private var hasFilter: Bool { !search.isEmpty || selectedTag != nil || selectedDate != nil || spaceScope != .all }
    private var filtered: [Memo] {
        store.memos.filter { memo in
            let matchesSpace: Bool
            switch spaceScope {
            case .all: matchesSpace = true
            case .personal: matchesSpace = (memo.space == nil || memo.space?.isEmpty == true)
            case .space(let name): matchesSpace = memo.space == name
            }
            return matchesSpace &&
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

    private var capturePlaceholder: String {
        if !store.draft.isEmpty || !store.draftPhotos.isEmpty { return "继续上次的草稿" }
        if let spaceTitle = store.spaceTitle(for: spaceScope.spaceName) { return "在「\(spaceTitle)」中记一条…" }
        return "此刻，想记点什么？"
    }

    private var captureBarLabel: some View {
        HStack(spacing: 12) {
            Image(systemName: "plus").font(.system(size: 16, weight: .semibold)).foregroundStyle(Theme.green)
            Text(capturePlaceholder)
                .font(.subheadline).foregroundStyle(.secondary)
            Spacer()
        }
        .padding(.horizontal, 18)
    }

    private var captureBar: some View {
        Button { route.compose = true } label: {
            captureBarLabel
                .frame(height: collapsedBarHeight)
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

private struct PullSearchScrollModifier: ViewModifier {
    @Binding var searchVisible: Bool
    @Binding var search: String
    var searchFocused: Bool
    var isRefreshing: Bool

    func body(content: Content) -> some View {
        if #available(iOS 18.0, *) {
            content.onScrollGeometryChange(for: CGFloat.self) { geometry in
                geometry.contentOffset.y + geometry.contentInsets.top
            } action: { _, offset in
                if offset < -12 && !searchVisible && !isRefreshing {
                    withAnimation(.easeOut(duration: 0.2)) { searchVisible = true }
                } else if offset > 44 && searchVisible && search.isEmpty && !searchFocused {
                    withAnimation(.easeOut(duration: 0.2)) { searchVisible = false }
                }
            }
        } else {
            content
                .coordinateSpace(name: "timelineScroll")
                .onPreferenceChange(TimelineOffsetKey.self) { minY in
                    if minY > 14 && !searchVisible && !isRefreshing {
                        withAnimation(.easeOut(duration: 0.2)) { searchVisible = true }
                    } else if minY < -44 && searchVisible && search.isEmpty && !searchFocused {
                        withAnimation(.easeOut(duration: 0.2)) { searchVisible = false }
                    }
                }
        }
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
