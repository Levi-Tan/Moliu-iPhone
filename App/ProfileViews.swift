import SwiftUI
import PhotosUI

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
    @State private var username = ""
    @State private var name = ""
    @State private var email = ""
    @State private var bio = ""
    @State private var photoItem: PhotosPickerItem?
    @State private var busy = false
    @State private var uploadingAvatar = false
    @State private var message: String?

    var body: some View {
        Form {
            Section {
                VStack(spacing: 12) {
                    AvatarView(user: store.account?.user, size: 88)
                    HStack(spacing: 18) {
                        PhotosPicker(selection: $photoItem, matching: .images) {
                            Label(uploadingAvatar ? "上传中…" : "更换头像", systemImage: "photo")
                                .font(.caption.weight(.medium))
                                .foregroundStyle(Theme.green)
                        }
                        .disabled(uploadingAvatar || busy || store.demo)
                        if !(store.account?.user.avatarUrl ?? "").isEmpty {
                            Button("移除头像", role: .destructive) {
                                Task { await updateAvatar("") }
                            }
                            .font(.caption.weight(.medium))
                            .disabled(uploadingAvatar || busy || store.demo)
                        }
                    }
                }
                .frame(maxWidth: .infinity)
                .listRowBackground(Color.clear)
            }
            Section("个人资料") {
                LabeledContent("用户名") {
                    TextField("用户名", text: $username)
                        .multilineTextAlignment(.trailing)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                }
                LabeledContent("显示名称") {
                    TextField("显示名称", text: $name)
                        .multilineTextAlignment(.trailing)
                }
                LabeledContent("邮箱") {
                    TextField("邮箱（可选）", text: $email)
                        .multilineTextAlignment(.trailing)
                        .keyboardType(.emailAddress)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                }
                TextField("个人简介", text: $bio, axis: .vertical).lineLimit(3...7)
            }
            Section {
                NavigationLink { ChangePasswordView() } label: {
                    Label("修改密码", systemImage: "key")
                }
            }
            if let message { Section { Text(message).font(.footnote).foregroundStyle(.secondary) } }
            Button {
                save()
            } label: {
                Text(busy ? "正在保存…" : "同步到 Memos")
                    .foregroundStyle(busy || store.demo ? Color.secondary : Theme.green)
            }
            .disabled(busy || uploadingAvatar || store.demo)
        }
        .tint(Theme.green)
        .navigationTitle("个人资料").navigationBarTitleDisplayMode(.inline)
        .onAppear {
            username = store.account?.user.username ?? ""
            name = store.account?.user.displayName ?? ""
            email = store.account?.user.email ?? ""
            bio = store.account?.user.description ?? ""
        }
        .onChange(of: photoItem) { _, item in
            guard let item else { return }
            Task { await processAvatar(item) }
        }
    }

    private func save() {
        busy = true; message = nil
        let user = store.account?.user
        let nextUsername: String? = username != (user?.username ?? "") ? username.trimmingCharacters(in: .whitespacesAndNewlines) : nil
        let nextName: String? = name != (user?.displayName ?? "") ? name : nil
        let nextEmail: String? = email != (user?.email ?? "") ? email.trimmingCharacters(in: .whitespacesAndNewlines) : nil
        let nextBio: String? = bio != (user?.description ?? "") ? bio : nil
        Task { @MainActor in
            defer { busy = false }
            do {
                try await store.saveProfile(username: nextUsername, displayName: nextName, email: nextEmail, description: nextBio)
                message = "已与网页端同步"
            } catch {
                if !RequestFailure.isCancellation(error) && !Task.isCancelled { message = error.localizedDescription }
            }
        }
    }

    private func processAvatar(_ item: PhotosPickerItem) async {
        uploadingAvatar = true; message = nil
        defer { uploadingAvatar = false; photoItem = nil }
        do {
            guard let data = try await item.loadTransferable(type: Data.self),
                  let image = UIImage(data: data) else { throw ClientError.invalidResponse }
            let side: CGFloat = 256
            let scale = min(side / max(image.size.width, 1), side / max(image.size.height, 1), 1)
            let size = CGSize(width: image.size.width * scale, height: image.size.height * scale)
            let format = UIGraphicsImageRendererFormat(); format.scale = 1; format.opaque = true
            let resized = UIGraphicsImageRenderer(size: size, format: format).image { _ in image.draw(in: CGRect(origin: .zero, size: size)) }
            guard let jpeg = resized.jpegData(compressionQuality: 0.78) else { throw ClientError.invalidResponse }
            let dataURL = "data:image/jpeg;base64," + jpeg.base64EncodedString()
            await updateAvatar(dataURL)
        } catch {
            if !RequestFailure.isCancellation(error) { message = error.localizedDescription }
        }
    }

    private func updateAvatar(_ url: String) async {
        uploadingAvatar = true; message = nil
        defer { uploadingAvatar = false }
        do {
            try await store.saveProfile(avatarUrl: url)
            message = url.isEmpty ? "头像已移除" : "头像已更新"
        } catch {
            if !RequestFailure.isCancellation(error) { message = error.localizedDescription }
        }
    }
}

