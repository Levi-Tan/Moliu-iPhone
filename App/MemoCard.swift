import SwiftUI
import ImageIO
import QuickLook

struct MemoCard: View {
    @EnvironmentObject private var store: MemoStore
    var memo: Memo
    var onTag: ((String) -> Void)?
    var onSpace: ((String) -> Void)? = nil
    var onToast: ((String) -> Void)? = nil
    @State private var editing = false
    @State private var confirmDelete = false
    @State private var expanded = false
    @State private var busy = false
    @State private var details = false
    @State private var renderedTextHeight: CGFloat = 0
    @State private var fullTextHeight: CGFloat = 0
    @State private var collapsedTextHeight: CGFloat = 0
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                if memo.visibility == "PUBLIC" {
                    Label("公开", systemImage: "globe")
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 7).padding(.vertical, 2.5)
                        .background(Color.orange, in: Capsule())
                        .lineLimit(1).layoutPriority(2)
                } else {
                    Label(visibilityLabel, systemImage: visibilitySymbol)
                        .lineLimit(1).layoutPriority(1)
                }
                if let space = memo.space, let spaceTitle = store.spaceTitle(for: space) {
                    Button { onSpace?(space) } label: {
                        Label(spaceTitle, systemImage: "square.stack.3d.up")
                            .lineLimit(1)
                            .foregroundStyle(Theme.green)
                    }.buttonStyle(.plain)
                }
                if memo.pinned == true { Image(systemName: "pin.fill").foregroundStyle(Theme.green).accessibilityLabel("已置顶") }
                if memo.state == "ARCHIVED" { Image(systemName: "archivebox").accessibilityLabel("已归档") }
                Spacer(minLength: 4)
                Text(formattedDate).lineLimit(1).minimumScaleFactor(0.85)
                if busy { ProgressView().controlSize(.mini) }
                actions
            }.font(.caption2).foregroundStyle(.secondary)
            if !memo.extractedTags.isEmpty {
                FlowLayout(spacing: 7) {
                    ForEach(memo.extractedTags, id: \.self) { tag in
                        Button { onTag?(tag) } label: {
                            Text("# " + tag).font(.caption).foregroundStyle(Theme.green).padding(.vertical, 2).padding(.trailing, 7)
                        }.buttonStyle(.plain)
                    }
                }
            }
            if !markdown.characters.isEmpty { memoText }
            if let attachments = memo.attachments, !attachments.isEmpty {
                let images = attachments.filter { $0.type.hasPrefix("image/") }
                let files = attachments.filter { !$0.type.hasPrefix("image/") }
                if !images.isEmpty {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 8) {
                            ForEach(images) { attachment in
                                AttachmentThumbnail(attachment: attachment)
                            }
                        }
                    }
                }
                if !files.isEmpty {
                    VStack(spacing: 6) {
                        ForEach(files) { attachment in
                            FileAttachmentRow(attachment: attachment)
                        }
                    }
                    .padding(.top, 2)
                }
            }
        }.padding(.horizontal, 16).padding(.top, 8).padding(.bottom, 18)
            .background(Theme.card, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).strokeBorder(Color.primary.opacity(0.045), lineWidth: 0.6))
            .task {
                #if DEBUG
                if memo.name == "demo/fold" && ProcessInfo.processInfo.arguments.contains("--fold-check") {
                    for _ in 0..<100 {
                        if collapsedTextHeight > 0 && fullTextHeight > collapsedTextHeight + 1 { break }
                        try? await Task.sleep(for: .milliseconds(30))
                    }
                    precondition(fullTextHeight > collapsedTextHeight + 1, "Long memo must expose expansion")
                    let shortHeight = collapsedTextHeight
                    withAnimation(.easeInOut(duration: 0.2)) { expanded = true }
                    for _ in 0..<100 {
                        if renderedTextHeight > shortHeight + 1 { break }
                        try? await Task.sleep(for: .milliseconds(30))
                    }
                    precondition(renderedTextHeight > shortHeight + 1, "Expansion must reveal full text")
                    withAnimation(.easeInOut(duration: 0.2)) { expanded = false }
                    for _ in 0..<100 {
                        if abs(renderedTextHeight - shortHeight) < 1 { break }
                        try? await Task.sleep(for: .milliseconds(30))
                    }
                    precondition(abs(renderedTextHeight - shortHeight) < 1, "Collapse must restore six-line height")
                    print("PASS: measured long memo expands and returns to its collapsed height"); fflush(stdout)
                }
                #endif
            }
            .sheet(isPresented: $editing) { ComposerView(memo: memo) }
            .sheet(isPresented: $details) { RelatedMemosView(memoID: memo.id) }
            .confirmationDialog("删除这条记录？", isPresented: $confirmDelete, titleVisibility: .visible) {
                Button("删除记录", role: .destructive) { Task { await store.delete(memo) } }
            }
    }
    private var bodyText: Text {
        Text(markdown).font(.system(size: 16))
    }
    private var isTruncated: Bool {
        collapsedTextHeight > 0 && fullTextHeight > collapsedTextHeight + 2
    }
    private var memoText: some View {
        VStack(alignment: .leading, spacing: 4) {
            bodyText.lineSpacing(5).lineLimit(expanded ? nil : 6)
                .frame(maxWidth: .infinity, alignment: .leading).textSelection(.enabled)
                .background {
                    GeometryReader { size in
                        Color.clear
                            .onAppear {
                                renderedTextHeight = size.size.height
                                if !expanded { collapsedTextHeight = size.size.height }
                            }
                            .onChange(of: size.size.height) { _, height in
                                renderedTextHeight = height
                                if !expanded { collapsedTextHeight = height }
                            }
                            .onChange(of: memo.content) { _, _ in
                                renderedTextHeight = size.size.height
                                if !expanded { collapsedTextHeight = size.size.height }
                            }
                    }
                }
                .background(alignment: .topLeading) {
                    bodyText.lineSpacing(5).fixedSize(horizontal: false, vertical: true)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background {
                            GeometryReader { size in
                                Color.clear
                                    .onAppear { fullTextHeight = size.size.height }
                                    .onChange(of: size.size.height) { _, height in fullTextHeight = height }
                                    .onChange(of: memo.content) { _, _ in fullTextHeight = size.size.height }
                            }
                        }
                        .opacity(0).accessibilityHidden(true).allowsHitTesting(false)
                }
                .overlay(alignment: .bottom) {
                    if isTruncated && !expanded {
                        LinearGradient(colors: [Theme.card.opacity(0), Theme.card.opacity(0.92)], startPoint: .top, endPoint: .bottom)
                            .frame(height: 22)
                            .allowsHitTesting(false)
                    }
                }
            if expanded || isTruncated {
                Button {
                    UIImpactFeedbackGenerator(style: .light).impactOccurred()
                    withAnimation(.easeInOut(duration: 0.22)) { expanded.toggle() }
                } label: {
                    HStack(spacing: 4) {
                        Text(expanded ? "收起" : "展开全文")
                        Image(systemName: expanded ? "chevron.up" : "chevron.down").font(.system(size: 9, weight: .semibold))
                    }
                    .font(.caption.weight(.medium))
                    .padding(.vertical, 6)
                    .contentShape(Rectangle())
                }
                .foregroundStyle(Theme.green)
                .buttonStyle(.plain)
                .accessibilityLabel(expanded ? "收起正文" : "展开完整正文")
            }
        }
        .onChange(of: memo.id) { _, _ in expanded = false }
    }
    private var actions: some View {
        Menu {
            Button("查看相关记录", systemImage: "point.3.connected.trianglepath.dotted") { details = true }
            Button("编辑", systemImage: "pencil") { editing = true }
            Button(memo.pinned == true ? "取消置顶" : "置顶", systemImage: "pin") {
                busy = true
                Task { _ = await store.update(memo, pinned: !(memo.pinned ?? false)); busy = false }
            }
            Button(memo.state == "ARCHIVED" ? "恢复记录" : "归档", systemImage: memo.state == "ARCHIVED" ? "arrow.uturn.backward" : "archivebox") {
                busy = true
                Task {
                    _ = await store.update(memo, state: memo.state == "ARCHIVED" ? "NORMAL" : "ARCHIVED")
                    busy = false
                }
            }
            ShareLink(item: memo.content) { Label("分享文字", systemImage: "square.and.arrow.up") }
            Button("复制", systemImage: "doc.on.doc") {
                UIPasteboard.general.string = memo.content
                UINotificationFeedbackGenerator().notificationOccurred(.success)
                onToast?("已复制")
            }
            Divider()
            Button("删除", systemImage: "trash", role: .destructive) { confirmDelete = true }
        } label: { Image(systemName: "ellipsis").font(.system(size: 16)).frame(width: 36, height: 28).contentShape(Rectangle().inset(by: -8)) }
            .accessibilityLabel("记录操作").disabled(busy)
    }

    private var formattedDate: String {
        let sameYear = Calendar.current.isDate(memo.date, equalTo: Date(), toGranularity: .year)
        if sameYear {
            return memo.date.formatted(.dateTime.month().day().hour().minute())
        }
        return memo.date.formatted(.dateTime.year().month().day().hour().minute())
    }

    private var visibilityLabel: String {
        switch memo.visibility {
        case "PRIVATE": return "仅自己"
        case "PROTECTED": return "登录可见"
        case "PUBLIC": return "公开"
        case "SPACE": return "空间可见"
        default: return "可见性未知"
        }
    }
    private var visibilitySymbol: String {
        switch memo.visibility {
        case "PRIVATE": return "lock"
        case "PROTECTED", "SPACE": return "person.2"
        case "PUBLIC": return "globe"
        default: return "questionmark.circle"
        }
    }
    private var markdown: AttributedString {
        let content = memo.content.components(separatedBy: .newlines).filter { line in
            let words = line.split(whereSeparator: \.isWhitespace)
            return words.isEmpty || !words.allSatisfy { $0.hasPrefix("#") && $0.count > 1 && !$0.hasPrefix("##") }
        }.joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
        return (try? AttributedString(markdown: content, options: .init(interpretedSyntax: .inlineOnlyPreservingWhitespace))) ?? AttributedString(content)
    }
}

