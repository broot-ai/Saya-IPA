import Foundation

// Модели ответа сервера (ключи сервера snake_case → camelCase автоматически)

struct MediaRef: Codable, Hashable { let id: String; let url: String }

struct Privacy: Codable, Hashable {
    var lastSeen: String
    var messages: String
    var photo: String
}

struct Me: Codable, Hashable {
    let id: Int
    var name: String
    var username: String?
    var photo: String?
    var bio: String?
    var usernames: [String]?
    var verified: Bool?
    var coins: Int
    var owner: Bool
    var tgId: Int?
    var privacy: Privacy
    var inviteCode: String?
}

struct UserCard: Codable, Identifiable, Hashable {
    let id: Int
    var name: String
    var username: String?
    var photo: String?
    var online: Bool?
    var lastSeen: Double?
    var seenRecently: Bool?
    var verified: Bool?
    var deleted: Bool?
    var bio: String?
    var usernames: [String]?
    var isContact: Bool?
    var blocked: Bool?
    var isMe: Bool?
    var commonGroups: Int?
    var hasStories: Bool?
    var chatId: Int?
    var muted: Bool?
    var mediaCount: Int?
    var role: String?
    var viewedAt: Double?
    var reaction: String?

    var statusText: String { PeerStatus.text(self) }
}

struct LastMsg: Codable, Hashable {
    let id: Int
    let text: String
    let at: Double
    let out: Bool
    var who: String?
    var photo: Bool?
    var read: Bool?
}

struct PinnedRef: Codable, Hashable { let id: Int; let text: String }

struct ChatItem: Codable, Identifiable, Hashable {
    let id: Int
    var kind: String
    var title: String
    var about: String?
    var photo: String?
    var username: String?
    var verified: Bool?
    var pinned: Bool?
    var muted: Bool?
    var archived: Bool?
    var marked: Bool?
    var role: String?
    var member: Bool?
    var peer: UserCard?
    var peerStories: Bool?
    var membersCount: Int?
    var last: LastMsg?
    var unread: Int?
    var at: Double?
    var inviteLink: String?
    var pinnedMessage: PinnedRef?
    var mediaCount: Int?
    var linksCount: Int?

    var isChannel: Bool { kind == "channel" }
    var isGroup: Bool { kind == "group" }
    var isPrivate: Bool { kind == "private" }
    var isSaved: Bool { kind == "saved" }
    var isAdmin: Bool { role == "owner" || role == "admin" }
    var canWrite: Bool { member == true && (!isChannel || isAdmin) }
}

struct ChatsResponse: Codable { let chats: [ChatItem]; let time: Double? }

struct Sender: Codable, Hashable { let id: Int; let name: String; var username: String?; var photo: String? }
struct MediaInfo: Codable, Hashable { let url: String; let w: Int?; let h: Int?; let mime: String? }
struct ReplyRef: Codable, Hashable { let id: Int; let text: String; let name: String; var photo: Bool? }
struct StoryRef: Codable, Hashable { let id: Int; var media: String?; var text: String?; var bg: Int?; var expired: Bool? }
struct Reaction: Codable, Hashable { let emoji: String; var count: Int; var mine: Bool }

struct Message: Codable, Identifiable, Hashable {
    let id: Int
    var chatId: Int
    var kind: String?
    var text: String?
    var at: Double
    var updated: Double?
    var edited: Bool?
    var pinned: Bool?
    var out: Bool?
    var sender: Sender?
    var views: Int?
    var media: MediaInfo?
    var reply: ReplyRef?
    var fwd: String?
    var story: StoryRef?
    var reactions: [Reaction]?
    var deleted: Bool?
    /// локальное: ещё отправляется / не отправилось
    var sending: Bool?
    var failed: Bool?

    var isService: Bool { kind == "service" }
    var isOut: Bool { out == true }
    var plain: String { text ?? "" }
    var preview: String {
        if deleted == true { return "Сообщение удалено" }
        if media != nil { return plain.isEmpty ? "Фотография" : plain }
        return plain
    }
}