struct ChangePasswordView: View {
    @EnvironmentObject private var store: MemoStore
    @Environment(\.dismiss) private var dismiss
    @State private var password = ""
    @State private var confirm = ""
    @State private var busy = false
    @State private var message: String?

    var body: some View {
        Form {
            Section {
                SecureField("新密码", text: $password)
                SecureField("确认新密码", text: $confirm)
            }
            if let message { Section { Text(message).font(.footnote).foregroundStyle(.secondary) } }
            Button {
                submit()
            } label: {
                Text(busy ? "正在更新…" : "更新密码")
                    .foregroundStyle(canSubmit ? Theme.green : Color.secondary)
            }
            .disabled(!canSubmit)
        }
        .tint(Theme.green)
        .navigationTitle("修改密码").navigationBarTitleDisplayMode(.inline)
    }

    private var canSubmit: Bool {
        !busy && !store.demo && password.count >= 3 && password == confirm
    }

    private func submit() {
        guard password == confirm else { message = "两次输入的密码不一致"; return }
        busy = true; message = nil
        Task { @MainActor in
            defer { busy = false }
            do {
                try await store.saveProfile(password: password)
                password = ""; confirm = ""
                message = "密码已更新"
                try? await Task.sleep(for: .milliseconds(700))
                dismiss()
            } catch {
                if !RequestFailure.isCancellation(error) { message = error.localizedDescription }
            }
        }
    }
}

struct PreferencesView: View {
    @EnvironmentObject private var store: MemoStore
    @State private var visibility = "PRIVATE"
    @State private var locale = "zh-Hans"
    @State private var theme = "default"
    @State private var loading = false
    @State private var saving = false
    @State private var message: String?

    var body: some View {
        Form {
            Section("记录与外观") {
                Picker("默认可见性", selection: $visibility) {
                    Text("仅自己可见").tag("PRIVATE")
                    Text("登录用户可见").tag("PROTECTED")
                    Text("公开").tag("PUBLIC")
                }
                Picker("网页语言", selection: $locale) {
                    Text("简体中文").tag("zh-Hans")
                    Text("繁體中文").tag("zh-Hant")
                    Text("English").tag("en")
                    Text("日本語").tag("ja")
                }
                Picker("网页主题", selection: $theme) {
                    Text("默认").tag("default")
                    Text("深色").tag("default-dark")
                    Text("纸白").tag("paper")
                    Text("白墙").tag("whitewall")
                }
            }
            if let message { Section { Text(message).font(.footnote).foregroundStyle(.secondary) } }
            Button {
                save()
            } label: {
                Text(saving ? "正在保存…" : "同步偏好到 Memos")
                    .foregroundStyle(saving || loading || store.demo ? Color.secondary : Theme.green)
            }
            .disabled(saving || loading || store.demo)
        }
        .tint(Theme.green)
        .navigationTitle("偏好设置").navigationBarTitleDisplayMode(.inline)
        .task { await load() }
    }