private struct RelatedMemosView: View {
    @EnvironmentObject private var store: MemoStore
    @Environment(\.dismiss) private var dismiss
    var memoID: String
    var body: some View {
        NavigationStack {
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 16) {
                    if let memo = (store.memos + store.archived).first(where: { $0.id == memoID }) {
                        MemoCard(memo: memo)
                        Text("相关记录").font(.headline).padding(.top, 12)
                        let tags = Set(memo.extractedTags)
                        let related = store.memos.filter { $0.id != memoID && !tags.isDisjoint(with: $0.extractedTags) }.sorted { left, right in
                            let leftCount = tags.intersection(left.extractedTags).count
                            let rightCount = tags.intersection(right.extractedTags).count
                            return leftCount == rightCount ? left.date > right.date : leftCount > rightCount
                        }
                        if related.isEmpty { ContentUnavailableView("没有相关记录", systemImage: "number") }
                        ForEach(Array(related.prefix(20))) { item in MemoCard(memo: item) }
                    } else { ContentUnavailableView("这条记录已不存在", systemImage: "doc") }
                }.padding(16)
            }.background(Theme.background).navigationTitle("相关记录").navigationBarTitleDisplayMode(.inline)
                .toolbar { ToolbarItem(placement: .confirmationAction) { Button("完成") { dismiss() } } }
        }
    }
}