struct MessagesResponse: Codable {
    let messages: [Message]
    var typing: [String]?
    var peerRead: Int?
    var time: Double?
    var hasMore: Bool?
    var peer: UserCard?
}

struct UsersResponse: Codable { let contacts: [UserCard] }
struct MembersResponse: Codable { let members: [UserCard] }
struct SearchResponse: Codable {
    struct Hit: Codable, Hashable { struct C: Codable, Hashable { let id: Int; let title: String; var photo: String?; let kind: String }; let chat: C; let message: Message }
    let users: [UserCard]
    let chats: [ChatItem]
    let messages: [Hit]
}
struct ResolveResponse: Codable { let type: String; var user: UserCard?; var chat: ChatItem?; var username: String? }
struct InviteInfo: Codable { let code: String; let link: String; let invited: Int; let text: String }
struct ChatMediaResponse: Codable {
    struct M: Codable, Hashable, Identifiable { let msgId: Int; let at: Double; let url: String; let w: Int?; let h: Int?; var id: Int { msgId } }
    struct L: Codable, Hashable, Identifiable { let msgId: Int; let at: Double; let text: String; var id: Int { msgId } }
    let media: [M]
    let links: [L]
}
struct SessionsResponse: Codable {
    struct S: Codable, Identifiable, Hashable { let id: String; let device: String; let created: Double; let lastUsed: Double; let current: Bool }
    let sessions: [S]
}
struct LinkResponse: Codable { let link: String }

// Истории
struct StoryUser: Codable, Hashable { let id: Int; let name: String; var photo: String?; var username: String? }
struct StoryItem: Codable, Identifiable, Hashable {
    let id: Int
    var media: String?
    var text: String
    var bg: Int
    var at: Double
    var expires: Double
    var viewed: Bool
    var views: Int?
    var privacy: String?
}
struct StoryGroup: Codable, Identifiable, Hashable {
    let user: StoryUser
    var items: [StoryItem]
    let me: Bool
    var allViewed: Bool
    var id: Int { user.id }
}
struct StoriesResponse: Codable { let groups: [StoryGroup] }
struct ViewersResponse: Codable { let viewers: [UserCard] }

// Имена пользователей и коллекционные имена
struct UsernameState: Codable {
    struct Extra: Codable, Identifiable, Hashable { let username: String; var active: Bool; var collectible: Bool; var id: String { username.lowercased() } }
    let username: String?
    var extra: [Extra]
    let min: Int
    let max: Int
    let privileged: Bool
}
struct UsernameCheck: Codable { let ok: Bool; var empty: Bool?; var mine: Bool?; var collectible: Bool?; var error: String?; var text: String? }
struct CollectibleOwner: Codable, Hashable { let id: Int; let name: String; var photo: String? }
struct CollectibleItem: Codable, Identifiable, Hashable {
    let username: String
    var price: Int?
    var forSale: Bool
    var mine: Bool
    var owner: CollectibleOwner?
    var created: Double?
    var id: String { username }
}
struct CollectiblesResponse: Codable { let balance: Int; let owner: Bool; let items: [CollectibleItem] }
struct CollectibleInfo: Codable {
    let username: String
    var price: Int?
    var forSale: Bool
    var mine: Bool
    var owner: UserCard?
    var acquired: Double?
    var created: Double?
    var balance: Int
}
struct CoinsResponse: Codable {
    struct H: Codable, Hashable { let amount: Int; let reason: String; let at: Double }
    let balance: Int
    let history: [H]
}
struct AdminStats: Codable { let users: Int; let online: Int; let chats: Int; let groups: Int; let channels: Int; let messages: Int; let stories: Int }

// Вход
struct AuthStart: Codable { let code: String; var bot: String?; var link: String?; var tg: String? }
struct AuthPoll: Codable { let status: String; var token: String?; var user: Me? }
