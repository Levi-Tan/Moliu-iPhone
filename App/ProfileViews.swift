import SwiftUI

struct AvatarView: View {
    @EnvironmentObject private var store: MemoStore
    var user: MemosUser?
    var size: CGFloat = 44
    @State private var image: UIImage?
    var body: some View {
        Group {
            if let image { Image(uiImage: image).resizable().scaledToFill() }
            else { Text(String(user?.title.prefix(1) ?? "墨")).font(.system(size: size * 0.4, weight: .medium)).foregroundStyle(Theme.green).frame(maxWidth: .infinity, maxHeight: .infinity).background(Theme.green.opacity(0.08)) }
        }.frame(width: size, height: size).clipShape(Circle())
            .accessibilityLabel(user?.title ?? "账号")
            .task(id: (store.account?.key ?? "") + (user?.avatarUrl ?? "")) {
                image = nil
                guard !(user?.avatarUrl ?? "").isEmpty else { return }
                if let data = try? await store.avatarData() { image = UIImage(data: data) }
            }
    }
}

struct ProfileView: View {
    @EnvironmentObject private var store: MemoStore
    @State private var name = ""
    @State private var bio = ""
    @State private var busy = false
    @State private var message: String?
    var body: some View {
        Form {
            Section {
                HStack { Spacer(); AvatarView(user: store.account?.user, size: 88); Spacer() }.listRowBackground(Color.clear)
                Text("头像与网页端同步。修改网页头像后下拉刷新即可。") .font(.caption).foregroundStyle(.secondary)
            }
            Section("个人资料") {
                LabeledContent("用户名", value: store.account?.user.username ?? "")
                if let email = store.account?.user.email, !email.isEmpty { LabeledContent("邮箱", value: email) }
                TextField("显示名称", text: $name)
                TextField("个人简介", text: $bio, axis: .vertical).lineLimit(3...7)
            }
            if let message { Section { Text(message).font(.footnote).foregroundStyle(.secondary) } }
            Button(busy ? "正在保存…" : "同步到 Memos") {
                busy = true
                Task { @MainActor in
                    defer { busy = false }
                    do { try await store.saveProfile(displayName: name, description: bio); message = "已与网页端同步" }
                    catch { if !RequestFailure.isCancellation(error) && !Task.isCancelled { message = error.localizedDescription } }
                }
            }.disabled(busy || store.demo)
        }.navigationTitle("个人资料").navigationBarTitleDisplayMode(.inline)
            .onAppear { name = store.account?.user.displayName ?? ""; bio = store.account?.user.description ?? "" }
    }
}

struct ArchiveView: View {
    @EnvironmentObject private var store: MemoStore
    @State private var message: String?
    var body: some View {
        ScrollView {
            LazyVStack(spacing: 12) {
                if let message { Text(message).font(.footnote).foregroundStyle(.secondary) }
                if store.archived.isEmpty { ContentUnavailableView("没有归档记录", systemImage: "archivebox", description: Text("归档的记录会在这里保留，也可以随时恢复。")) }
                ForEach(store.archived) { MemoCard(memo: $0) }
            }.padding(16)
        }.background(Theme.background).navigationTitle("归档").navigationBarTitleDisplayMode(.inline)
            .task { await load() }.refreshable { await load() }
    }
    private func load() async {
        do { try await store.loadArchived() } catch { if !RequestFailure.isCancellation(error) && !Task.isCancelled { message = error.localizedDescription } }
    }
}
