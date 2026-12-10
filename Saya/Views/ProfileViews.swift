import SwiftUI
import UIKit
import PhotosUI

// MARK: - Профиль пользователя (как в Telegram)

struct UserProfileView: View {
    let userId: Int
    @Environment(AppModel.self) private var app
    @State private var u: UserCard?
    @State private var media: ChatMediaResponse?
    @State private var tab = 0
    @State private var error: String?
    @State private var viewer: URL?
    @State private var stories = StoriesStore.shared
    @State private var confirmBlock = false
    @State private var collectible: String?
    @State private var qrUser: UserCard?

    var body: some View {
        ScrollView {
            if let u {
                VStack(spacing: 18) {
                    ProfileHeader(id: u.id, name: u.name, photo: u.photo, subtitle: u.statusText, online: u.online == true, verified: u.verified == true,
                                  ring: stories.hasStories(u.id), seen: !stories.unseen(u.id)) {
                        if stories.hasStories(u.id) { stories.open(userId: u.id) } else if let p = API.media(u.photo) { viewer = p }
                    }
                    actionButtons(u)
                    infoCard(u)
                    if u.isMe != true { contactCard(u) }
                    mediaSection
                }
                .padding(.horizontal, 16).padding(.bottom, 40)
            } else if let error {
                ErrorView(text: error) { Task { await load() } }.padding(.top, 100)
            } else {
                ProgressView().padding(.top, 140)
            }
        }
        .background(ProfileBackground(id: userId))
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if let u, u.isMe != true {
                ToolbarItem(placement: .topBarTrailing) {
                    Menu {
                        Button { share(u) } label: { Label("Поделиться контактом", systemImage: "square.and.arrow.up") }
                        Button { Task { await toggleContact(u) } } label: { Label(u.isContact == true ? "Удалить из контактов" : "Добавить в контакты", systemImage: u.isContact == true ? "person.badge.minus" : "person.badge.plus") }
                        Button(role: .destructive) { confirmBlock = true } label: { Label(u.blocked == true ? "Разблокировать" : "Заблокировать", systemImage: "hand.raised") }
                        Button(role: .destructive) { Task { await report(u) } } label: { Label("Пожаловаться", systemImage: "exclamationmark.bubble") }
                    } label: { Image(systemName: "ellipsis") }
                }
            }
        }
        .task { await load() }
        .fullScreenCover(item: Binding(get: { viewer.map(ViewerURL.init) }, set: { viewer = $0?.url })) { PhotoViewer(url: $0.url) }
        .fullScreenCover(item: $stories.viewer) { StoryViewer(start: $0) }
        .sheet(item: Binding(get: { collectible.map(JoinCode.init) }, set: { collectible = $0?.code })) { c in
            CollectibleSheet(username: c.code).presentationDetents([.medium, .large])
        }
        .sheet(item: $qrUser) { q in
            QRCardSheet(title: q.name, subtitle: "@" + (q.username ?? ""), link: API.profileLink(q.username ?? ""), id: q.id, photo: q.photo)
        }
        .confirmationDialog(u?.blocked == true ? "Разблокировать \(u?.name ?? "")?" : "Заблокировать \(u?.name ?? "")?", isPresented: $confirmBlock, titleVisibility: .visible) {
            Button(u?.blocked == true ? "Разблокировать" : "Заблокировать", role: .destructive) { Task { if let u { await block(u) } } }
        } message: { Text(u?.blocked == true ? "Пользователь снова сможет писать вам." : "Пользователь не сможет писать вам и видеть ваши истории.") }
    }

    private func actionButtons(_ u: UserCard) -> some View {
        GlassEffectContainer(spacing: 10) {
            HStack(spacing: 10) {
                ProfileAction(icon: "message.fill", title: u.isMe == true ? "Избранное" : "Написать") { Task { await openChat(u) } }
                if u.isMe != true {
                    ProfileAction(icon: u.muted == true ? "bell.fill" : "bell.slash.fill", title: u.muted == true ? "Звук" : "Без звука") { Task { await mute(u) } }
                        .disabled(u.chatId == nil)
                    ProfileAction(icon: "qrcode", title: "QR-код") { share(u) }
                    ProfileAction(icon: u.isContact == true ? "person.fill.checkmark" : "person.fill.badge.plus", title: u.isContact == true ? "В контактах" : "Добавить") { Task { await toggleContact(u) } }
                } else {
                    ProfileAction(icon: "pencil", title: "Изменить") { app.push(.editProfile) }
                    ProfileAction(icon: "qrcode", title: "QR-код") { app.qr = true }
                }
            }
        }
    }

    private func infoCard(_ u: UserCard) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            let names = u.usernames ?? (u.username.map { [$0] } ?? [])
            if !names.isEmpty {
                InfoRow(title: "имя пользователя") {
                    FlowLayout(spacing: 6) {
                        ForEach(names, id: \.self) { n in
                            Button {
                                Task { await openName(n) }
                            } label: { Text("@" + n).foregroundStyle(Color.sayaAccent) }
                            .buttonStyle(.plain)
                            .contextMenu {
                                Button { UIPasteboard.general.string = "@" + n; Toast.show("Имя скопировано", icon: "at") } label: { Label("Копировать", systemImage: "doc.on.doc") }
                                Button { UIPasteboard.general.string = API.profileLink(n); Toast.show("Ссылка скопирована", icon: "link") } label: { Label("Копировать ссылку", systemImage: "link") }
                            }
                        }
                    }
                } trailing: {
                    Image(systemName: "qrcode").foregroundStyle(Color.sayaAccent)
                }
                .onTapGesture { share(u) }
                Divider().padding(.leading, 16)
            }
            if let b = u.bio, !b.isEmpty {
                InfoRow(title: "о себе") { Text(LinkText.attributed(b, out: false)) }
                Divider().padding(.leading, 16)
            }
            if (u.commonGroups ?? 0) > 0 {
                InfoRow(title: "общие группы") { Text("\(u.commonGroups ?? 0)") }
            }
            if names.isEmpty && (u.bio ?? "").isEmpty && (u.commonGroups ?? 0) == 0 {
                InfoRow(title: "профиль") { Text("Пользователь не заполнил профиль").foregroundStyle(.secondary) }
            }
        }
        .glassEffect(.regular, in: .rect(cornerRadius: 24))
    }

    private func contactCard(_ u: UserCard) -> some View {
        VStack(spacing: 0) {
            Button { Task { await toggleContact(u) } } label: {
                Label(u.isContact == true ? "Удалить из контактов" : "Добавить в контакты", systemImage: u.isContact == true ? "person.badge.minus" : "person.badge.plus")
                    .frame(maxWidth: .infinity, alignment: .leading).padding(16)
            }
            Divider().padding(.leading, 16)
            Button(role: .destructive) { confirmBlock = true } label: {
                Label(u.blocked == true ? "Разблокировать" : "Заблокировать", systemImage: "hand.raised.fill")
                    .frame(maxWidth: .infinity, alignment: .leading).padding(16)
            }
            .foregroundStyle(.red)
        }
        .buttonStyle(.plain)
        .glassEffect(.regular, in: .rect(cornerRadius: 24))
    }

    @ViewBuilder private var mediaSection: some View {
        if let media, !(media.media.isEmpty && media.links.isEmpty) {
            SharedMediaView(media: media, tab: $tab) { viewer = $0 }
        }
    }

    // MARK: данные

    private func load() async {
        do {
            let r: UserCard = try await API.call("/users/\(userId)")
            withAnimation { u = r }
            if let c = r.chatId, let m: ChatMediaResponse = try? await API.call("/chats/\(c)/media") { media = m }
        } catch { self.error = error.localizedDescription }
    }

    private func openChat(_ u: UserCard) async {
        do {
            let c: ChatItem = try await API.call(u.isMe == true ? "/chats/saved" : "/chats/private", method: "POST", body: ["user_id": u.id])
            app.push(.chat(c.id))
        } catch { Toast.error(error) }
    }

    private func openName(_ n: String) async {
        if let _: CollectibleInfo = try? await API.call("/collectibles/\(n)") { collectible = n }
        else { UIPasteboard.general.string = "@" + n; Toast.show("Имя скопировано", icon: "at") }
    }

    private func mute(_ u: UserCard) async {
        guard let c = u.chatId else { return }
        let v = u.muted != true
        self.u?.muted = v
        _ = try? await API.call("/chats/\(c)/settings", method: "POST", body: ["muted": v], as: API.OK.self)
        ChatsStore.shared.update(c) { $0.muted = v }
        Toast.show(v ? "Уведомления выключены" : "Уведомления включены", icon: v ? "bell.slash.fill" : "bell.fill")
    }

    private func toggleContact(_ u: UserCard) async {
        do {
            if u.isContact == true { _ = try await API.call("/contacts/\(u.id)", method: "DELETE", as: API.OK.self) }
            else { _ = try await API.call("/contacts", method: "POST", body: ["user_id": u.id], as: API.OK.self) }
            self.u?.isContact = !(u.isContact == true)
            Toast.show(u.isContact == true ? "Удалён из контактов" : "Добавлен в контакты", icon: "person.crop.circle.fill.badge.checkmark")
        } catch { Toast.error(error) }
    }

    private func block(_ u: UserCard) async {
        let v = u.blocked != true
        _ = try? await API.call("/users/\(u.id)/block", method: "POST", body: ["blocked": v], as: API.OK.self)
        self.u?.blocked = v
        Toast.show(v ? "Пользователь заблокирован" : "Пользователь разблокирован", icon: "hand.raised.fill")
    }

    private func report(_ u: UserCard) async {
        _ = try? await API.call("/users/\(u.id)/report", method: "POST", body: ["reason": "spam"], as: API.OK.self)
        Toast.show("Жалоба отправлена", icon: "exclamationmark.bubble.fill")
    }

    private func share(_ u: UserCard) {
        if u.username != nil { qrUser = u }
        else { Toast.show("У пользователя нет имени пользователя", icon: "at") }
    }
}