    private func load() async {
        guard !store.demo else { visibility = store.defaultVisibility; return }
        loading = true
        defer { loading = false }
        do {
            let setting = try await store.loadGeneralSetting()
            if let v = setting.memoVisibility, ["PRIVATE", "PROTECTED", "PUBLIC"].contains(v) { visibility = v }
            if let l = setting.locale, !l.isEmpty { locale = l }
            if let t = setting.theme, !t.isEmpty { theme = t }
        } catch {
            if !RequestFailure.isCancellation(error) { message = error.localizedDescription }
        }
    }

    private func save() {
        saving = true; message = nil
        Task { @MainActor in
            defer { saving = false }
            do {
                _ = try await store.saveGeneralSetting(memoVisibility: visibility, locale: locale, theme: theme)
                message = "偏好设置已同步"
            } catch {
                if !RequestFailure.isCancellation(error) { message = error.localizedDescription }
            }
        }
    }
}

struct AccessTokensView: View {
    @EnvironmentObject private var store: MemoStore
    @State private var tokens: [PersonalAccessToken] = []
    @State private var loading = false
    @State private var creating = false
    @State private var description = ""
    @State private var expiresDays = 0
    @State private var createdToken: String?
    @State private var message: String?

    var body: some View {
        List {
            if let createdToken {
                Section("新令牌（仅显示一次）") {
                    Text(createdToken).font(.caption.monospaced()).textSelection(.enabled)
                    Button {
                        UIPasteboard.general.string = createdToken
                        UINotificationFeedbackGenerator().notificationOccurred(.success)
                        message = "已复制令牌"
                    } label: {
                        Label("复制令牌", systemImage: "doc.on.doc").foregroundStyle(Theme.green)
                    }
                }
            }
            if let message { Section { Text(message).font(.footnote).foregroundStyle(.secondary) } }
            Section("已有令牌") {
                if loading && tokens.isEmpty { ProgressView() }
                else if tokens.isEmpty { Text("暂无访问令牌").foregroundStyle(.secondary) }
                ForEach(tokens) { item in
                    VStack(alignment: .leading, spacing: 4) {
                        Text((item.description?.isEmpty == false ? item.description : nil) ?? item.name).font(.subheadline)
                        if let exp = item.expiresAt, let date = Memo.parseDate(exp) {
                            Text("到期：\(date.formatted(date: .abbreviated, time: .omitted))").font(.caption2).foregroundStyle(.secondary)
                        } else {
                            Text("永不过期").font(.caption2).foregroundStyle(.secondary)
                        }
                    }
                    .swipeActions(edge: .trailing) {
                        Button("撤销", role: .destructive) { Task { await remove(item) } }
                    }
                }
            }
        }
        .tint(Theme.green)
        .navigationTitle("访问令牌").navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button { creating = true } label: { Image(systemName: "plus") }
                    .disabled(store.demo)
                    .accessibilityLabel("新建访问令牌")
            }
        }
        .sheet(isPresented: $creating) {
            NavigationStack {
                Form {
                    TextField("用途备注，例如 iPhone 快捷指令", text: $description)
                    Picker("有效期", selection: $expiresDays) {
                        Text("永不过期").tag(0)
                        Text("30 天").tag(30)
                        Text("90 天").tag(90)
                        Text("1 年").tag(365)
                    }
                }
                .navigationTitle("新建访问令牌").navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) { Button("取消") { creating = false } }
                    ToolbarItem(placement: .confirmationAction) {
                        Button("创建") {
                            let note = description.trimmingCharacters(in: .whitespacesAndNewlines)
                            let days = expiresDays
                            creating = false; description = ""
                            Task { await create(description: note.isEmpty ? "墨流" : note, days: days) }
                        }
                    }
                }
            }.tint(Theme.green)
        }
        .task { await load() }
        .refreshable { await load() }
    }

    private func load() async {
        guard !store.demo else { return }
        loading = true
        defer { loading = false }
        do { tokens = try await store.listAccessTokens() }
        catch { if !RequestFailure.isCancellation(error) { message = error.localizedDescription } }
    }

    private func create(description: String, days: Int) async {
        message = nil
        do {
            let result = try await store.createAccessToken(description: description, expiresInDays: days)
            createdToken = result.token
            await load()
        } catch {
            if !RequestFailure.isCancellation(error) { message = error.localizedDescription }
        }
    }

    private func remove(_ item: PersonalAccessToken) async {
        do {
            try await store.deleteAccessToken(name: item.name)
            tokens.removeAll { $0.id == item.id }
        } catch {
            if !RequestFailure.isCancellation(error) { message = error.localizedDescription }
        }
    }
}

