import SwiftUI
import ImageIO

struct MemoCard: View {
    @EnvironmentObject private var store: MemoStore
    var memo: Memo
    var onTag: ((String) -> Void)?
    @State private var editing = false
    @State private var confirmDelete = false
    @State private var expanded = false
    @State private var busy = false
    @State private var details = false
    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(spacing: 6) {
                Text(memo.date, format: .dateTime.year().month().day().hour().minute())
                if memo.pinned == true { Image(systemName: "pin.fill").foregroundStyle(.indigo) }
                if memo.state == "ARCHIVED" { Image(systemName: "archivebox").accessibilityLabel("已归档") }
                Spacer()
                if busy { ProgressView().controlSize(.mini) }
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
                    Button("复制", systemImage: "doc.on.doc") { UIPasteboard.general.string = memo.content }
                    Divider()
                    Button("删除", systemImage: "trash", role: .destructive) { confirmDelete = true }
                } label: { Image(systemName: "ellipsis").frame(width: 30, height: 24).contentShape(Rectangle()) }
                    .accessibilityLabel("记录操作").disabled(busy)
            }.font(.caption2).foregroundStyle(.tertiary)
            Text(markdown).font(.system(size: 16)).lineSpacing(6)
                .lineLimit(expanded ? nil : 14).frame(maxWidth: .infinity, alignment: .leading).textSelection(.enabled)
            if memo.content.count > 450 {
                Button(expanded ? "收起" : "展开全文") { withAnimation { expanded.toggle() } }.font(.caption).foregroundStyle(.indigo)
            }
            if let attachments = memo.attachments, !attachments.isEmpty {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(attachments.filter { $0.type.hasPrefix("image/") }) { attachment in
                            AttachmentThumbnail(attachment: attachment)
                        }
                    }
                }
            }
            if !memo.extractedTags.isEmpty {
                FlowLayout(spacing: 7) {
                    ForEach(memo.extractedTags, id: \.self) { tag in
                        Button { onTag?(tag) } label: {
                            Text("# " + tag).font(.caption).foregroundStyle(.indigo).padding(.horizontal, 9).padding(.vertical, 5)
                                .background(Color.indigo.opacity(0.07), in: RoundedRectangle(cornerRadius: 6))
                        }.buttonStyle(.plain)
                    }
                }
            }
            if memo.visibility != nil && memo.visibility != "PRIVATE" {
                Label(memo.visibility == "PUBLIC" ? "公开记录" : "非私密记录", systemImage: "globe").font(.caption2).foregroundStyle(.secondary)
            }
        }.padding(20).background(Theme.card, in: RoundedRectangle(cornerRadius: 18))
            .sheet(isPresented: $editing) { ComposerView(memo: memo) }
            .sheet(isPresented: $details) { RelatedMemosView(memoID: memo.id) }
            .confirmationDialog("删除这条记录？此操作会同步到 Memos。", isPresented: $confirmDelete, titleVisibility: .visible) {
                Button("删除记录", role: .destructive) { Task { await store.delete(memo) } }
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
                        Text("让想法连起来").font(.title3.weight(.semibold)).padding(.top, 12)
                        Text("根据共同标签，重新遇见相关记录。") .font(.caption).foregroundStyle(.secondary)
                        let tags = Set(memo.extractedTags)
                        let related = store.memos.filter { $0.id != memoID && !tags.isDisjoint(with: $0.extractedTags) }.sorted { left, right in
                            let leftCount = tags.intersection(left.extractedTags).count
                            let rightCount = tags.intersection(right.extractedTags).count
                            return leftCount == rightCount ? left.date > right.date : leftCount > rightCount
                        }
                        if related.isEmpty { ContentUnavailableView("还没有相同标签的记录", systemImage: "number", description: Text("在笔记中加上 #标签，让相关的想法慢慢聚在一起。")) }
                        ForEach(Array(related.prefix(20))) { item in MemoCard(memo: item) }
                    } else { ContentUnavailableView("这条记录已不存在", systemImage: "doc") }
                }.padding(16)
            }.background(Theme.background).navigationTitle("相关记录").navigationBarTitleDisplayMode(.inline)
                .toolbar { ToolbarItem(placement: .confirmationAction) { Button("完成") { dismiss() } } }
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
