import SwiftUI
import UIKit

// MARK: - Навигация по приложению

enum Route: Hashable {
    case chat(Int)
    case user(Int)
    case info(Int)
    case username
    case collectibles
    case coins
    case privacy
    case appearance
    case sessions
    case notifications
    case dataStorage
    case admin
    case members(Int)
    case editProfile
    case about
}

enum MainTab: Hashable { case chats, contacts, channels, settings, search }

@MainActor @Observable
final class AppModel {
    static let shared = AppModel()

    var me: Me?
    var loggedIn = API.token != nil
    var tab: MainTab = .chats
    var chatsPath: [Route] = []
    var contactsPath: [Route] = []
    var channelsPath: [Route] = []
    var settingsPath: [Route] = []
    var searchPath: [Route] = []

    // окна поверх всего
    var joinCode: String?
    var newMessage = false
    var qr = false
    var invite = false

    init() {
        NotificationCenter.default.addObserver(forName: .sayaUnauthorized, object: nil, queue: .main) { _ in
            Task { @MainActor in AppModel.shared.signOutLocal() }
        }
    }

    func loadMe() async {
        guard loggedIn else { return }
        if let m: Me = try? await API.call("/me") { me = m }
    }

    func signedIn(token: String, me: Me) {
        API.token = token
        self.me = me
        withAnimation(.smooth) { loggedIn = true }
    }

    func signOut() async {
        _ = try? await API.call("/auth/logout", method: "POST", as: API.OK.self)
        signOutLocal()
    }

    func signOutLocal() {
        API.token = nil
        me = nil
        chatsPath = []; contactsPath = []; channelsPath = []; settingsPath = []; searchPath = []
        ChatsStore.shared.reset()
        StoriesStore.shared.groups = []
        withAnimation(.smooth) { loggedIn = false }
    }

    /// Открыть чат из любого места: переключаемся на «Чаты»
    func openChat(_ id: Int) {
        tab = .chats
        chatsPath = [.chat(id)]
    }

    func push(_ r: Route) {
        switch tab {
        case .chats: chatsPath.append(r)
        case .contacts: contactsPath.append(r)
        case .channels: channelsPath.append(r)
        case .settings: settingsPath.append(r)
        case .search: searchPath.append(r)
        }
    }

    /// saya://u/name, saya://join/code, saya://invite/code, а также https://сервер/name
    func handle(url: URL) {
        let parts = url.pathComponents.filter { $0 != "/" }
        var kind = url.host ?? ""
        var arg = parts.first ?? ""
        if url.scheme?.hasPrefix("http") == true {
            if parts.count >= 2, parts[0] == "join" || parts[0] == "i" { kind = parts[0] == "i" ? "invite" : "join"; arg = parts[1] }
            else { kind = "u"; arg = parts.first ?? "" }
        }
        guard !arg.isEmpty else { return }
        switch kind {
        case "u": Task { await resolve(arg.replacingOccurrences(of: "@", with: "")) }
        case "join": joinCode = arg
        case "invite":
            Task {
                struct R: Decodable { let ok: Bool; var chatId: Int? }
                if let r: R = try? await API.call("/invite/\(arg)/accept", method: "POST"), let c = r.chatId { openChat(c) }
            }
        default: break
        }
    }

    func resolve(_ name: String) async {
        do {
            let r: ResolveResponse = try await API.call("/resolve/\(name)")
            if let u = r.user { push(.user(u.id)) }
            else if let c = r.chat { push(.chat(c.id)) }
            else if r.type == "collectible" { tab = .settings; settingsPath = [.collectibles] }
        } catch { Toast.error(error) }
    }
}

// MARK: - Список чатов

@MainActor @Observable
final class ChatsStore {
    static let shared = ChatsStore()
    var items: [ChatItem] = []
    var loaded = false
    var error: String?
    private var polling: Task<Void, Never>?

    var active: [ChatItem] { items.filter { $0.archived != true } }
    var archived: [ChatItem] { items.filter { $0.archived == true } }
    var unread: Int { items.filter { $0.muted != true }.reduce(0) { $0 + ($1.unread ?? 0) } }

    func reset() { items = []; loaded = false; polling?.cancel(); polling = nil }

    func load() async {
        do {
            let r: ChatsResponse = try await API.call("/chats")
            items = r.chats
            error = nil
        } catch {
            if items.isEmpty { self.error = error.localizedDescription }
        }
        loaded = true
    }