// MARK: - Шапка профиля

struct ProfileHeader: View {
    let id: Int
    let name: String
    var photo: String?
    var subtitle: String
    var online = false
    var verified = false
    var ring = false
    var seen = true
    var saved = false
    var tap: () -> Void = {}

    var body: some View {
        VStack(spacing: 10) {
            Button(action: tap) {
                StoryRing(active: ring, seen: seen, size: 110) {
                    Avatar(id: id, name: name, photo: photo, size: 110, saved: saved)
                }
                .shadow(color: SayaGradient.peer(id).opacity(0.35), radius: 24, y: 10)
            }
            .buttonStyle(.plain)
            HStack(spacing: 6) {
                Text(name).font(.title2.bold()).multilineTextAlignment(.center)
                if verified { VerifiedBadge(size: 20) }
            }
            Text(subtitle).font(.subheadline).foregroundStyle(online ? Color.sayaAccent : .secondary)
        }
        .padding(.top, 12)
        .frame(maxWidth: .infinity)
    }
}

struct ProfileBackground: View {
    let id: Int
    @Environment(\.colorScheme) private var scheme
    var body: some View {
        ZStack(alignment: .top) {
            Color(.systemGroupedBackground)
            LinearGradient(colors: [SayaGradient.peer(id).opacity(scheme == .dark ? 0.35 : 0.25), .clear], startPoint: .top, endPoint: .bottom)
                .frame(height: 380)
        }
        .ignoresSafeArea()
    }
}

