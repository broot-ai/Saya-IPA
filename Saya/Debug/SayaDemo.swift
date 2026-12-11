import SwiftUI

/// Демо-режим для скриншотов в облачной сборке:
///   -server_url http://localhost:8787 -devLogin 6254951831 -screen chat:Амина
/// Работает только с локальным сервером разработки (на боевом сервере вход /dev/login выключен).
@MainActor
enum SayaDemo {
    private static var args: [String] { ProcessInfo.processInfo.arguments }
    static func value(_ k: String) -> String? {
        guard let i = args.firstIndex(of: k), i + 1 < args.count else { return nil }
        return args[i + 1]
    }
    static var screen: String? { value("-screen") }
    private static var routed = false

    static func login() async {
        guard let id = value("-devLogin").flatMap(Int.init) else { return }
        // демо-скриншоты: пояснения о разрешениях уже показаны
        for k in ["sensitive", "camera", "location", "notifications"] { UserDefaults.standard.set(true, forKey: "intro.seen." + k) }
        if screen == "login" { API.token = nil; return }
        struct R: Decodable { let token: String }
        for _ in 0..<3 {
            if let r: R = try? await API.call("/dev/login", method: "POST", body: ["id": id]) {
                API.token = r.token
                // правила сообщества уже приняты, чтобы не закрывали экран
                let _: OK? = try? await API.call("/me/terms", method: "POST")
                return
            }
            try? await Task.sleep(for: .seconds(1))
        }
    }

    static func route(_ model: AppModel) async {
        guard let s = screen, !routed else { return }
        routed = true
        let parts = s.split(separator: ":", maxSplits: 1).map(String.init)
        let kind = parts[0], arg = parts.count > 1 ? parts[1] : ""
        try? await Task.sleep(for: .milliseconds(400))
        switch kind {
        case "feed": model.selectedTab = .feed
        case "chats": model.selectedTab = .chats
        case "contacts": model.selectedTab = .contacts
        case "profile": model.selectedTab = .profile
        case "qr": model.sheet = .qr
        case "compose": model.selectedTab = .feed; model.sheet = .compose
        case "user":
            if let id = Int(arg) { model.profileBox = AppModel.IdBox(id: id) }
        case "chat":
            model.selectedTab = .chats
            struct C: Decodable { let id: Int; let title: String?; let peer: P?; struct P: Decodable { let name: String? } }
            struct L: Decodable { let items: [C] }
            if let l: L = try? await API.call("/chats"),
               let c = l.items.first(where: { ($0.title ?? $0.peer?.name ?? "").hasPrefix(arg) }) {
                try? await Task.sleep(for: .milliseconds(600))
                model.chatOpen = AppModel.ChatOpen(chatId: c.id, msg: nil, summary: nil)
            }
        default: break
        }
    }
}