private struct FileAttachmentRow: View {
    @EnvironmentObject private var store: MemoStore
    var attachment: MemoAttachment
    @State private var loading = false
    @State private var previewURL: URL?
    @State private var error: String?

    private var icon: String {
        let lower = attachment.type.lowercased()
        let ext = URL(fileURLWithPath: attachment.filename).pathExtension.lowercased()
        if lower.contains("pdf") || ext == "pdf" { return "doc.richtext" }
        if lower.hasPrefix("audio/") { return "waveform" }
        if lower.hasPrefix("video/") { return "film" }
        if lower.contains("zip") || ext == "zip" || ext == "rar" || ext == "7z" { return "doc.zipper" }
        if lower.hasPrefix("text/") || ["md", "txt", "doc", "docx"].contains(ext) { return "doc.text" }
        return "paperclip"
    }

    private var extLabel: String {
        let ext = URL(fileURLWithPath: attachment.filename).pathExtension.uppercased()
        return ext.isEmpty ? "FILE" : ext
    }

    var body: some View {
        Button {
            open()
        } label: {
            HStack(spacing: 10) {
                Image(systemName: icon)
                    .font(.system(size: 16, weight: .medium))
                    .foregroundStyle(extLabel == "PDF" ? Color.red.opacity(0.85) : Theme.green)
                    .frame(width: 28, height: 28)
                    .background((extLabel == "PDF" ? Color.red : Theme.green).opacity(0.09), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                VStack(alignment: .leading, spacing: 2) {
                    Text(attachment.filename.isEmpty ? attachment.name : attachment.filename)
                        .font(.subheadline)
                        .foregroundStyle(.primary)
                        .lineLimit(1)
                        .truncationMode(.middle)
                    if let error {
                        Text(error).font(.caption2).foregroundStyle(.red).lineLimit(1)
                    }
                }
                Spacer(minLength: 4)
                Text(extLabel)
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 6).padding(.vertical, 2)
                    .background(Color.primary.opacity(0.06), in: Capsule())
                if loading {
                    ProgressView().controlSize(.mini)
                } else {
                    Image(systemName: "chevron.right").font(.caption2).foregroundStyle(.tertiary)
                }
            }
            .padding(.horizontal, 10).padding(.vertical, 8)
            .background(Theme.background, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(Color.primary.opacity(0.05), lineWidth: 0.5))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(loading)
        .quickLookPreview($previewURL)
        .accessibilityLabel("预览附件 \(attachment.filename)")
    }

    private func open() {
        loading = true; error = nil
        Task { @MainActor in
            defer { loading = false }
            do {
                previewURL = try await store.attachmentFileURL(attachment)
            } catch {
                if !RequestFailure.isCancellation(error) { self.error = error.localizedDescription }
            }
        }
    }
}

private struct AttachmentThumbnail: View {
    @EnvironmentObject private var store: MemoStore
    var attachment: MemoAttachment
    @State private var image: UIImage?
    @State private var failed = false
    @State private var expanded = false
    var body: some View {
        Button { if image != nil { expanded = true } } label: {
            Group {
                if let image { Image(uiImage: image).resizable().scaledToFill() }
                else if failed { Image(systemName: "photo.badge.exclamationmark").foregroundStyle(.secondary) }
                else { ProgressView() }
            }.frame(width: 140, height: 140).background(Theme.background).clipShape(RoundedRectangle(cornerRadius: 10))
        }.buttonStyle(.plain).accessibilityLabel("查看照片")
            .task(id: attachment.id) { @MainActor in
                do {
                    let data = try await store.imageData(attachment)
                    let thumbnail = await Task.detached(priority: .utility) {
                        AttachmentImageDecoder.thumbnail(data, maxPixelSize: 420)
                    }.value
                    try Task.checkCancellation()
                    image = thumbnail.map { UIImage(cgImage: $0) }
                    failed = image == nil
                }
                catch { if !Task.isCancelled { failed = true } }
            }
            .sheet(isPresented: $expanded) { AttachmentFullScreen(attachment: attachment) }
    }
}

private enum AttachmentImageDecoder {
    nonisolated static func thumbnail(_ data: Data, maxPixelSize: Int) -> CGImage? {
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceShouldCacheImmediately: true,
            kCGImageSourceThumbnailMaxPixelSize: maxPixelSize
        ]
        guard let source = CGImageSourceCreateWithData(data as CFData, [kCGImageSourceShouldCache: false] as CFDictionary) else { return nil }
        return CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary)
    }
}

