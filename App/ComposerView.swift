import SwiftUI
import PhotosUI

struct ComposerView: View {
    @EnvironmentObject private var store: MemoStore
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var scenePhase
    var memo: Memo? = nil
    var initial: String = ""
    var captureID: UUID? = nil
    var defaultSpace: String? = nil
    var embedded = false
    var fullScreen = false
    var closeRequested = false
    var onClose: (() -> Void)? = nil
    @State private var text = ""
    @State private var visibility = "PRIVATE"
    @State private var visibilityChosen = false
    @State private var selectedSpace = ""
    @State private var busy = false
    @State private var tags = false
    @State private var confirmClose = false
    @State private var initialized = false
    @State private var photoSelection: [PhotosPickerItem] = []
    @State private var photos: [PendingPhoto] = []
    @State private var loadingPhotos = false
    @State private var saveError: String?
    @State private var submitted = false
    @State private var suggesting = false
    @State private var suggestionRequested = false
    @State private var suggestedTags: [String] = []
    @State private var suggestionError: String?
    @State private var suggestionTask: Task<Void, Never>?
    @State private var focusTask: Task<Void, Never>?
    @FocusState private var focused: Bool

    var body: some View {
        Group {
            if embedded {
                VStack(alignment: .leading, spacing: 0) {
                    Capsule()
                        .fill(Color.secondary.opacity(0.32))
                        .frame(width: 36, height: 4)
                        .frame(maxWidth: .infinity)
                        .padding(.top, 10)
                        .padding(.bottom, 4)
                    content
                }
            } else {
                NavigationStack {
                    content.background(Theme.card)
                        .navigationTitle("编辑记录").navigationBarTitleDisplayMode(.inline)
                        .toolbar {
                            ToolbarItem(placement: .cancellationAction) {
                                Button("取消") {
                                    if hasUnsavedEdits { confirmClose = true } else { closeEditor() }
                                }.disabled(busy)
                            }
                            ToolbarItem(placement: .confirmationAction) {
                                Button(action: save) { if busy { ProgressView() } else { Text("保存").fontWeight(.semibold) } }
                                    .disabled(cannotSave)
                            }
                        }
                }
            }
        }
            .onAppear(perform: initialize)
            .onChange(of: closeRequested) { _, closing in
                if closing {
                    saveNewDraft(); focusTask?.cancel(); focused = false
                } else { focusEditor() }
            }
            .onChange(of: captureID) { _, _ in
                guard initialized, memo == nil, !initial.isEmpty else { return }
                text += (text.isEmpty ? "" : "\n\n") + initial
                saveNewDraft()
            }
            .task {
                guard memo == nil else { return }
                await store.refreshDefaultVisibility()
                if !visibilityChosen { visibility = store.defaultVisibility }
            }
            .task(id: text) {
                guard memo == nil && initialized else { return }
                do {
                    try await Task.sleep(for: .milliseconds(300))
                    try Task.checkCancellation()
                    if !submitted && !busy { store.saveDraft(text, visibility: visibilityChosen ? visibility : nil) }
                } catch { /* A new keystroke replaces this pending draft save. */ }
            }
            .onChange(of: scenePhase) { _, phase in
                if phase != .active { saveNewDraft() }
            }
            .onDisappear {
                saveNewDraft()
                suggestionTask?.cancel()
                focusTask?.cancel()
            }
            .onChange(of: photoSelection) { _, items in loadPhotos(items) }
            .interactiveDismissDisabled(busy || hasUnsavedEdits)
            .confirmationDialog("放弃这次编辑？", isPresented: $confirmClose, titleVisibility: .visible) {
                Button("放弃修改", role: .destructive) { closeEditor() }
            }
    }

    private var content: some View {
        VStack(alignment: .leading, spacing: 0) {
            if embedded { embeddedMetaBar } else { header }
            if embedded && !fullScreen {
                editor.frame(height: 124)
            } else {
                editor.frame(minHeight: 124, maxHeight: .infinity)
            }
            if let saveError {
                Text(saveError).font(.caption).foregroundStyle(.red).padding(.horizontal, embedded ? 18 : 26).padding(.vertical, 6)
            }
            if embedded {
                if !photos.isEmpty || tags || suggestionRequested || suggesting {
                    ScrollView {
                        VStack(alignment: .leading, spacing: 0) {
                            if !photos.isEmpty { photoStrip }
                            if tags { existingTags }
                            if suggestionRequested || suggesting { suggestionPanel }
                        }
                    }.frame(maxHeight: 112)
                }
            } else {
                if !photos.isEmpty { photoStrip }
                if tags { existingTags }
                if suggestionRequested || suggesting { suggestionPanel }
            }
            formattingBar
        }
    }