struct ProfileAction: View {
    let icon: String
    let title: String
    var action: () -> Void
    @Environment(\.isEnabled) private var enabled
    var body: some View {
        Button { Haptic.tap(); action() } label: {
            VStack(spacing: 5) {
                Image(systemName: icon).font(.system(size: 19, weight: .semibold))
                Text(title).font(.caption.weight(.medium)).lineLimit(1).minimumScaleFactor(0.8)
            }
            .foregroundStyle(Color.sayaAccent)
            .frame(maxWidth: .infinity).frame(height: 62)
            .opacity(enabled ? 1 : 0.4)
        }
        .buttonStyle(.plain)
        .glassEffect(.regular.interactive(), in: .rect(cornerRadius: 18))
    }
}

struct InfoRow<C: View, T: View>: View {
    let title: String
    @ViewBuilder var content: () -> C
    @ViewBuilder var trailing: () -> T
    init(title: String, @ViewBuilder content: @escaping () -> C, @ViewBuilder trailing: @escaping () -> T) {
        self.title = title; self.content = content; self.trailing = trailing
    }
    var body: some View {
        HStack {
            VStack(alignment: .leading, spacing: 3) {
                content()
                Text(title).font(.caption).foregroundStyle(.secondary)
            }
            Spacer()
            trailing()
        }
        .padding(.horizontal, 16).padding(.vertical, 12)
        .contentShape(Rectangle())
    }
}

