import SwiftUI
import UIKit

@main
struct SayaApp: App {
    @UIApplicationDelegateAdaptor(AppDelegate.self) var delegate
    @State private var model = AppModel.shared
    @AppStorage("theme") private var theme = "system"

    var body: some Scene {
        WindowGroup {
            RootView()
                .environment(model)
                .preferredColorScheme(theme == "dark" ? .dark : theme == "light" ? .light : nil)
                .tint(Color.sayaAccent)
                .onOpenURL { model.handle(url: $0) }
        }
    }
}

final class AppDelegate: NSObject, UIApplicationDelegate {
    func application(_ application: UIApplication, didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]? = nil) -> Bool {
        if let s = launchOptions?[.shortcutItem] as? UIApplicationShortcutItem { Shortcut.handle(s.type) }
        return true
    }
    func application(_ application: UIApplication, configurationForConnecting s: UISceneSession, options: UIScene.ConnectionOptions) -> UISceneConfiguration {
        if let item = options.shortcutItem { Shortcut.handle(item.type) }
        let c = UISceneConfiguration(name: nil, sessionRole: s.role)
        c.delegateClass = SceneDelegate.self
        return c
    }
}

final class SceneDelegate: NSObject, UIWindowSceneDelegate {
    func windowScene(_ windowScene: UIWindowScene, performActionFor shortcutItem: UIApplicationShortcutItem, completionHandler: @escaping (Bool) -> Void) {
        Shortcut.handle(shortcutItem.type)
        completionHandler(true)
    }
}

enum Shortcut {
    static func handle(_ type: String) {
        Task { @MainActor in
            let m = AppModel.shared
            if type.hasSuffix("compose") { m.tab = .chats; m.newMessage = true }
            if type.hasSuffix("saved") {
                struct R: Decodable { let id: Int }
                if let r: R = try? await API.call("/chats/saved", method: "POST") { m.openChat(r.id) }
            }
        }
    }
}

// MARK: - Корень: вход или приложение

struct RootView: View {
    @Environment(AppModel.self) private var model
    @State private var splash = true

    var body: some View {
        ZStack {
            if model.loggedIn {
                MainTabs()
                    .transition(.opacity.combined(with: .scale(scale: 1.04)))
            } else {
                LoginView()
                    .transition(.opacity)
            }
            ToastOverlay()
            if splash {
                SplashView().transition(.opacity).zIndex(10)
            }
        }
        .task {
            await DemoRouter.prepare()
            try? await Task.sleep(for: .milliseconds(700))
            withAnimation(.easeOut(duration: 0.45)) { splash = false }
        }
    }
}

struct SplashView: View {
    @State private var on = false
    var body: some View {
        ZStack {
            SayaGradient.night.ignoresSafeArea()
            SayaLogo(size: 120)
                .scaleEffect(on ? 1 : 0.86)
                .opacity(on ? 1 : 0.4)
        }
        .onAppear { withAnimation(.spring(response: 0.6, dampingFraction: 0.7)) { on = true } }
    }
}

// MARK: - Вкладки

struct MainTabs: View {
    @Environment(AppModel.self) private var model
    @State private var chats = ChatsStore.shared
    @State private var stories = StoriesStore.shared

    var body: some View {
        @Bindable var m = model
        TabView(selection: $m.tab) {
            Tab("Чаты", systemImage: "bubble.left.and.bubble.right.fill", value: MainTab.chats) {
                ChatsListView()
            }
            .badge(chats.unread)
            Tab("Контакты", systemImage: "person.crop.circle.fill", value: MainTab.contacts) {
                ContactsView()
            }
            Tab("Каналы", systemImage: "megaphone.fill", value: MainTab.channels) {
                ChannelsView()
            }
            Tab("Настройки", systemImage: "gearshape.fill", value: MainTab.settings) {
                SettingsView()
            }
            Tab(value: MainTab.search, role: .search) {
                GlobalSearchView()
            }
        }
        .tabBarMinimizeBehavior(.onScrollDown)
        .sheet(isPresented: $m.newMessage) {
            NewMessageSheet { id in model.openChat(id) }
        }
        .sheet(item: Binding(get: { model.joinCode.map(JoinCode.init) }, set: { model.joinCode = $0?.code })) { j in
            JoinPreviewSheet(code: j.code)
                .presentationDetents([.medium])
        }
        .fullScreenCover(item: $stories.viewer) { StoryViewer(start: $0) }
        .fullScreenCover(isPresented: $stories.composer) { StoryComposer() }
        .sheet(isPresented: $m.qr) { NavigationStack { MyQRView() } }
        .sheet(isPresented: $m.invite) { InviteFriendsSheet().presentationDetents([.medium, .large]) }
        .task {
            await model.loadMe()
            ChatsStore.shared.startPolling()
            await DemoRouter.run()
        }
    }
}

struct JoinCode: Identifiable { let code: String; var id: String { code } }

// MARK: - Общие экраны для всех вкладок

struct SayaDestinations: ViewModifier {
    func body(content: Content) -> some View {
        content.navigationDestination(for: Route.self) { r in
            switch r {
            case .chat(let id): ChatView(chatId: id)
            case .user(let id): UserProfileView(userId: id)
            case .info(let id): ChatInfoView(chatId: id)
            case .members(let id): MembersView(chatId: id)
            case .username: UsernameSettingsView()
            case .collectibles: CollectiblesView()
            case .coins: CoinsView()
            case .privacy: PrivacyView()
            case .appearance: AppearanceView()
            case .sessions: SessionsView()
            case .notifications: NotificationsSettingsView()
            case .dataStorage: DataStorageView()
            case .admin: AdminView()
            case .editProfile: EditProfileView()
            case .about: AboutView()
            }
        }
    }
}

extension View {
    func sayaDestinations() -> some View { modifier(SayaDestinations()) }
}