    private var visibilityShortLabel: String {
        switch visibility {
        case "PUBLIC": return "公开"
        case "PROTECTED": return "登录可见"
        case "SPACE": return "空间可见"
        default: return "仅自己"
        }
    }

    private var embeddedMetaBar: some View {
        HStack(spacing: 8) {
            Menu {
                Button {
                    selectedSpace = ""
                    if visibility == "SPACE" { visibility = store.defaultVisibility }
                } label: {
                    Label("个人", systemImage: selectedSpace.isEmpty ? "checkmark" : "person")
                }
                ForEach(store.spaces) { space in
                    Button {
                        selectedSpace = space.name
                        if !visibilityChosen { visibility = "SPACE" }
                    } label: {
                        Label(space.title, systemImage: selectedSpace == space.name ? "checkmark" : "square.stack.3d.up")
                    }
                }
            } label: {
                HStack(spacing: 5) {
                    Image(systemName: selectedSpace.isEmpty ? "person" : "square.stack.3d.up")
                        .font(.system(size: 11, weight: .semibold))
                    Text(store.spaceTitle(for: selectedSpace) ?? "个人")
                        .font(.caption.weight(.medium))
                        .lineLimit(1)
                    Image(systemName: "chevron.down")
                        .font(.system(size: 9, weight: .semibold))
                }
                .foregroundStyle(selectedSpace.isEmpty ? Color.primary.opacity(0.72) : Theme.green)
                .padding(.horizontal, 10).padding(.vertical, 5)
                .background(selectedSpace.isEmpty ? Color.primary.opacity(0.06) : Theme.green.opacity(0.12), in: Capsule())
            }
            .disabled(busy)
            .accessibilityLabel("选择空间")

            Menu {
                Picker("可见性", selection: Binding(get: { visibility }, set: { visibility = $0; visibilityChosen = true })) {
                    Label("仅自己可见", systemImage: "lock").tag("PRIVATE")
                    if !selectedSpace.isEmpty {
                        Label("空间成员可见", systemImage: "square.stack.3d.up").tag("SPACE")
                    }
                    Label("登录用户可见", systemImage: "person.2").tag("PROTECTED")
                    Label("公开", systemImage: "globe").tag("PUBLIC")
                    if !["PRIVATE", "PROTECTED", "PUBLIC", "SPACE"].contains(visibility) {
                        Text("保留原可见性").tag(visibility)
                    }
                }
            } label: {
                HStack(spacing: 4) {
                    Image(systemName: visibilitySymbol).font(.system(size: 11, weight: .semibold))
                    Text(visibilityShortLabel).font(.caption.weight(visibility == "PUBLIC" ? .semibold : .medium)).lineLimit(1)
                    Image(systemName: "chevron.down").font(.system(size: 9, weight: .semibold))
                }
                .foregroundStyle(visibility == "PUBLIC" ? .white : (visibility == "SPACE" ? Theme.green : Color.secondary))
                .padding(.horizontal, 10).padding(.vertical, 5)
                .background(
                    visibility == "PUBLIC" ? Color.orange : (visibility == "SPACE" ? Theme.green.opacity(0.12) : Color.primary.opacity(0.05)),
                    in: Capsule()
                )
            }
            .disabled(busy)
            .accessibilityLabel("设置可见性")

            Spacer(minLength: 0)
        }
        .padding(.horizontal, 16)
        .padding(.top, 6)
        .padding(.bottom, 2)
    }
    private var cannotSave: Bool {
        busy || loadingPhotos || (text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && photos.isEmpty)
    }
    private func closeEditor() {
        saveNewDraft()
        if let onClose {
            onClose()
            focusTask?.cancel()
            focused = false
        } else { dismiss() }
    }

    private var header: some View {
        HStack {
            Picker("可见性", selection: Binding(get: { visibility }, set: { visibility = $0; visibilityChosen = true })) {
                Text("仅自己可见").tag("PRIVATE")
                Text("登录用户可见").tag("PROTECTED")
                Text("公开").tag("PUBLIC")
                if !["PRIVATE", "PROTECTED", "PUBLIC"].contains(visibility) {
                    Text(visibility == "SPACE" ? "保留空间可见性" : "保留原可见性").tag(visibility)
                }
            }.pickerStyle(.menu).font(.caption).tint(Theme.green).disabled(busy)
            Spacer()
            Text("\(text.count) 字").font(.caption).monospacedDigit().foregroundStyle(.secondary)
        }.padding(.horizontal, 20).padding(.top, 14)
    }