extension InfoRow where T == EmptyView {
    init(title: String, @ViewBuilder content: @escaping () -> C) {
        self.init(title: title, content: content, trailing: { EmptyView() })
    }
}

// MARK: - Медиа и ссылки из переписки

struct SharedMediaView: View {
    let media: ChatMediaResponse
    @Binding var tab: Int
    var open: (URL) -> Void
    var body: some View {
        VStack(spacing: 12) {
            Picker("", selection: $tab) {
                Text("Медиа \(media.media.count)").tag(0)
                Text("Ссылки \(media.links.count)").tag(1)
            }
            .pickerStyle(.segmented)
            if tab == 0 {
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 2), count: 3), spacing: 2) {
                    ForEach(media.media) { m in
                        let u = API.media(m.url)
                        RemoteImage(url: u)
                            .frame(minWidth: 0, maxWidth: .infinity).aspectRatio(1, contentMode: .fill)
                            .clipped()
                            .contentShape(Rectangle())
                            .onTapGesture { if let u { open(u) } }
                    }
                }
                .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
                if media.media.isEmpty { Text("Здесь будут фото из переписки").foregroundStyle(.secondary).padding() }
            } else {
                VStack(alignment: .leading, spacing: 0) {
                    ForEach(media.links) { l in
                        HStack(spacing: 12) {
                            Image(systemName: "link").foregroundStyle(.white).frame(width: 40, height: 40).background(SayaGradient.bubble, in: RoundedRectangle(cornerRadius: 10))
                            VStack(alignment: .leading, spacing: 2) {
                                Text(LinkText.attributed(l.text, out: false)).lineLimit(2).font(.subheadline)
                                Text(ChatTime.short(l.at)).font(.caption).foregroundStyle(.secondary)
                            }
                        }
                        .padding(12)
                        Divider().padding(.leading, 64)
                    }
                    if media.links.isEmpty { Text("Ссылок пока нет").foregroundStyle(.secondary).padding() }
                }
                .glassEffect(.regular, in: .rect(cornerRadius: 22))
            }
        }
    }
}

// MARK: - Группа или канал: информация

struct ChatInfoView: View {
    let chatId: Int
    @Environment(AppModel.self) private var app
    @State private var c: ChatItem?
    @State private var members: [UserCard] = []
    @State private var media: ChatMediaResponse?
    @State private var tab = 0
    @State private var edit = false
    @State private var addMembers = false
    @State private var confirmLeave = false
    @State private var viewer: URL?
    @State private var qr = false

