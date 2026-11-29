import SwiftUI
import PhotosUI

struct ComposerView: View {
    @EnvironmentObject private var store: MemoStore
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var scenePhase
    var memo: Memo? = nil
    var initial: String = ""
    var captureID: UUID? = nil
    @State private var text = ""
    @State private var visibility = "PRIVATE"
    @State private var visibilityChosen = false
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
    @FocusState private var focused: Bool

    var body: some View {
        NavigationStack {
            VStack(alignment: .leading, spacing: 0) {
                header
                editor
                if let saveError {
                    Text(saveError).font(.caption).foregroundStyle(.red).padding(.horizontal, 24).padding(.vertical, 8)
                }
                if !photos.isEmpty { photoStrip }
                if tags { existingTags }
                if suggestionRequested || suggesting { suggestionPanel }
                formattingBar
            }
            .background(Theme.card)
            .navigationTitle(memo == nil ? "新建记录" : "编辑记录").navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消") {
                        if hasUnsavedEdits { confirmClose = true }
                        else { dismiss() }
                    }.disabled(busy)
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(action: save) {
                        if busy { ProgressView() }
                        else { Text(memo == nil ? "记录" : "保存").fontWeight(.semibold) }
                    }.disabled(busy || loadingPhotos || (text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && photos.isEmpty))
                }
            }
            .onAppear(perform: initialize)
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
                    if !submitted && !busy { store.saveDraft(text) }
                } catch { /* A new keystroke replaces this pending draft save. */ }
            }
            .onChange(of: scenePhase) { _, phase in
                if phase != .active { saveNewDraft() }
            }
            .onDisappear {
                saveNewDraft()
                suggestionTask?.cancel()
            }
            .onChange(of: photoSelection) { _, items in loadPhotos(items) }
            .interactiveDismissDisabled(busy || hasUnsavedEdits)
            .confirmationDialog("放弃这次编辑？", isPresented: $confirmClose, titleVisibility: .visible) {
                Button("放弃修改", role: .destructive) { dismiss() }
            }
        }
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
            }.pickerStyle(.menu).font(.caption).tint(.indigo).disabled(busy)
            Spacer()
            Text("\(text.count) 字").font(.caption).monospacedDigit().foregroundStyle(.secondary)
        }.padding(.horizontal, 20).padding(.top, 14)
    }

    private var editor: some View {
        ZStack(alignment: .topLeading) {
            if text.isEmpty {
                Text("写下记录…\n\n使用 #标签 整理内容。")
                    .font(.system(size: 18)).foregroundStyle(.tertiary).lineSpacing(10)
                    .padding(.horizontal, 29).padding(.top, 22).allowsHitTesting(false)
            }
            TextEditor(text: $text).font(.system(size: 18)).lineSpacing(8)
                .scrollContentBackground(.hidden).padding(.horizontal, 24).padding(.top, 14)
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
                        .font(.caption).padding(9).background(Color.indigo.opacity(0.08), in: Capsule())
                }
                if store.tags.isEmpty {
                    Text("输入 #标签，使用 / 连接层级。").font(.caption).foregroundStyle(.secondary)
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
                Text("点击标签添加到正文").font(.caption).foregroundStyle(.secondary)
                FlowLayout(spacing: 7) {
                    ForEach(availableSuggestedTags, id: \.self) { tag in
                        Button("#" + tag) { insert("#" + tag + " ") }
                            .font(.caption).padding(.horizontal, 10).padding(.vertical, 7)
                            .background(Color.indigo.opacity(0.08), in: Capsule()).disabled(busy)
                    }
                }
            }
        }.padding(.horizontal, 24).padding(.bottom, 14)
    }

    private var formattingBar: some View {
        HStack(spacing: 22) {
            PasteButton(payloadType: String.self) { values in
                insert(values.joined(separator: "\n"))
            }.labelStyle(.iconOnly).disabled(busy).accessibilityLabel("粘贴收集文字")
            if memo == nil && !store.demo {
                PhotosPicker(selection: $photoSelection, maxSelectionCount: max(1, 6 - photos.count), matching: .images) {
                    if loadingPhotos { ProgressView() } else { Image(systemName: "photo") }
                }.disabled(loadingPhotos || photos.count >= 6 || busy).accessibilityLabel("添加照片")
            }
            Button { tags.toggle() } label: { Image(systemName: "number") }.disabled(busy).accessibilityLabel("选择标签")
            Button { insert("\n- [ ] ") } label: { Image(systemName: "checklist") }.disabled(busy).accessibilityLabel("插入待办")
            Button { insert("\n> ") } label: { Image(systemName: "text.quote") }.disabled(busy).accessibilityLabel("插入引用")
            Spacer(minLength: 8)
            Button(action: requestSuggestions) {
                Label("建议标签", systemImage: "sparkles").font(.caption)
            }.disabled(suggesting || busy || store.demo || text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
        }.font(.title3).foregroundStyle(.secondary).padding(.horizontal, 24).padding(.vertical, 20)
            .background(Theme.background.opacity(0.5))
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
        visibility = memo?.visibility ?? store.defaultVisibility
        initialized = true
        #if DEBUG
        focused = !ProcessInfo.processInfo.arguments.contains("--capture")
        #else
        focused = true
        #endif
    }

    private func saveNewDraft() {
        if memo == nil && initialized && !submitted { store.saveDraft(text) }
    }

    private func save() {
        busy = true; saveError = nil
        Task { @MainActor in
            let success: Bool
            if let memo {
                let change: String? = visibility == originalVisibility ? nil : visibility
                success = await store.update(memo, content: text, visibility: change)
            } else {
                success = await store.enqueue(text, photos: photos, visibility: visibility)
            }
            busy = false
            if success {
                submitted = true
                UIImpactFeedbackGenerator(style: .light).impactOccurred()
                dismiss()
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