    private var editor: some View {
        ZStack(alignment: .topLeading) {
            if text.isEmpty {
                Text("现在的想法是…")
                    .font(.system(size: 17)).foregroundStyle(.tertiary).lineSpacing(6)
                    .padding(.horizontal, embedded ? 20 : 30).padding(.top, 12).allowsHitTesting(false)
            }
            TextEditor(text: $text).font(.system(size: 17)).lineSpacing(6)
                .scrollContentBackground(.hidden).padding(.horizontal, embedded ? 15 : 25).padding(.top, 4)
                .focused($focused).disabled(busy).accessibilityIdentifier("memoEditor")
        }
    }

    private var photoStrip: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 12) {
                ForEach(photos) { photo in
                    if let image = UIImage(data: photo.data) {
                        Image(uiImage: image).resizable().scaledToFill().frame(width: 82, height: 82)
                            .clipShape(RoundedRectangle(cornerRadius: 12))
                            .overlay(alignment: .topTrailing) {
                                Button {
                                    photos.removeAll { $0.id == photo.id }
                                    store.saveDraftPhotos(photos)
                                } label: {
                                    Image(systemName: "xmark.circle.fill").symbolRenderingMode(.palette)
                                        .foregroundStyle(.white, .black.opacity(0.5)).padding(4)
                                }.disabled(busy).accessibilityLabel("移除照片")
                            }
                    }
                }
            }.padding(.horizontal, 24)
        }.padding(.bottom, 14)
    }

    private var existingTags: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack {
                ForEach(store.tags, id: \.0) { tag in
                    Button("#" + tag.0) { insert("#" + tag.0 + " "); tags = false }
                        .font(.caption).padding(9).background(Theme.green.opacity(0.08), in: Capsule())
                }
                if store.tags.isEmpty {
                    Text("暂无标签").font(.caption).foregroundStyle(.secondary)
                }
            }.padding(.horizontal, 24)
        }.padding(.bottom, 12).disabled(busy)
    }

    private var suggestionPanel: some View {
        VStack(alignment: .leading, spacing: 10) {
            if suggesting {
                HStack(spacing: 8) { ProgressView().controlSize(.small); Text("正在建议标签…").font(.caption).foregroundStyle(.secondary) }
            } else if let suggestionError {
                Text(suggestionError).font(.caption).foregroundStyle(.red)
            } else if availableSuggestedTags.isEmpty {
                Text("没有新的标签建议。").font(.caption).foregroundStyle(.secondary)
            } else {
                FlowLayout(spacing: 7) {
                    ForEach(availableSuggestedTags, id: \.self) { tag in
                        Button("#" + tag) { insert("#" + tag + " ") }
                            .font(.caption).padding(.horizontal, 10).padding(.vertical, 7)
                            .background(Theme.green.opacity(0.08), in: Capsule()).disabled(busy)
                    }
                }
            }
        }.padding(.horizontal, 24).padding(.bottom, 14)
    }

    private var visibilitySymbol: String {
        switch visibility {
        case "PUBLIC": return "globe"
        case "PROTECTED", "SPACE": return "person.2"
        default: return "lock"
        }
    }

    private var formattingBar: some View {
        HStack(spacing: 20) {
            Button { tags.toggle() } label: { Image(systemName: "number") }.disabled(busy).accessibilityLabel("选择标签")
            if memo == nil && !store.demo {
                PhotosPicker(selection: $photoSelection, maxSelectionCount: max(1, 6 - photos.count), matching: .images) {
                    if loadingPhotos { ProgressView() } else { Image(systemName: "photo") }
                }.disabled(loadingPhotos || photos.count >= 6 || busy).accessibilityLabel("添加照片")
            }
            Menu {
                Button("插入列表", systemImage: "list.bullet") { insert("\n- ") }
                Button("插入待办", systemImage: "checklist") { insert("\n- [ ] ") }
                Button("插入引用", systemImage: "text.quote") { insert("\n> ") }
                Button("AI 建议标签", systemImage: "sparkles", action: requestSuggestions)
                    .disabled(suggesting || store.demo || text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            } label: { Image(systemName: "ellipsis").frame(width: 25, height: 28) }.disabled(busy).accessibilityLabel("更多编辑工具")
            Spacer(minLength: 4)
            if embedded {
                if !text.isEmpty {
                    Text("\(text.count)")
                        .font(.caption2).monospacedDigit().foregroundStyle(.tertiary)
                }
                Button(action: save) {
                    Group {
                        if busy { ProgressView().tint(.white) }
                        else { Image(systemName: "paperplane.fill").font(.system(size: 14, weight: .semibold)) }
                    }
                    .foregroundStyle(.white)
                    .frame(width: 48, height: 34)
                    .background(cannotSave ? Color.secondary.opacity(0.28) : Theme.green, in: Capsule())
                }.buttonStyle(.plain).disabled(cannotSave).accessibilityLabel("发布")
            }
        }.font(.system(size: 18)).foregroundStyle(.secondary)
            .padding(.horizontal, embedded ? 18 : 26).padding(.top, 8).padding(.bottom, 12)
    }
    private func focusEditor() {
        focusTask?.cancel()
        focusTask = Task { @MainActor in
            if embedded {
                try? await Task.sleep(for: .milliseconds(105))
            } else {
                await Task.yield()
            }
            guard !Task.isCancelled else { return }
            focused = true
        }
    }

    private var originalVisibility: String { memo?.visibility ?? "PRIVATE" }
    private var hasUnsavedEdits: Bool {
        guard let memo else { return false }
        return text != memo.content || visibility != originalVisibility
    }
    private var availableSuggestedTags: [String] {
        let present = Set(Memo(name: "draft", content: text).extractedTags)
        return suggestedTags.filter { !present.contains($0) }
    }

    private func initialize() {
        guard !initialized else { return }
        text = memo?.content ?? (initial.isEmpty ? store.draft : (store.draft.isEmpty ? initial : store.draft + "\n\n" + initial))
        photos = memo == nil ? store.draftPhotos : []
        selectedSpace = memo?.space ?? defaultSpace ?? ""
        visibility = memo?.visibility ?? store.draftVisibility ?? (selectedSpace.isEmpty ? store.defaultVisibility : "SPACE")
        visibilityChosen = memo == nil && store.draftVisibility != nil
        initialized = true
        #if DEBUG
        if !ProcessInfo.processInfo.arguments.contains("--capture") { focusEditor() }
        #else
        focusEditor()
        #endif
    }

    private func saveNewDraft() {
        if memo == nil && initialized && !submitted { store.saveDraft(text, visibility: visibilityChosen ? visibility : nil) }
    }

    private func save() {
        busy = true; saveError = nil
        Task { @MainActor in
            let success: Bool
            if let memo {
                let change: String? = visibility == originalVisibility ? nil : visibility
                success = await store.update(memo, content: text, visibility: change)
            } else {
                success = await store.enqueue(text, photos: photos, visibility: visibility, space: selectedSpace.isEmpty ? nil : selectedSpace)
            }
            busy = false
            if success {
                submitted = true
                UIImpactFeedbackGenerator(style: .light).impactOccurred()
                closeEditor()
            } else { saveError = store.error ?? "保存失败，请重试。" }
        }
    }

    private func requestSuggestions() {
        let content = text
        guard !content.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty, !suggesting, !busy else { return }
        suggesting = true; suggestionRequested = true; suggestionError = nil; suggestedTags = []
        suggestionTask = Task { @MainActor in
            defer { suggesting = false }
            do {
                let received = try await store.suggestedTags(content: content)
                try Task.checkCancellation()
                var seen = Set<String>()
                suggestedTags = received.compactMap { raw -> String? in
                    var tag = raw.trimmingCharacters(in: .whitespacesAndNewlines)
                    while tag.hasPrefix("#") { tag.removeFirst() }
                    guard !tag.isEmpty, !tag.contains("#"), !tag.contains(where: \.isWhitespace), seen.insert(tag).inserted else { return nil }
                    return tag
                }
            } catch {
                if !Task.isCancelled { suggestionError = "建议标签失败：" + error.localizedDescription }
            }
        }
    }

    private func loadPhotos(_ items: [PhotosPickerItem]) {
        guard !items.isEmpty else { return }
        loadingPhotos = true
        Task { @MainActor in
            defer { loadingPhotos = false; photoSelection = [] }
            for item in items.prefix(max(0, 6 - photos.count)) {
                do {
                    guard let data = try await item.loadTransferable(type: Data.self), let image = UIImage(data: data) else { throw ClientError.invalidResponse }
                    let ratio = min(1, 1800 / max(image.size.width, image.size.height))
                    let format = UIGraphicsImageRendererFormat(); format.scale = 1; format.opaque = true
                    let size = CGSize(width: image.size.width * ratio, height: image.size.height * ratio)
                    let resized = UIGraphicsImageRenderer(size: size, format: format).image { _ in image.draw(in: CGRect(origin: .zero, size: size)) }
                    guard let jpeg = resized.jpegData(compressionQuality: 0.8) else { throw ClientError.invalidResponse }
                    photos.append(PendingPhoto(data: jpeg)); store.saveDraftPhotos(photos)
                } catch { saveError = "无法读取照片：" + error.localizedDescription }
            }
        }
    }

    private func insert(_ value: String) {
        text += text.isEmpty || text.hasSuffix("\n") || value.hasPrefix("\n") ? value : " " + value
        focused = true
    }
}
