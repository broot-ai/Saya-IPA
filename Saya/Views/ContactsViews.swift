import SwiftUI
import UIKit

// MARK: - Контакты

struct ContactsView: View {
    @Environment(AppModel.self) private var app
    @State private var contacts: [UserCard] = []
    @State private var loaded = false
    @State private var query = ""
    @State private var sort = 0
    @State private var addByName = false

    private var list: [UserCard] {
        let q = query.replacingOccurrences(of: "@", with: "")
        var l = q.isEmpty ? contacts : contacts.filter { $0.name.localizedCaseInsensitiveContains(q) || ($0.username ?? "").localizedCaseInsensitiveContains(q) }
        if sort == 0 { l.sort { a, b in
            if (a.online == true) != (b.online == true) { return a.online == true }
            return (a.lastSeen ?? 0) > (b.lastSeen ?? 0)
        } } else { l.sort { $0.name.localizedCompare($1.name) == .orderedAscending } }
        return l
    }

    var body: some View {
        @Bindable var m = app
        NavigationStack(path: $m.contactsPath) {
            List {
                if query.isEmpty {
                    Section {
                        Button { app.invite = true } label: { SettingsRow(symbol: "person.crop.circle.badge.plus", color: .green, title: "Пригласить друзей") }
                        Button { addByName = true } label: { SettingsRow(symbol: "at", color: .sayaBlue, title: "Найти по имени пользователя") }
                        Button { app.qr = true } label: { SettingsRow(symbol: "qrcode", color: .purple, title: "Мой QR-код") }
                    }
                    .foregroundStyle(.primary)
                }
                Section {
                    ForEach(list) { u in
                        Button { app.push(.user(u.id)) } label: { MemberRow(u: u) }
                            .buttonStyle(.plain)
                            .listRowInsets(EdgeInsets())
                            .swipeActions {
                                Button(role: .destructive) { Task { await remove(u) } } label: { Label("Удалить", systemImage: "person.badge.minus") }
                            }
                            .contextMenu {
                                Button { Task { await write(u) } } label: { Label("Написать", systemImage: "message") }
                                Button(role: .destructive) { Task { await remove(u) } } label: { Label("Удалить из контактов", systemImage: "person.badge.minus") }
                            }
                    }
                } header: {
                    if !contacts.isEmpty {
                        HStack {
                            Text("\(contacts.count) " + Plural.ru(contacts.count, "контакт", "контакта", "контактов"))
                            Spacer()
                            Picker("", selection: $sort) { Text("По времени").tag(0); Text("По имени").tag(1) }
                                .pickerStyle(.menu).font(.caption).labelsHidden()
                        }
                    }
                }
            }
            .overlay {
                if loaded && contacts.isEmpty && query.isEmpty {
                    EmptyState(icon: "person.2.fill", title: "Пока нет контактов", text: "Найдите друзей по @имени или пригласите их в Saya.", action: "Пригласить друзей") { app.invite = true }
                        .padding(.top, 160)
                }
            }
            .searchable(text: $query, prompt: "Поиск контактов")
            .navigationTitle("Контакты")
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) { Button { addByName = true } label: { Image(systemName: "plus") } }
            }
            .refreshable { await load() }
            .sayaDestinations()
            .task { await load() }
            .sheet(isPresented: $addByName, onDismiss: { Task { await load() } }) { FindByUsernameSheet() }
        }
    }

    private func load() async {
        if let r: UsersResponse = try? await API.call("/contacts") { contacts = r.contacts }
        loaded = true
    }
    private func remove(_ u: UserCard) async {
        _ = try? await API.call("/contacts/\(u.id)", method: "DELETE", as: API.OK.self)
        withAnimation { contacts.removeAll { $0.id == u.id } }
    }
    private func write(_ u: UserCard) async {
        if let c: ChatItem = try? await API.call("/chats/private", method: "POST", body: ["user_id": u.id]) { app.push(.chat(c.id)) }
    }
}

// MARK: - Найти по @имени