    var body: some View {
        ScrollView {
            if let c {
                VStack(spacing: 18) {
                    ProfileHeader(id: c.id, name: c.title, photo: c.photo, subtitle: Plural.members(c.membersCount ?? 0, channel: c.isChannel), verified: c.verified == true) {
                        if let p = API.media(c.photo) { viewer = p }
                    }
                    GlassEffectContainer(spacing: 10) {
                        HStack(spacing: 10) {
                            if c.member == true {
                                ProfileAction(icon: c.muted == true ? "bell.fill" : "bell.slash.fill", title: c.muted == true ? "Звук" : "Без звука") { Task { await mute(c) } }
                            } else {
                                ProfileAction(icon: "plus.circle.fill", title: c.isChannel ? "Подписаться" : "Вступить") { Task { await join(c) } }
                            }
                            ProfileAction(icon: "message.fill", title: c.isChannel ? "Канал" : "Чат") { app.push(.chat(c.id)) }
                            if c.isAdmin {
                                ProfileAction(icon: "person.badge.plus", title: "Добавить") { addMembers = true }
                            }
                            ProfileAction(icon: "qrcode", title: "QR-код") { qr = true }
                        }
                    }
                    about(c)
                    if c.isAdmin, let link = c.inviteLink { inviteCard(link) }
                    if c.isGroup || c.isAdmin { membersCard(c) }
                    if let media, !(media.media.isEmpty && media.links.isEmpty) { SharedMediaView(media: media, tab: $tab) { viewer = $0 } }
                    if c.member == true {
                        Button(role: .destructive) { confirmLeave = true } label: {
                            Label(c.isChannel ? "Покинуть канал" : "Покинуть группу", systemImage: "rectangle.portrait.and.arrow.right")
                                .frame(maxWidth: .infinity).padding(16)
                        }
                        .foregroundStyle(.red)
                        .buttonStyle(.plain)
                        .glassEffect(.regular, in: .rect(cornerRadius: 22))
                    }
                }
                .padding(.horizontal, 16).padding(.bottom, 40)
            } else { ProgressView().padding(.top, 140) }
        }
        .background(ProfileBackground(id: chatId))
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if c?.isAdmin == true {
                ToolbarItem(placement: .topBarTrailing) { Button("Изм.") { edit = true } }
            }
        }
        .task { await load() }
        .sheet(isPresented: $edit, onDismiss: { Task { await load() } }) { if let c { ChatEditSheet(chat: c) } }
        .sheet(isPresented: $addMembers, onDismiss: { Task { await load() } }) {
            MemberPicker(title: "Добавить участников", exclude: Set(members.map(\.id))) { ids in
                _ = try? await API.call("/chats/\(chatId)/members", method: "POST", body: ["user_ids": ids], as: API.OK.self)
                Toast.show("Участники добавлены", icon: "person.2.fill")
            }
        }
        .sheet(isPresented: $qr) {
            if let c { QRCardSheet(title: c.title, subtitle: c.username.map { "@" + $0 } ?? (c.isChannel ? "Канал" : "Группа"), link: c.username.map(API.profileLink) ?? c.inviteLink ?? API.server, id: c.id, photo: c.photo) }
        }
        .fullScreenCover(item: Binding(get: { viewer.map(ViewerURL.init) }, set: { viewer = $0?.url })) { PhotoViewer(url: $0.url) }
        .confirmationDialog(c?.isChannel == true ? "Покинуть канал?" : "Покинуть группу?", isPresented: $confirmLeave, titleVisibility: .visible) {
            Button("Покинуть", role: .destructive) { Task { await leave() } }
            if c?.role == "owner" {
                Button(c?.isChannel == true ? "Удалить канал для всех" : "Удалить группу для всех", role: .destructive) { Task { await deleteAll() } }
            }
        }
    }

    @ViewBuilder private func about(_ c: ChatItem) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            if let a = c.about, !a.isEmpty {
                InfoRow(title: "описание") { Text(LinkText.attributed(a, out: false)) }
                Divider().padding(.leading, 16)
            }
            if let u = c.username {
                InfoRow(title: "ссылка") { Text(API.profileLink(u).replacingOccurrences(of: "https://", with: "")).foregroundStyle(Color.sayaAccent) } trailing: {
                    ShareLink(item: URL(string: API.profileLink(u))!) { Image(systemName: "square.and.arrow.up").foregroundStyle(Color.sayaAccent) }
                }
                .onTapGesture { UIPasteboard.general.string = API.profileLink(u); Toast.show("Ссылка скопирована", icon: "link") }
            } else {
                InfoRow(title: "тип") { Text(c.isChannel ? "Частный канал" : "Частная группа") }
            }
        }
        .glassEffect(.regular, in: .rect(cornerRadius: 24))
    }

    private func inviteCard(_ link: String) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("ССЫЛКА-ПРИГЛАШЕНИЕ").font(.caption.weight(.semibold)).foregroundStyle(.secondary)
            Text(link.replacingOccurrences(of: "https://", with: "")).font(.body.monospaced()).lineLimit(1).truncationMode(.middle)
                .padding(12).frame(maxWidth: .infinity, alignment: .leading)
                .background(Color.primary.opacity(0.06), in: RoundedRectangle(cornerRadius: 12))
            HStack(spacing: 10) {
                Button { UIPasteboard.general.string = link; Toast.show("Ссылка скопирована", icon: "link") } label: { Label("Копировать", systemImage: "doc.on.doc").frame(maxWidth: .infinity) }
                    .buttonStyle(.glassProminent)
                ShareLink(item: URL(string: link)!) { Label("Поделиться", systemImage: "square.and.arrow.up").frame(maxWidth: .infinity) }
                    .buttonStyle(.glass)
            }
            .controlSize(.large)
            Button("Сбросить ссылку") { Task { await resetLink() } }.font(.footnote).foregroundStyle(.red)
        }
        .padding(16)
        .glassEffect(.regular, in: .rect(cornerRadius: 24))
    }

    private func membersCard(_ c: ChatItem) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Text(c.isChannel ? "АДМИНИСТРАТОРЫ" : Plural.members(c.membersCount ?? 0, channel: false).uppercased()).font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                Spacer()
                if c.isAdmin { Button("Все") { app.push(.members(c.id)) }.font(.subheadline) }
            }
            .padding(.horizontal, 16).padding(.top, 14).padding(.bottom, 6)
            if c.isAdmin {
                Button { addMembers = true } label: {
                    Label(c.isChannel ? "Добавить подписчиков" : "Добавить участников", systemImage: "person.badge.plus").foregroundStyle(Color.sayaAccent)
                        .padding(.horizontal, 16).padding(.vertical, 10)
                }
                .buttonStyle(.plain)
            }
            ForEach(members.prefix(8)) { u in
                Button { app.push(.user(u.id)) } label: { MemberRow(u: u) }
                    .buttonStyle(.plain)
            }
        }
        .padding(.bottom, 6)
        .glassEffect(.regular, in: .rect(cornerRadius: 24))
    }

    private func load() async {
        if let r: ChatItem = try? await API.call("/chats/\(chatId)") { withAnimation { c = r } }
        if let m: MembersResponse = try? await API.call("/chats/\(chatId)/members") { members = m.members }
        if let m: ChatMediaResponse = try? await API.call("/chats/\(chatId)/media") { media = m }
    }
    private func mute(_ c: ChatItem) async {
        let v = c.muted != true
        self.c?.muted = v
        _ = try? await API.call("/chats/\(c.id)/settings", method: "POST", body: ["muted": v], as: API.OK.self)
        ChatsStore.shared.update(c.id) { $0.muted = v }
        Toast.show(v ? "Уведомления выключены" : "Уведомления включены", icon: v ? "bell.slash.fill" : "bell.fill")
    }
    private func join(_ c: ChatItem) async {
        do { let r: ChatItem = try await API.call("/chats/\(c.id)/join", method: "POST"); self.c = r; await ChatsStore.shared.load(); Toast.show(c.isChannel ? "Вы подписались" : "Вы вступили в группу") } catch { Toast.error(error) }
    }
    private func leave() async {
        _ = try? await API.call("/chats/\(chatId)/leave", method: "POST", as: API.OK.self)
        await ChatsStore.shared.load()
        app.chatsPath = []
        Toast.show("Вы покинули «\(c?.title ?? "")»", icon: "rectangle.portrait.and.arrow.right")
    }
    private func deleteAll() async {
        _ = try? await API.call("/chats/\(chatId)", method: "DELETE", body: ["for_all": true], as: API.OK.self)
        await ChatsStore.shared.load()
        app.chatsPath = []
    }
    private func resetLink() async {
        if let r: LinkResponse = try? await API.call("/chats/\(chatId)/invite-link", method: "POST") { c?.inviteLink = r.link; Toast.show("Новая ссылка создана", icon: "link") }
    }
}