private struct AttachmentFullScreen: View {
    @EnvironmentObject private var store: MemoStore
    @Environment(\.dismiss) private var dismiss
    var attachment: MemoAttachment
    @State private var image: UIImage?
    @State private var error: String?
    var body: some View {
        NavigationStack {
            Group {
                if let image { Image(uiImage: image).resizable().scaledToFit() }
                else if let error { ContentUnavailableView("无法读取原图", systemImage: "photo", description: Text(error)) }
                else { ProgressView("正在读取原图…") }
            }.frame(maxWidth: .infinity, maxHeight: .infinity).background(.black)
                .navigationTitle("照片").navigationBarTitleDisplayMode(.inline)
                .toolbar { ToolbarItem(placement: .confirmationAction) { Button("完成") { dismiss() } } }
                .task(id: attachment.id) { @MainActor in
                    do {
                        let data = try await store.imageData(attachment)
                        try Task.checkCancellation()
                        guard let original = UIImage(data: data) else { throw ClientError.invalidResponse }
                        image = original
                    } catch { if !Task.isCancelled { self.error = error.localizedDescription } }
                }
        }.preferredColorScheme(.dark)
    }
}

struct FlowLayout: Layout {
    var spacing: CGFloat = 8
    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        arrange(subviews, width: proposal.width ?? 320).size
    }
    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let result = arrange(subviews, width: bounds.width)
        for (index, point) in result.points.enumerated() {
            subviews[index].place(at: CGPoint(x: bounds.minX + point.x, y: bounds.minY + point.y), anchor: .topLeading, proposal: ProposedViewSize(width: min(subviews[index].sizeThatFits(.unspecified).width, bounds.width), height: nil))
        }
    }
    private func arrange(_ subviews: Subviews, width: CGFloat) -> (size: CGSize, points: [CGPoint]) {
        var x: CGFloat = 0; var y: CGFloat = 0; var row: CGFloat = 0; var points: [CGPoint] = []
        for view in subviews {
            let size = view.sizeThatFits(ProposedViewSize(width: width, height: nil))
            if x > 0 && x + size.width > width { x = 0; y += row + spacing; row = 0 }
            points.append(CGPoint(x: x, y: y)); x += size.width + spacing; row = max(row, size.height)
        }
        return (CGSize(width: width, height: y + row), points)
    }
}

private struct FullMemoHeightKey: PreferenceKey {
    static var defaultValue: CGFloat = 0
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) { value = nextValue() }
}
