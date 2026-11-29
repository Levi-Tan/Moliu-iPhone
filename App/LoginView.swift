import SwiftUI

struct LoginView: View {
    @EnvironmentObject private var store: MemoStore
    @AppStorage("lastServer") private var server = ""
    @AppStorage("lastUsername") private var username = ""
    @State private var password = ""
    @State private var token = ""
    @State private var useToken = false
    @State private var api = "auto"
    @State private var busy = false
    @State private var error: String?
    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 24) {
                    VStack(alignment: .leading, spacing: 16) {
                        BrandMark().padding(10).frame(width: 64, height: 64)
                            .background(Theme.green.opacity(0.08), in: RoundedRectangle(cornerRadius: 17))
                        Text("墨流").font(.largeTitle.weight(.bold))
                        Text("Memos 的原生记录客户端") .font(.subheadline).foregroundStyle(.secondary)
                    }.padding(.top, 24)
                    VStack(alignment: .leading, spacing: 18) {
                        field("服务器地址") {
                            TextField("https://memos.example.com", text: $server).keyboardType(.URL).textContentType(.URL).autocorrectionDisabled().textInputAutocapitalization(.never)
                        }
                        Picker("登录方式", selection: $useToken) {
                            Text("账号密码").tag(false)
                            Text("访问令牌").tag(true)
                        }.pickerStyle(.segmented)
                        if useToken {
                            field("访问令牌") { SecureField("在 Memos 设置中创建", text: $token).textInputAutocapitalization(.never).autocorrectionDisabled() }
                        } else {
                            field("用户名") { TextField("Memos 用户名", text: $username).textContentType(.username).autocorrectionDisabled().textInputAutocapitalization(.never) }
                            field("密码") { SecureField("Memos 密码", text: $password).textContentType(.password) }
                        }
                        DisclosureGroup("连接选项") {
                            Picker("API 版本", selection: $api) {
                                Text("自动识别").tag("auto")
                                Text("Memos 0.x · /api/v1").tag("/api/v1")
                                Text("Memos 26.x · /api").tag("/api")
                            }.pickerStyle(.menu).font(.subheadline).padding(.top, 8)
                        }.font(.subheadline).foregroundStyle(.secondary)
                        if let error { Text(error).font(.footnote).foregroundStyle(.red).accessibilityIdentifier("loginError") }
                        Button {
                            busy = true; error = nil
                            Task { @MainActor in
                                defer { busy = false }
                                do {
                                    try await store.login(server: server, username: username, password: password, token: token, useToken: useToken, api: api)
                                    password = ""; token = ""
                                } catch { self.error = error.localizedDescription }
                            }
                        } label: {
                            HStack { Spacer(); if busy { ProgressView().tint(.white) }; Text(busy ? "正在连接…" : "开始记录").fontWeight(.semibold); if !busy { Image(systemName: "arrow.right") }; Spacer() }.padding(15)
                        }.buttonStyle(.plain).foregroundStyle(.white).background(Theme.green, in: RoundedRectangle(cornerRadius: 15))
                            .disabled(busy || server.isEmpty || (useToken ? token.isEmpty : username.isEmpty || password.isEmpty))
                    }.padding(24).background(Theme.card, in: RoundedRectangle(cornerRadius: 24))
                    VStack(spacing: 16) {
                        Label("登录凭据安全保存在 iPhone 钥匙串", systemImage: "lock.shield").font(.caption).foregroundStyle(.secondary)
                        Button("体验界面") { store.startDemo() }.font(.subheadline).foregroundStyle(Theme.green)
                    }.frame(maxWidth: .infinity)
                }.padding(24).frame(maxWidth: 560)
            }.background(Theme.background).scrollDismissesKeyboard(.interactively)
        }
    }
    private func field<Content: View>(_ title: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 9) {
            Text(title).font(.caption).fontWeight(.medium).foregroundStyle(.secondary)
            content().padding(13).background(Theme.background, in: RoundedRectangle(cornerRadius: 11))
        }
    }
}
