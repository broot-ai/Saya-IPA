import SwiftUI
import UIKit

// MARK: - Данные открытого чата: загрузка, опрос новых сообщений, отправка

@MainActor @Observable
final class ChatModel {
    let chatId: Int
    var chat: ChatItem?
    var messages: [Message] = []
    var typing: [String] = []
    var peerRead = 0
    var hasMore = true
    var loading = true
    var loadingOlder = false
    var error: String?
    var peer: UserCard?
    /// id сообщения, к которому нужно прокрутить
    var scrollTarget: Int?
    var newCount = 0

    private var since: Double = 0
    private var poll: Task<Void, Never>?
    private var tempId = -1
    private var lastTyping = Date.distantPast

    init(chatId: Int) { self.chatId = chatId }

    var lastId: Int { messages.last(where: { $0.id > 0 })?.id ?? 0 }

    func start() async {
        async let info: () = loadInfo()
        await loadInitial()
        await info
        markRead()
        poll?.cancel()
        poll = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(2))
                guard let self else { return }
                if UIApplication.shared.applicationState == .active { await self.pollNew() }
            }
        }
    }

    func stop() { poll?.cancel(); poll = nil }

    func loadInfo() async {
        if let c: ChatItem = try? await API.call("/chats/\(chatId)") {
            chat = c
            if let p = c.peer { peer = p }
        }
    }

    func loadInitial() async {
        do {
            let r: MessagesResponse = try await API.call("/chats/\(chatId)/messages?limit=60")
            messages = r.messages
            apply(r)
            hasMore = r.hasMore ?? false
            error = nil
        } catch {
            self.error = error.localizedDescription
        }
        loading = false
    }

    func loadOlder() async {
        guard hasMore, !loadingOlder, let first = messages.first(where: { $0.id > 0 }) else { return }
        loadingOlder = true
        defer { loadingOlder = false }
        if let r: MessagesResponse = try? await API.call("/chats/\(chatId)/messages?before=\(first.id)&limit=50") {
            let ids = Set(messages.map(\.id))
            messages.insert(contentsOf: r.messages.filter { !ids.contains($0.id) }, at: 0)
            hasMore = r.hasMore ?? false
        }
    }

    func pollNew() async {
        guard let r: MessagesResponse = try? await API.call("/chats/\(chatId)/messages?after=\(lastId)&since=\(Int(since))") else { return }
        var added = 0
        for m in r.messages {
            if let i = messages.firstIndex(where: { $0.id == m.id }) {
                if m.deleted == true { withAnimation(.snappy) { _ = messages.remove(at: i) } }
                else { messages[i] = m }
            } else if m.deleted != true {
                // наше же отправленное, которое ещё висит как временное
                if m.isOut, let ti = messages.firstIndex(where: { $0.id < 0 && $0.plain == m.plain && $0.sending == true }) {
                    messages[ti] = m
                } else {
                    withAnimation(.spring(response: 0.38, dampingFraction: 0.82)) { messages.append(m) }
                    if !m.isOut { added += 1 }
                }
            }
        }
        apply(r)
        if added > 0 {
            newCount += added
            markRead()
            if UserDefaults.standard.object(forKey: "sounds") as? Bool ?? true { Haptic.soft() }
        }
    }

    private func apply(_ r: MessagesResponse) {
        typing = r.typing ?? []
        peerRead = max(peerRead, r.peerRead ?? 0)
        if let t = r.time { since = t }
        if let p = r.peer { peer = p }
    }

    func markRead() {
        let up = lastId
        guard up > 0 else { return }
        ChatsStore.shared.update(chatId) { $0.unread = 0; $0.marked = false }
        Task { _ = try? await API.call("/chats/\(chatId)/read", method: "POST", body: ["up_to": up], as: API.OK.self) }
    }

    func typingPing() {
        guard Date().timeIntervalSince(lastTyping) > 4 else { return }
        lastTyping = Date()
        Task { _ = try? await API.call("/chats/\(chatId)/typing", method: "POST", body: [:], as: API.OK.self) }
    }

    // MARK: отправка

    func send(text: String, replyTo: Message?, image: UIImage? = nil) async {
        let t = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !t.isEmpty || image != nil else { return }
        let tid = tempId; tempId -= 1
        var temp = Message(id: tid, chatId: chatId, kind: image == nil ? "text" : "photo", text: t, at: Date().timeIntervalSince1970 * 1000,
                           out: true, sender: AppModel.shared.me.map { Sender(id: $0.id, name: $0.name, username: $0.username, photo: $0.photo) },
                           sending: true)
        if let r = replyTo { temp.reply = ReplyRef(id: r.id, text: r.preview, name: r.sender?.name ?? "", photo: r.media != nil) }
        if let image { localImages[tid] = image; temp.media = MediaInfo(url: "local:\(tid)", w: Int(image.size.width), h: Int(image.size.height), mime: "image/jpeg") }
        withAnimation(.spring(response: 0.38, dampingFraction: 0.82)) { messages.append(temp) }
        scrollTarget = tid
        Haptic.tap()
        do {
            var body: [String: Any] = ["text": t]
            if let r = replyTo { body["reply_to"] = r.id }
            if let image {
                let up = try await API.upload(image)
                body["media_id"] = up.id
            }
            let m: Message = try await API.call("/chats/\(chatId)/messages", method: "POST", body: body)
            if let i = messages.firstIndex(where: { $0.id == tid }) {
                if messages.contains(where: { $0.id == m.id }) { messages.remove(at: i) } else { messages[i] = m }
            }
            if let image, let u = API.media(m.media?.url) { ImageCacheWarm.put(image, for: u) }
            localImages[tid] = nil
            ChatsStore.shared.update(chatId) { c in
                c.last = LastMsg(id: m.id, text: m.preview, at: m.at, out: true, who: c.isGroup ? "Вы" : nil, photo: m.media != nil, read: false)
                c.at = m.at
            }
        } catch {
            if let i = messages.firstIndex(where: { $0.id == tid }) { messages[i].sending = false; messages[i].failed = true }
            Toast.error(error)
        }
    }

    var localImages: [Int: UIImage] = [:]

    func retry(_ m: Message) async {
        messages.removeAll { $0.id == m.id }
        await send(text: m.plain, replyTo: nil, image: localImages[m.id])
    }

    func edit(_ m: Message, text: String) async {
        let t = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !t.isEmpty, t != m.plain else { return }
        if let i = messages.firstIndex(where: { $0.id == m.id }) { messages[i].text = t; messages[i].edited = true }
        do {
            let r: Message = try await API.call("/messages/\(m.id)", method: "PATCH", body: ["text": t])
            if let i = messages.firstIndex(where: { $0.id == m.id }) { messages[i] = r }
        } catch { Toast.error(error) }
    }

    func delete(_ m: Message, forAll: Bool) async {
        withAnimation(.snappy) { messages.removeAll { $0.id == m.id } }
        Haptic.medium()
        guard m.id > 0 else { return }
        do { _ = try await API.call("/messages/\(m.id)\(forAll ? "?all=1" : "")", method: "DELETE", as: API.OK.self) } catch { Toast.error(error) }
    }

    func react(_ m: Message, _ emoji: String) async {
        guard m.id > 0, let i = messages.firstIndex(where: { $0.id == m.id }) else { return }
        // мгновенно на экране
        var rs = messages[i].reactions ?? []
        let had = rs.firstIndex(where: { $0.mine })
        let same = had.map { rs[$0].emoji == emoji } ?? false
        if let h = had { rs[h].count -= 1; rs[h].mine = false; if rs[h].count <= 0 { rs.remove(at: h) } }
        if !same {
            if let j = rs.firstIndex(where: { $0.emoji == emoji }) { rs[j].count += 1; rs[j].mine = true }
            else { rs.append(Reaction(emoji: emoji, count: 1, mine: true)) }
        }
        withAnimation(.spring(response: 0.35, dampingFraction: 0.6)) { messages[i].reactions = rs.isEmpty ? nil : rs }
        Haptic.tap()
        if let r: Message = try? await API.call("/messages/\(m.id)/react", method: "POST", body: ["emoji": emoji]),
           let k = messages.firstIndex(where: { $0.id == m.id }) { messages[k].reactions = r.reactions }
    }

    func pin(_ m: Message, _ on: Bool) async {
        do {
            _ = try await API.call("/messages/\(m.id)/pin", method: "POST", body: ["pinned": on], as: API.OK.self)
            if let i = messages.firstIndex(where: { $0.id == m.id }) { messages[i].pinned = on }
            chat?.pinnedMessage = on ? PinnedRef(id: m.id, text: m.preview) : nil
            Toast.show(on ? "Сообщение закреплено" : "Сообщение откреплено", icon: on ? "pin.fill" : "pin.slash.fill")
        } catch { Toast.error(error) }
    }

    func join() async {
        do {
            let c: ChatItem = try await API.call("/chats/\(chatId)/join", method: "POST")
            chat = c
            Toast.show(c.isChannel ? "Вы подписались на канал" : "Вы вступили в группу")
            await ChatsStore.shared.load()
        } catch { Toast.error(error) }
    }

    func setMuted(_ v: Bool) async {
        chat?.muted = v
        _ = try? await API.call("/chats/\(chatId)/settings", method: "POST", body: ["muted": v], as: API.OK.self)
        Toast.show(v ? "Уведомления выключены" : "Уведомления включены", icon: v ? "bell.slash.fill" : "bell.fill")
    }
}

enum ImageCacheWarm {
    static func put(_ image: UIImage, for url: URL) {
        Task { _ = await ImageCache.shared.load(url) }
    }
}