struct MemberRow: View {
    let u: UserCard
    var body: some View {
        HStack(spacing: 12) {
            ZStack(alignment: .bottomTrailing) {
                Avatar(id: u.id, name: u.name, photo: u.photo, size: 42)
                if u.online == true { OnlineDot(size: 12) }
            }
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 4) {
                    Text(u.name).font(.body.weight(.medium)).lineLimit(1)
                    if u.verified == true { VerifiedBadge(size: 13) }
                }
                Text(u.statusText).font(.caption).foregroundStyle(u.online == true ? Color.sayaAccent : .secondary)
            }
            Spacer()
            if let r = u.role, r != "member" {
                Text(r == "owner" ? "владелец" : "админ").font(.caption).foregroundStyle(.secondary)
            }
        }
        .padding(.horizontal, 16).padding(.vertical, 8)
        .contentShape(Rectangle())
    }
}

// MARK: - Все участники

struct MembersView: View {
    let chatId: Int
    @Environment(AppModel.self) private var app
    @State private var list: [UserCard] = []
    @State private var chat: ChatItem?
    @State private var q = ""

    var body: some View {
        List {
            ForEach(list.filter { q.isEmpty || $0.name.localizedCaseInsensitiveContains(q) || ($0.username ?? "").localizedCaseInsensitiveContains(q) }) { u in
                Button { app.push(.user(u.id)) } label: { MemberRow(u: u) }
                    .buttonStyle(.plain)
                    .listRowInsets(EdgeInsets())
                    .swipeActions {
                        if chat?.isAdmin == true && u.role != "owner" && u.id != app.me?.id {
                            Button(role: .destructive) { Task { await remove(u) } } label: { Label("Удалить", systemImage: "person.badge.minus") }
                            if chat?.role == "owner" {
                                Button { Task { await admin(u, u.role != "admin") } } label: { Label(u.role == "admin" ? "Снять админа" : "Сделать админом", systemImage: "star.fill") }.tint(.orange)
                            }
                        }
                    }
            }
        }
        .listStyle(.plain)
        .searchable(text: $q, prompt: "Поиск участников")
        .navigationTitle(chat?.isChannel == true ? "Подписчики" : "Участники")
        .task { await load() }
    }

