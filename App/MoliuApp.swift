import SwiftUI
import AppIntents
import UserNotifications
import WidgetKit

@main struct MoliuApp: App {
    @StateObject private var store = MemoStore()
    @StateObject private var route = CaptureRoute.shared
    @StateObject private var ai = AIWorkspace()
    @UIApplicationDelegateAdaptor(NotificationDelegate.self) private var notificationDelegate
    var body: some Scene {
        WindowGroup {
            RootView().environmentObject(store).environmentObject(route).environmentObject(ai)
                .tint(Theme.green)
                .task {
                    WidgetCenter.shared.reloadAllTimelines()
                    #if DEBUG
                    if ProcessInfo.processInfo.arguments.contains("--demo") { store.startDemo() }
                    if store.demo && ProcessInfo.processInfo.arguments.contains("--fold-check") {
                        for index in store.memos.indices { store.memos[index].pinned = false }
                        let paragraphs = (1...10).map { "\($0). 记录不必急着得出结论。把当下的观察留下来，回头再读，往往会发现新的联系，也更容易看清自己的变化。" }
                        store.memos.insert(Memo(name: "demo/fold", content: "#阅读/笔记\n\n" + paragraphs.joined(separator: "\n\n"), createTime: Date().ISO8601Format(), pinned: true), at: 0)
                    }
                    if ProcessInfo.processInfo.arguments.contains("--capture") { route.compose = true }
                    if ProcessInfo.processInfo.arguments.contains("--compose") {
                        route.capture("今天的小发现：给自己留一点空白，想法反而更清楚。\n\n#日常/灵感")
                    }
                    if ProcessInfo.processInfo.arguments.contains("--motion-check") {
                        try? await Task.sleep(for: .seconds(1))
                        route.capture("动画检查：整页向上移动，收起时保留草稿。")
                        try? await Task.sleep(for: .seconds(2))
                        route.compose = false
                        try? await Task.sleep(for: .seconds(1))
                        route.capture("")
                        try? await Task.sleep(for: .seconds(1))
                        route.compose = false
                    }
                    #endif
                }
                .task(id: store.account?.key) { ai.activate(store.account?.key) }
                .onChange(of: store.lastSync) { _, _ in Task { await ai.maybeAutomatic(store: store) } }
                .onOpenURL { url in
                    guard url.scheme?.lowercased() == "moliu", url.host?.lowercased() == "new" else { return }
                    let items = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems ?? []
                    let text = items.first(where: { $0.name == "text" })?.value ?? ""
                    guard text.count <= 100_000 else { store.error = "收集文字过长，请分段添加。"; return }
                    route.capture(text)
                }
        }
    }
}

@MainActor final class CaptureRoute: ObservableObject {
    static let shared = CaptureRoute()
    @Published var compose = false
    @Published var prefill = ""
    @Published var captureID = UUID()
    func capture(_ text: String) {
        prefill = text; captureID = UUID(); insights = false; compose = true
    }
    @Published var insights = false
    @Published var review = false
}

struct QuickMemoIntent: AppIntent {
    static var title: LocalizedStringResource = "记录一个想法"
    static var description = IntentDescription("打开墨流，快速记录到 Memos。可配合 Siri、操作按钮与轻点背面。")
    static var openAppWhenRun = true
    @MainActor func perform() async throws -> some IntentResult {
        CaptureRoute.shared.capture("")
        return .result()
    }
}
struct CollectTextIntent: AppIntent {
    static var title: LocalizedStringResource = "收集文字到墨流"
    static var description = IntentDescription("把快捷指令输入的文字加入编辑器，确认后保存。可连接“获取剪贴板”并绑定轻点背面。")
    static var openAppWhenRun = true
    @Parameter(title: "文字") var text: String
    @MainActor func perform() async throws -> some IntentResult {
        guard text.count <= 100_000 else { throw CaptureError.tooLong }
        CaptureRoute.shared.capture(text)
        return .result()
    }
    enum CaptureError: LocalizedError {
        case tooLong
        var errorDescription: String? { "收集文字过长，请分段添加。" }
    }
}
struct MoliuShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(intent: QuickMemoIntent(), phrases: ["用\(.applicationName)记录想法", "在\(.applicationName)写一条笔记"], shortTitle: "记录想法", systemImageName: "square.and.pencil")
    }
}


struct RootView: View {
    @EnvironmentObject private var store: MemoStore
    @EnvironmentObject private var route: CaptureRoute
    var body: some View {
        Group {
            if store.account == nil { LoginView() }
            else { HomeView() }
        }
        .alert("提示", isPresented: Binding(get: { store.error != nil }, set: { if !$0 { store.error = nil } })) {
            Button("知道了") { store.error = nil }
        } message: { Text(store.error ?? "") }
        .sheet(isPresented: $route.insights) { NavigationStack { AIWorkspaceView().toolbar { ToolbarItem(placement: .confirmationAction) { Button("完成") { route.insights = false } } } } }
    }
}

final class NotificationDelegate: NSObject, UIApplicationDelegate, UNUserNotificationCenterDelegate {
    func application(_ application: UIApplication, didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]? = nil) -> Bool {
        UIView.appearance().tintColor = Theme.accent
        UNUserNotificationCenter.current().delegate = self
        return true
    }
    func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse) async {
        let target = response.notification.request.content.userInfo["moliu"] as? String
        if target == "insights" {
            await MainActor.run { CaptureRoute.shared.insights = true }
        } else if target == "review" {
            await MainActor.run { CaptureRoute.shared.review = true }
        }
    }
    func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification) async -> UNNotificationPresentationOptions { [.banner, .sound] }
}