struct FindByUsernameSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(AppModel.self) private var app
    @State private var name = ""
    @State private var result: ResolveResponse?
    @State private var status: String?
    @FocusState private var focused: Bool

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    HStack(spacing: 2) {
                        Text("@").foregroundStyle(.secondary)
                        TextField("username", text: $name).textInputAutocapitalization(.never).autocorrectionDisabled().focused($focused)
                    }
                } footer: { if let status { Text(status) } else { Text("Введите имя пользователя, публичного канала или группы.") } }
                if let u = result?.user {
                    Section {
                        MemberRow(u: u).listRowInsets(EdgeInsets())
                        Button { Task { await add(u) } } label: { Label(u.isContact == true ? "Уже в контактах" : "Добавить в контакты", systemImage: "person.badge.plus") }
                            .disabled(u.isContact == true || u.isMe == true)
                        Button { Task { await write(u) } } label: { Label("Написать сообщение", systemImage: "message") }
                    }
                }
                if let c = result?.chat {
                    Section {
                        HStack(spacing: 12) {
                            ChatAvatar(chat: c, size: 42)
                            VStack(alignment: .leading) {
                                Text(c.title).font(.body.weight(.medium))
                                Text(Plural.members(c.membersCount ?? 0, channel: c.isChannel)).font(.caption).foregroundStyle(.secondary)
                            }
                        }
                        Button { dismiss(); app.openChat(c.id) } label: { Label(c.isChannel ? "Открыть канал" : "Открыть группу", systemImage: "arrow.right.circle") }
                    }
                }
            }
            .navigationTitle("Найти по имени").navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Закрыть") { dismiss() } } }
            .onAppear { focused = true }
            .task(id: name) {
                let n = name.trimmingCharacters(in: .whitespaces).replacingOccurrences(of: "@", with: "")
                result = nil; status = nil
                guard n.count >= 3 else { return }
                try? await Task.sleep(for: .milliseconds(400))
                do {
                    let r: ResolveResponse = try await API.call("/resolve/\(n)")
                    if r.type == "collectible" { status = "@\(n) — коллекционное имя, его можно купить в «Настройки → Коллекционные имена»." }
                    else { withAnimation { result = r } }
                } catch { status = "Никого с именем @\(n) не найдено" }
            }
        }
    }
    private func add(_ u: UserCard) async {
        _ = try? await API.call("/contacts", method: "POST", body: ["user_id": u.id], as: API.OK.self)
        result?.user?.isContact = true
        Toast.show("\(u.name) добавлен(а) в контакты", icon: "person.crop.circle.fill.badge.checkmark")
    }
    private func write(_ u: UserCard) async {
        if let c: ChatItem = try? await API.call("/chats/private", method: "POST", body: ["user_id": u.id]) { dismiss(); app.openChat(c.id) }
    }
}

// MARK: - Пригласить друзей

struct InviteFriendsSheet: View {
    @Environment(\.dismiss) private var dismiss
    @State private var info: InviteInfo?
    var body: some View {
        NavigationStack {
            VStack(spacing: 18) {
                ZStack {
                    Circle().fill(SayaGradient.brand.opacity(0.2)).frame(width: 120, height: 120)
                    SayaLogo(size: 80)
                }
                .padding(.top, 10)
                Text("Позовите друзей в Saya").font(.title2.bold())
                Text("Отправьте личную ссылку — друг сразу появится у вас в контактах и в чатах.")
                    .multilineTextAlignment(.center).foregroundStyle(.secondary).padding(.horizontal, 24)
                if let info {
                    Text(info.link.replacingOccurrences(of: "https://", with: ""))
                        .font(.callout.monospaced()).lineLimit(1).truncationMode(.middle)
                        .padding(14).frame(maxWidth: .infinity)
                        .glassEffect(.regular, in: .rect(cornerRadius: 16))
                        .onTapGesture { UIPasteboard.general.string = info.link; Toast.show("Ссылка скопирована", icon: "link") }
                    ShareLink(item: info.text) {
                        Label("Отправить приглашение", systemImage: "square.and.arrow.up").fontWeight(.semibold).frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.glassProminent).controlSize(.extraLarge)
                    if info.invited > 0 {
                        Text("Вы пригласили: \(info.invited)").font(.footnote).foregroundStyle(.secondary)
                    }
                } else { ProgressView() }
                Spacer()
            }
            .padding(.horizontal, 20)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Закрыть") { dismiss() } } }
            .task { info = try? await API.call("/invite") }
        }
    }
}