    private func load() async {
        chat = try? await API.call("/chats/\(chatId)")
        if let m: MembersResponse = try? await API.call("/chats/\(chatId)/members") { list = m.members }
    }
    private func remove(_ u: UserCard) async {
        do { _ = try await API.call("/chats/\(chatId)/members/\(u.id)", method: "DELETE", as: API.OK.self); list.removeAll { $0.id == u.id } } catch { Toast.error(error) }
    }
    private func admin(_ u: UserCard, _ v: Bool) async {
        _ = try? await API.call("/chats/\(chatId)/admins/\(u.id)", method: "POST", body: ["admin": v], as: API.OK.self)
        await load()
        Toast.show(v ? "\(u.name) теперь администратор" : "Права администратора сняты", icon: "star.fill")
    }
}

// MARK: - Редактирование группы/канала

struct ChatEditSheet: View {
    let chat: ChatItem
    @Environment(\.dismiss) private var dismiss
    @State private var title = ""
    @State private var about = ""
    @State private var publicLink = false
    @State private var username = ""
    @State private var check: UsernameCheck?
    @State private var photo: PhotosPickerItem?
    @State private var newPhoto: UIImage?
    @State private var saving = false

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    HStack {
                        Spacer()
                        PhotosPicker(selection: $photo, matching: .images) {
                            ZStack(alignment: .bottomTrailing) {
                                if let newPhoto { Image(uiImage: newPhoto).resizable().scaledToFill().frame(width: 96, height: 96).clipShape(Circle()) }
                                else { Avatar(id: chat.id, name: chat.title, photo: chat.photo, size: 96) }
                                Image(systemName: "camera.fill").font(.footnote).foregroundStyle(.white).frame(width: 30, height: 30).background(SayaGradient.bubble, in: Circle())
                            }
                        }
                        Spacer()
                    }
                    .listRowBackground(Color.clear)
                }
                Section {
                    TextField("Название", text: $title)
                    TextField("Описание", text: $about, axis: .vertical).lineLimit(2...5)
                }
                Section {
                    Toggle(chat.isChannel ? "Публичный канал" : "Публичная группа", isOn: $publicLink.animation())
                    if publicLink {
                        HStack(spacing: 0) {
                            Text(API.server.replacingOccurrences(of: "https://", with: "") + "/").foregroundStyle(.secondary).lineLimit(1)
                            TextField("имя", text: $username).textInputAutocapitalization(.never).autocorrectionDisabled()
                        }
                    }
                } footer: {
                    if publicLink {
                        Text(check?.ok == false ? (check?.error ?? "") : check?.ok == true ? "Имя свободно" : "Публичные \(chat.isChannel ? "каналы" : "группы") можно найти в поиске. Ссылка: a–z, 0–9 и _, от 5 символов.")
                            .foregroundStyle(check?.ok == false ? .red : check?.ok == true ? .green : .secondary)
                    } else {
                        Text("В частный \(chat.isChannel ? "канал" : "чат") можно попасть только по ссылке-приглашению.")
                    }
                }
            }
            .navigationTitle(chat.isChannel ? "Канал" : "Группа").navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Отмена") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) { Button("Готово") { Task { await save() } }.disabled(saving || title.trimmingCharacters(in: .whitespaces).isEmpty).fontWeight(.semibold) }
            }
            .onAppear { title = chat.title; about = chat.about ?? ""; username = chat.username ?? ""; publicLink = chat.username != nil }
            .onChange(of: photo) { _, p in Task { if let p, let d = try? await p.loadTransferable(type: Data.self) { newPhoto = UIImage(data: d) } } }
            .task(id: username) {
                guard publicLink, !username.isEmpty, username != chat.username else { check = nil; return }
                try? await Task.sleep(for: .milliseconds(350))
                check = try? await API.call("/username/check?u=\(username)")
            }
        }
    }

    private func save() async {
        saving = true
        do {
            var body: [String: Any] = ["title": title, "about": about, "username": publicLink ? username : ""]
            if let newPhoto { body["photo"] = try await API.upload(newPhoto, maxSide: 640).id }
            let _: ChatItem = try await API.call("/chats/\(chat.id)", method: "PATCH", body: body)
            await ChatsStore.shared.load()
            Toast.show("Сохранено")
            dismiss()
        } catch { Toast.error(error); saving = false }
    }
}
