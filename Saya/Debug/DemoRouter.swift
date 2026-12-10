import SwiftUI

// MARK: - Демо-режим для скриншотов в облачной сборке
// Запуск: -server http://127.0.0.1:8787 -devLogin 6254951831 -screen chat:Амина
// Аргументы запуска попадают в UserDefaults автоматически.

@MainActor
enum DemoRouter {
    static var screen: String? { UserDefaults.standard.string(forKey: "screen") }
    static var searchQuery: String?
    static var collectible: String?
    private static var menuFor: String?

    /// До показа интерфейса: вход для разработки или экран входа
    static func prepare() async {
        guard let s = screen else { return }
        if s == "login" { AppModel.shared.signOutLocal(); return }
        let args = ProcessInfo.processInfo.arguments
        let tg = args.firstIndex(of: "-devLogin").flatMap { $0 + 1 < args.count ? Int(args[$0 + 1]) : nil } ?? 0
        guard tg > 0 else { return }
        struct R: Decodable { let token: String; let user: Me }
        for attempt in 0..<3 {
            do {
                let r: R = try await API.call("/auth/dev?tg_id=\(tg)", method: "POST", body: ["tg_id": tg])
                AppModel.shared.signedIn(token: r.token, me: r.user)
                return
            } catch {
                if attempt == 2 { Toast.error("Вход для демо: \(error.localizedDescription) [\(API.server)]") }
                try? await Task.sleep(for: .seconds(1))
            }
        }
    }

    /// После загрузки вкладок: открыть нужный экран
    static func run() async {
        guard let s = screen, s != "login" else { return }
        let m = AppModel.shared
        let parts = s.split(separator: ":", maxSplits: 1).map(String.init)
        let kind = parts[0], arg = parts.count > 1 ? parts[1] : ""
        await ChatsStore.shared.load()
        await StoriesStore.shared.load()
        try? await Task.sleep(for: .milliseconds(300))
        func chat(_ prefix: String) -> ChatItem? {
            ChatsStore.shared.items.first { $0.title.hasPrefix(prefix) || ($0.isSaved && prefix == "Избранное") }
        }
        switch kind {
        case "chat": if let c = chat(arg) { m.chatsPath = [.chat(c.id)] }
        case "menu": if let c = chat(arg) { menuFor = arg; m.chatsPath = [.chat(c.id)] }
        case "info": if let c = chat(arg) { m.chatsPath = [.chat(c.id), .info(c.id)] }
        case "members": if let c = chat(arg) { m.chatsPath = [.info(c.id), .members(c.id)] }
        case "user": if let c = chat(arg), let p = c.peer { m.chatsPath = [.user(p.id)] }
        case "stories":
            if let g = StoriesStore.shared.groups.first(where: { $0.user.name.hasPrefix(arg) && !$0.items.isEmpty }) { StoriesStore.shared.open(userId: g.user.id) }
        case "mystory": if let me = m.me { StoriesStore.shared.open(userId: me.id) }
        case "compose": StoriesStore.shared.composer = true
        case "new": m.newMessage = true
        case "contacts": m.tab = .contacts
        case "channels": m.tab = .channels
        case "search": searchQuery = arg; m.tab = .search
        case "settings": m.tab = .settings
        case "qr": m.qr = true
        case "invite": m.invite = true
        case "collectible": collectible = arg; m.tab = .settings; m.settingsPath = [.collectibles]
        case "edit": m.tab = .settings; m.settingsPath = [.editProfile]
        case "username": m.tab = .settings; m.settingsPath = [.username]
        case "collectibles": m.tab = .settings; m.settingsPath = [.collectibles]
        case "coins": m.tab = .settings; m.settingsPath = [.coins]
        case "privacy": m.tab = .settings; m.settingsPath = [.privacy]
        case "appearance": m.tab = .settings; m.settingsPath = [.appearance]
        case "sessions": m.tab = .settings; m.settingsPath = [.sessions]
        case "admin": m.tab = .settings; m.settingsPath = [.admin]
        case "about": m.tab = .settings; m.settingsPath = [.about]
        case "join":
            if let c = chat(arg), let info: ChatItem = try? await API.call("/chats/\(c.id)"), let l = info.inviteLink { m.joinCode = l.split(separator: "/").last.map(String.init) }
        default: break
        }
    }

    /// В открытом чате: показать меню сообщения (для скриншота)
    static func chatOpened(_ model: ChatModel, show: (Message) -> Void) async {
        guard menuFor != nil else { return }
        menuFor = nil
        try? await Task.sleep(for: .milliseconds(600))
        if let msg = model.messages.last(where: { !$0.isOut && !$0.isService && !$0.plain.isEmpty }) { show(msg) }
    }
}
