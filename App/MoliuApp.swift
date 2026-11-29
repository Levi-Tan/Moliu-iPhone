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
                    if ProcessInfo.processInfo.arguments.contains("--capture") { route.compose = true }
                    #endif
                }
                .task(id: store.account?.key) { ai.activate(store.account?.key) }
                .onChange(of: store.lastSync) { _, _ in Task { await ai.maybeAutomatic(store: store) } }
                .onOpenURL { url in
                    guard url.scheme == "moliu", url.host == "new" else { return }
                    if let text = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems?.first(where: { $0.name == "text" })?.value, !text.isEmpty {
                        route.prefill = text
                    }
                    route.compose = true
                }
        }
    }
}

@MainActor final class CaptureRoute: ObservableObject {
    static let shared = CaptureRoute()
    @Published var compose = false
    @Published var prefill = ""
    @Published var insights = false
}

struct QuickMemoIntent: AppIntent {
    static var title: LocalizedStringResource = "记录一个想法"
    static var description = IntentDescription("打开墨流，快速记录到 Memos。可配合 Siri、操作按钮与轻点背面。")
    static var openAppWhenRun = true
    @MainActor func perform() async throws -> some IntentResult {
        CaptureRoute.shared.compose = true
        return .result()
    }
}
struct MoliuShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(intent: QuickMemoIntent(), phrases: ["用\(.applicationName)记录想法", "在\(.applicationName)写一条笔记"], shortTitle: "记录想法", systemImageName: "square.and.pencil")
    }
}

enum Theme {
    static let green = Color.indigo
    static let background = Color(uiColor: .systemGroupedBackground)
    static let card = Color(uiColor: .secondarySystemGroupedBackground)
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
        .sheet(isPresented: Binding(get: { route.compose && store.account != nil }, set: { route.compose = $0 })) {
            ComposerView(initial: route.prefill).onDisappear { route.prefill = "" }
        }
        .sheet(isPresented: $route.insights) { NavigationStack { AIWorkspaceView().toolbar { ToolbarItem(placement: .confirmationAction) { Button("完成") { route.insights = false } } } } }
    }
}

final class NotificationDelegate: NSObject, UIApplicationDelegate, UNUserNotificationCenterDelegate {
    func application(_ application: UIApplication, didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]? = nil) -> Bool {
        UNUserNotificationCenter.current().delegate = self
        return true
    }
    func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse) async {
        if response.notification.request.content.userInfo["moliu"] as? String == "insights" {
            await MainActor.run { CaptureRoute.shared.insights = true }
        }
    }
    func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification) async -> UNNotificationPresentationOptions { [.banner, .sound] }
}