// MARK: - QR-код

struct MyQRView: View {
    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss
    var body: some View {
        Group {
            if let me = app.me {
                if let u = me.username {
                    QRCard(title: me.name, subtitle: "@" + u, link: API.profileLink(u), id: me.id, photo: me.photo)
                } else {
                    EmptyState(icon: "at", title: "Сначала выберите имя пользователя", text: "QR-код ведёт на ваш профиль по @имени.", action: "Выбрать имя") {
                        dismiss(); app.tab = .settings; app.settingsPath = [.username]
                    }
                }
            } else { ProgressView() }
        }
        .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Закрыть") { dismiss() } } }
    }
}

struct QRCardSheet: View {
    let title: String
    let subtitle: String
    let link: String
    let id: Int
    var photo: String?
    @Environment(\.dismiss) private var dismiss
    var body: some View {
        NavigationStack {
            QRCard(title: title, subtitle: subtitle, link: link, id: id, photo: photo)
                .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Закрыть") { dismiss() } } }
        }
    }
}

struct QRCard: View {
    let title: String
    let subtitle: String
    let link: String
    let id: Int
    var photo: String?
    @State private var palette = 0
    private let palettes: [[Color]] = [
        [Color(hex: 0x0A1FD0), Color(hex: 0x7DB9FF)],
        [Color(hex: 0x7B2FF7), Color(hex: 0xF107A3)],
        [Color(hex: 0x00C6A7), Color(hex: 0x1E4DD8)],
        [Color(hex: 0xFF8A00), Color(hex: 0xE52E71)],
    ]

    var body: some View {
        ZStack {
            LinearGradient(colors: palettes[palette], startPoint: .topLeading, endPoint: .bottomTrailing).ignoresSafeArea()
            SparklePattern().foregroundStyle(.white.opacity(0.12)).ignoresSafeArea()
            VStack(spacing: 22) {
                Spacer()
                VStack(spacing: 14) {
                    if let img = QR.image(link) {
                        Image(uiImage: img).interpolation(.none).resizable().scaledToFit()
                            .frame(width: 220, height: 220)
                            .colorMultiply(palettes[palette][0])
                            .overlay { Avatar(id: id, name: title, photo: photo, size: 54).overlay(Circle().stroke(.white, lineWidth: 4)) }
                    }
                    Text(subtitle.uppercased()).font(.title2.weight(.heavy)).foregroundStyle(LinearGradient(colors: palettes[palette], startPoint: .leading, endPoint: .trailing))
                }
                .padding(.top, 28).padding(.bottom, 22).padding(.horizontal, 28)
                .background(.white, in: RoundedRectangle(cornerRadius: 32, style: .continuous))
                .shadow(color: .black.opacity(0.2), radius: 30, y: 12)
                Text(title).font(.title3.bold()).foregroundStyle(.white)
                Spacer()
                HStack(spacing: 12) {
                    ForEach(palettes.indices, id: \.self) { i in
                        Button { withAnimation { palette = i }; Haptic.select() } label: {
                            Circle().fill(LinearGradient(colors: palettes[i], startPoint: .topLeading, endPoint: .bottomTrailing)).frame(width: 34, height: 34)
                                .overlay(Circle().stroke(.white, lineWidth: palette == i ? 3 : 0))
                        }
                    }
                }
                ShareLink(item: URL(string: link)!) {
                    Label("Поделиться ссылкой", systemImage: "square.and.arrow.up").fontWeight(.semibold).frame(maxWidth: .infinity)
                }
                .buttonStyle(.glass).controlSize(.extraLarge).padding(.horizontal, 24).padding(.bottom, 12)
                .foregroundStyle(.white)
            }
        }
        .navigationBarTitleDisplayMode(.inline)
    }
}