struct WebhooksView: View {
    @EnvironmentObject private var store: MemoStore
    @State private var hooks: [UserWebhook] = []
    @State private var loading = false
    @State private var adding = false
    @State private var name = ""
    @State private var url = ""
    @State private var message: String?

    var body: some View {
        List {
            if let message { Section { Text(message).font(.footnote).foregroundStyle(.secondary) } }
            Section("Webhook 列表") {
                if loading && hooks.isEmpty { ProgressView() }
                else if hooks.isEmpty { Text("暂无 Webhook").foregroundStyle(.secondary) }
                ForEach(hooks) { hook in
                    VStack(alignment: .leading, spacing: 4) {
                        Text((hook.displayName?.isEmpty == false ? hook.displayName : nil) ?? "Webhook").font(.subheadline)
                        Text(hook.url).font(.caption2).foregroundStyle(.secondary).lineLimit(2)
                    }
                    .swipeActions(edge: .trailing) {
                        Button("删除", role: .destructive) { Task { await remove(hook) } }
                    }
                }
            }
        }
        .tint(Theme.green)
        .navigationTitle("Webhook").navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button { adding = true } label: { Image(systemName: "plus") }
                    .disabled(store.demo)
                    .accessibilityLabel("添加 Webhook")
            }
        }
        .sheet(isPresented: $adding) {
            NavigationStack {
                Form {
                    TextField("名称", text: $name)
                    TextField("回调地址 (https://...)", text: $url)
                        .keyboardType(.URL)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                }
                .navigationTitle("添加 Webhook").navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) { Button("取消") { adding = false } }
                    ToolbarItem(placement: .confirmationAction) {
                        Button("添加") {
                            let n = name.trimmingCharacters(in: .whitespacesAndNewlines)
                            let u = url.trimmingCharacters(in: .whitespacesAndNewlines)
                            adding = false; name = ""; url = ""
                            guard !u.isEmpty else { return }
                            Task { await create(displayName: n.isEmpty ? "Webhook" : n, url: u) }
                        }.disabled(url.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    }
                }
            }.tint(Theme.green)
        }
        .task { await load() }
        .refreshable { await load() }
    }

    private func load() async {
        guard !store.demo else { return }
        loading = true
        defer { loading = false }
        do { hooks = try await store.listWebhooks() }
        catch { if !RequestFailure.isCancellation(error) { message = error.localizedDescription } }
    }

    private func create(displayName: String, url: String) async {
        message = nil
        do {
            _ = try await store.createWebhook(displayName: displayName, url: url)
            await load()
        } catch {
            if !RequestFailure.isCancellation(error) { message = error.localizedDescription }
        }
    }

    private func remove(_ hook: UserWebhook) async {
        do {
            try await store.deleteWebhook(name: hook.name)
            hooks.removeAll { $0.id == hook.id }
        } catch {
            if !RequestFailure.isCancellation(error) { message = error.localizedDescription }
        }
    }
}

struct ArchiveView: View {
    @EnvironmentObject private var store: MemoStore
    @State private var message: String?
    var body: some View {
        ScrollView {
            LazyVStack(spacing: 12) {
                if let message { Text(message).font(.footnote).foregroundStyle(.secondary) }
                if store.archived.isEmpty { ContentUnavailableView("没有归档记录", systemImage: "archivebox") }
                ForEach(store.archived) { MemoCard(memo: $0) }
            }.padding(16)
        }.background(Theme.background).navigationTitle("归档").navigationBarTitleDisplayMode(.inline)
            .task { await load() }.refreshable { await load() }
    }
    private func load() async {
        do { try await store.loadArchived() } catch { if !RequestFailure.isCancellation(error) && !Task.isCancelled { message = error.localizedDescription } }
    }
}