    func startPolling() {
        guard polling == nil else { return }
        polling = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(4))
                guard let self, AppModel.shared.loggedIn else { continue }
                if UIApplication.shared.applicationState == .active { await self.load() }
            }
        }
    }

    func update(_ id: Int, _ f: (inout ChatItem) -> Void) {
        if let i = items.firstIndex(where: { $0.id == id }) { f(&items[i]) }
    }

    func setting(_ c: ChatItem, _ key: String, _ v: Bool) async {
        update(c.id) { item in
            switch key {
            case "pinned": item.pinned = v
            case "muted": item.muted = v
            case "archived": item.archived = v; if v { item.pinned = false }
            case "marked": item.marked = v
            default: break
            }
        }
        sort()
        Haptic.select()
        _ = try? await API.call("/chats/\(c.id)/settings", method: "POST", body: [key: v], as: API.OK.self)
    }

    func toggleRead(_ c: ChatItem) async {
        if (c.unread ?? 0) > 0 || c.marked == true {
            update(c.id) { $0.unread = 0; $0.marked = false }
            _ = try? await API.call("/chats/\(c.id)/read", method: "POST", body: [:], as: API.OK.self)
        } else {
            await setting(c, "marked", true)
        }
    }

    func readAll() async {
        for c in items where (c.unread ?? 0) > 0 || c.marked == true {
            update(c.id) { $0.unread = 0; $0.marked = false }
            _ = try? await API.call("/chats/\(c.id)/read", method: "POST", body: [:], as: API.OK.self)
        }
        Haptic.success()
    }

    func delete(_ c: ChatItem, forAll: Bool = false) async {
        withAnimation { items.removeAll { $0.id == c.id } }
        do { _ = try await API.call("/chats/\(c.id)", method: "DELETE", body: ["for_all": forAll], as: API.OK.self) } catch { Toast.error(error) }
    }

    private func sort() {
        withAnimation(.snappy) {
            items.sort { a, b in
                if (a.pinned == true) != (b.pinned == true) { return a.pinned == true }
                return (a.at ?? 0) > (b.at ?? 0)
            }
        }
    }
}

// MARK: - Истории

@MainActor @Observable
final class StoriesStore {
    static let shared = StoriesStore()
    var groups: [StoryGroup] = []
    var viewer: StoryViewerStart?
    var composer = false
    /// 0 — ряд историй раскрыт, 1 — свёрнут в заголовок
    var collapse: CGFloat = 0

    var mine: StoryGroup? { groups.first { $0.me } }
    var others: [StoryGroup] { groups.filter { !$0.me && !$0.items.isEmpty } }

    func load() async {
        if let r: StoriesResponse = try? await API.call("/stories") { groups = r.groups }
    }

    func hasStories(_ userId: Int) -> Bool { groups.contains { $0.user.id == userId && !$0.items.isEmpty } }
    func unseen(_ userId: Int) -> Bool { groups.first { $0.user.id == userId }.map { !$0.allViewed && !$0.items.isEmpty } ?? false }

    func open(userId: Int) {
        let list = groups.filter { !$0.items.isEmpty }
        guard let i = list.firstIndex(where: { $0.user.id == userId }) else { return }
        viewer = StoryViewerStart(groups: list, index: i)
    }

    func markViewed(_ storyId: Int) {
        for gi in groups.indices {
            if let ii = groups[gi].items.firstIndex(where: { $0.id == storyId }) {
                groups[gi].items[ii].viewed = true
                groups[gi].allViewed = groups[gi].items.allSatisfy(\.viewed)
            }
        }
    }
}

struct StoryViewerStart: Identifiable {
    let id = UUID()
    let groups: [StoryGroup]
    let index: Int
}

// MARK: - Кэш картинок

final class ImageCache: @unchecked Sendable {
    static let shared = ImageCache()
    private let mem = NSCache<NSURL, UIImage>()
    private let dir: URL = {
        let d = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0].appendingPathComponent("img", isDirectory: true)
        try? FileManager.default.createDirectory(at: d, withIntermediateDirectories: true)
        return d
    }()

    init() { mem.countLimit = 300 }

    private func file(_ url: URL) -> URL {
        let name = url.absoluteString.data(using: .utf8)!.base64EncodedString().replacingOccurrences(of: "/", with: "_").suffix(120)
        return dir.appendingPathComponent(String(name))
    }

    func cached(_ url: URL) -> UIImage? {
        if let i = mem.object(forKey: url as NSURL) { return i }
        if let d = try? Data(contentsOf: file(url)), let i = UIImage(data: d) { mem.setObject(i, forKey: url as NSURL); return i }
        return nil
    }

    func load(_ url: URL) async -> UIImage? {
        if let i = cached(url) { return i }
        guard let (d, r) = try? await URLSession.shared.data(from: url), (r as? HTTPURLResponse)?.statusCode == 200,
              let i = UIImage(data: d) else { return nil }
        let prepared = await i.byPreparingForDisplay() ?? i
        mem.setObject(prepared, forKey: url as NSURL)
        try? d.write(to: file(url))
        return prepared
    }

    func clear() {
        mem.removeAllObjects()
        try? FileManager.default.removeItem(at: dir)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    }

    var diskSize: Int {
        let files = (try? FileManager.default.contentsOfDirectory(at: dir, includingPropertiesForKeys: [.fileSizeKey])) ?? []
        return files.reduce(0) { $0 + ((try? $1.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0) }
    }
}