// MARK: - Каналы: рекомендации и мои

struct ChannelsView: View {
    @Environment(AppModel.self) private var app
    @State private var discover: [ChatItem] = []
    @State private var store = ChatsStore.shared
    @State private var create = false

    private var mine: [ChatItem] { store.items.filter { $0.isChannel } }

    var body: some View {
        @Bindable var m = app
        NavigationStack(path: $m.channelsPath) {
            ScrollView {
                VStack(alignment: .leading, spacing: 22) {
                    Button { create = true } label: {
                        HStack(spacing: 14) {
                            Image(systemName: "megaphone.fill").font(.title2).foregroundStyle(.white)
                                .frame(width: 54, height: 54).background(.white.opacity(0.2), in: RoundedRectangle(cornerRadius: 16))
                            VStack(alignment: .leading, spacing: 3) {
                                Text("Создать канал").font(.headline)
                                Text("Публикуйте посты для подписчиков").font(.subheadline).opacity(0.85)
                            }
                            Spacer()
                            Image(systemName: "chevron.right").font(.headline)
                        }
                        .foregroundStyle(.white)
                        .padding(16)
                        .background(SayaGradient.brand, in: RoundedRectangle(cornerRadius: 26, style: .continuous))
                    }
                    .buttonStyle(.plain)
                    if !mine.isEmpty {
                        section("Мои каналы и подписки")
                        VStack(spacing: 0) {
                            ForEach(mine) { c in
                                Button { app.push(.chat(c.id)) } label: { channelRow(c) }.buttonStyle(.plain)
                                if c.id != mine.last?.id { Divider().padding(.leading, 76) }
                            }
                        }
                        .glassEffect(.regular, in: .rect(cornerRadius: 24))
                    }
                    let rec = discover.filter { $0.member != true }
                    if !rec.isEmpty {
                        section("Рекомендации")
                        LazyVGrid(columns: [GridItem(.flexible(), spacing: 12), GridItem(.flexible(), spacing: 12)], spacing: 12) {
                            ForEach(rec) { c in
                                Button { app.push(.chat(c.id)) } label: { card(c) }.buttonStyle(.plain)
                            }
                        }
                    }
                }
                .padding(16)
            }
            .navigationTitle("Каналы")
            .refreshable { await load() }
            .sayaDestinations()
            .task { await load() }
            .sheet(isPresented: $create) {
                NavigationStack { ChannelIntroStep { id in create = false; app.openChat(id) } }
            }
        }
    }

    private func section(_ t: String) -> some View { Text(t).font(.title3.bold()) }

    private func channelRow(_ c: ChatItem) -> some View {
        HStack(spacing: 12) {
            ChatAvatar(chat: c, size: 50)
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 4) {
                    Text(c.title).font(.headline).lineLimit(1)
                    if c.verified == true { VerifiedBadge(size: 13) }
                }
                Text(c.last?.text ?? Plural.members(c.membersCount ?? 0, channel: true)).font(.subheadline).foregroundStyle(.secondary).lineLimit(1)
            }
            Spacer()
            if let u = c.unread, u > 0 { UnreadBadge(n: u, muted: c.muted == true) }
        }
        .padding(12)
        .contentShape(Rectangle())
    }

    private func card(_ c: ChatItem) -> some View {
        VStack(spacing: 8) {
            ChatAvatar(chat: c, size: 64)
            HStack(spacing: 3) {
                Text(c.title).font(.subheadline.weight(.semibold)).lineLimit(1)
                if c.verified == true { VerifiedBadge(size: 12) }
            }
            Text(Plural.members(c.membersCount ?? 0, channel: c.isChannel)).font(.caption).foregroundStyle(.secondary)
            Button { Task { await join(c) } } label: {
                Text(c.isChannel ? "Подписаться" : "Вступить").font(.caption.weight(.semibold)).frame(maxWidth: .infinity)
            }
            .buttonStyle(.glassProminent).controlSize(.small)
        }
        .padding(14)
        .frame(maxWidth: .infinity)
        .glassEffect(.regular, in: .rect(cornerRadius: 24))
    }

    private func load() async {
        if let r: ChatsResponse = try? await API.call("/channels/discover") { discover = r.chats }
        await store.load()
    }
    private func join(_ c: ChatItem) async {
        do { let _: ChatItem = try await API.call("/chats/\(c.id)/join", method: "POST"); Toast.show(c.isChannel ? "Вы подписались на «\(c.title)»" : "Вы вступили в «\(c.title)»"); await load() } catch { Toast.error(error) }
    }
}

// MARK: - Глобальный поиск

struct GlobalSearchView: View {
    @Environment(AppModel.self) private var app
    @State private var query = ""
    var body: some View {
        @Bindable var m = app
        NavigationStack(path: $m.searchPath) {
            List {
                if query.trimmingCharacters(in: .whitespaces).count < 2 {
                    Section {
                        Label("Ищите людей по имени и @username, каналы, группы и сообщения.", systemImage: "magnifyingglass").foregroundStyle(.secondary)
                    }
                } else {
                    GlobalSearchResults(query: query)
                }
            }
            .listStyle(.insetGrouped)
            .navigationTitle("Поиск")
            .searchable(text: $query, prompt: "Люди, каналы, сообщения")
            .sayaDestinations()
            .onAppear { if let q = DemoRouter.searchQuery { query = q } }
        }
    }
}

struct GlobalSearchResults: View {
    let query: String
    @Environment(AppModel.self) private var app
    @State private var r: SearchResponse?

    var body: some View {
        Group {
            if let r {
                if !r.users.isEmpty {
                    Section("Люди") {
                        ForEach(r.users) { u in
                            Button { app.push(.user(u.id)) } label: { MemberRow(u: u) }.buttonStyle(.plain).listRowInsets(EdgeInsets())
                        }
                    }
                }
                if !r.chats.isEmpty {
                    Section("Каналы и группы") {
                        ForEach(r.chats) { c in
                            Button { app.push(.chat(c.id)) } label: {
                                HStack(spacing: 12) {
                                    ChatAvatar(chat: c, size: 42)
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(c.title).font(.body.weight(.medium))
                                        Text((c.username.map { "@" + $0 + " · " } ?? "") + Plural.members(c.membersCount ?? 0, channel: c.isChannel)).font(.caption).foregroundStyle(.secondary)
                                    }
                                }
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
                if !r.messages.isEmpty {
                    Section("Сообщения") {
                        ForEach(r.messages, id: \.message.id) { h in
                            Button { app.push(.chat(h.chat.id)) } label: {
                                HStack(spacing: 12) {
                                    Avatar(id: h.chat.id, name: h.chat.title, photo: h.chat.photo, size: 42, saved: h.chat.kind == "saved")
                                    VStack(alignment: .leading, spacing: 2) {
                                        HStack {
                                            Text(h.chat.kind == "saved" ? "Избранное" : h.chat.title).font(.body.weight(.medium)).lineLimit(1)
                                            Spacer()
                                            Text(ChatTime.short(h.message.at)).font(.caption).foregroundStyle(.secondary)
                                        }
                                        Text(h.message.plain).font(.subheadline).foregroundStyle(.secondary).lineLimit(2)
                                    }
                                }
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
                if r.users.isEmpty && r.chats.isEmpty && r.messages.isEmpty {
                    Section { Text("Ничего не найдено").foregroundStyle(.secondary) }
                }
            } else {
                Section { HStack { Spacer(); ProgressView(); Spacer() } }
            }
        }
        .task(id: query) {
            let q = query.trimmingCharacters(in: .whitespaces)
            guard q.count >= 2 else { r = nil; return }
            try? await Task.sleep(for: .milliseconds(300))
            r = try? await API.call("/search?q=\(q.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? "")")
        }
    }
}
