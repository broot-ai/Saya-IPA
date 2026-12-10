import SwiftUI

// MARK: - Список чатов (как в Telegram)

struct ChatsListView: View {
    @Environment(AppModel.self) private var model
    @State private var store = ChatsStore.shared
    @State private var stories = StoriesStore.shared
    @State private var query = ""
    @State private var filter: Filter = .all
    @State private var editing = false
    @State private var selection = Set<Int>()
    @State private var showArchive = false

    enum Filter: String, CaseIterable, Identifiable {
        case all = "Все", unread = "Непрочитанные", personal = "Личные", groups = "Группы", channels = "Каналы"
        var id: String { rawValue }
    }

    private var list: [ChatItem] {
        let base = showArchive ? store.archived : store.active
        let f: [ChatItem]
        switch filter {
        case .all: f = base
        case .unread: f = base.filter { ($0.unread ?? 0) > 0 || $0.marked == true }
        case .personal: f = base.filter { $0.isPrivate || $0.isSaved }
        case .groups: f = base.filter(\.isGroup)
        case .channels: f = base.filter(\.isChannel)
        }
        let q = query.trimmingCharacters(in: .whitespaces)
        if q.isEmpty { return f }
        return store.items.filter { $0.title.localizedCaseInsensitiveContains(q) || ($0.username ?? "").localizedCaseInsensitiveContains(q) }
    }

    var body: some View {
        @Bindable var m = model
        NavigationStack(path: $m.chatsPath) {
            List(selection: $selection) {
                if query.isEmpty && !editing && !showArchive {
                    StoriesHeaderRow()
                        .listRowInsets(EdgeInsets())
                        .listRowSeparator(.hidden)
                        .listRowBackground(Color.clear)
                        .selectionDisabled()
                    filters
                        .listRowInsets(EdgeInsets(top: 2, leading: 0, bottom: 6, trailing: 0))
                        .listRowSeparator(.hidden)
                        .listRowBackground(Color.clear)
                        .selectionDisabled()
                    if !store.archived.isEmpty && filter == .all {
                        Button { withAnimation(.snappy) { showArchive = true } } label: { archiveRow }
                            .buttonStyle(.plain)
                            .listRowInsets(EdgeInsets(top: 6, leading: 14, bottom: 6, trailing: 14))
                            .selectionDisabled()
                    }
                }
                ForEach(list) { c in
                    ChatListRow(chat: c, editing: editing) { m.chatsPath.append(.chat(c.id)) }
                        .listRowInsets(EdgeInsets(top: 6, leading: 14, bottom: 6, trailing: 14))
                        .tag(c.id)
                }
                if !query.isEmpty {
                    GlobalSearchResults(query: query)
                }
            }
            .listStyle(.plain)
            .environment(\.editMode, .constant(editing ? .active : .inactive))
            .overlay {
                if let e = store.error, store.items.isEmpty {
                    ErrorView(text: e) { Task { await store.load() } }
                } else if !store.loaded {
                    ProgressView()
                } else if list.isEmpty && query.isEmpty {
                    EmptyState(icon: filter == .all ? "bubble.left.and.bubble.right.fill" : "tray",
                               title: filter == .all ? "Здесь будут ваши чаты" : "Пусто",
                               text: filter == .all ? "Напишите другу, создайте группу или канал." : "В этой папке пока нет чатов.",
                               action: filter == .all ? "Новое сообщение" : nil,
                               onAction: filter == .all ? { model.newMessage = true } : nil)
                        .padding(.top, 220)
                }
            }
            .navigationTitle(showArchive ? "Архив" : "Чаты")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { toolbar }
            .toolbar(editing ? .hidden : .automatic, for: .tabBar)
            .safeAreaInset(edge: .bottom) { if editing { editBar } }
            .searchable(text: $query, placement: .navigationBarDrawer(displayMode: .automatic), prompt: "Поиск")
            .refreshable { async let a: () = store.load(); async let b: () = stories.load(); _ = await (a, b) }
            .sayaDestinations()
            .task {
                if !store.loaded { await store.load() }
                await stories.load()
            }
            .fullScreenCover(item: $stories.viewer) { StoryViewer(start: $0) }
            .fullScreenCover(isPresented: $stories.composer) { StoryComposer() }
        }
    }

    @ToolbarContentBuilder private var toolbar: some ToolbarContent {
        ToolbarItem(placement: .topBarLeading) {
            if showArchive {
                Button { withAnimation(.snappy) { showArchive = false } } label: { Image(systemName: "chevron.left") }
            } else {
                Button(editing ? "Готово" : "Изм.") {
                    withAnimation(.snappy) { editing.toggle(); selection = [] }
                    Haptic.select()
                }
                .fontWeight(editing ? .semibold : .regular)
            }
        }
        ToolbarItem(placement: .principal) {
            HStack(spacing: 6) {
                if store.loaded == false || store.error != nil {
                    ProgressView().controlSize(.small)
                    Text("Соединение…").font(.headline)
                } else {
                    Text(showArchive ? "Архив" : "Чаты").font(.headline)
                }
            }
        }
        if !editing && !showArchive {
            ToolbarItem(placement: .topBarTrailing) {
                Button { stories.composer = true } label: { Image(systemName: "camera") }
                    .accessibilityLabel("Новая история")
            }
            ToolbarItem(placement: .topBarTrailing) {
                Button { model.newMessage = true } label: { Image(systemName: "square.and.pencil") }
                    .accessibilityLabel("Новое сообщение")
            }
        }
    }

    private var filters: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(Filter.allCases) { f in
                    let n = count(f)
                    Button {
                        withAnimation(.snappy) { filter = f }
                        Haptic.select()
                    } label: {
                        HStack(spacing: 6) {
                            Text(f.rawValue).font(.subheadline.weight(.semibold))
                            if n > 0 { Text("\(n)").font(.caption2.bold()).padding(.horizontal, 6).padding(.vertical, 2).background(filter == f ? Color.white.opacity(0.25) : Color.sayaAccent.opacity(0.15), in: Capsule()) }
                        }
                        .foregroundStyle(filter == f ? Color.white : Color.primary)
                        .padding(.horizontal, 14).padding(.vertical, 8)
                        .background {
                            if filter == f { Capsule().fill(SayaGradient.bubble) }
                        }
                        .glassEffect(filter == f ? .clear : .regular.interactive(), in: .capsule)
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 14)
        }
    }

    private func count(_ f: Filter) -> Int {
        let b = store.active
        switch f {
        case .all: return 0
        case .unread: return b.filter { ($0.unread ?? 0) > 0 || $0.marked == true }.count
        case .personal: return b.filter { ($0.isPrivate || $0.isSaved) && ($0.unread ?? 0) > 0 }.count
        case .groups: return b.filter { $0.isGroup && ($0.unread ?? 0) > 0 }.count
        case .channels: return b.filter { $0.isChannel && ($0.unread ?? 0) > 0 }.count
        }
    }

    private var archiveRow: some View {
        HStack(spacing: 12) {
            Image(systemName: "archivebox.fill")
                .font(.title3).foregroundStyle(.white)
                .frame(width: 58, height: 58)
                .background(Color(hex: 0x8E8E93).gradient, in: Circle())
            VStack(alignment: .leading, spacing: 3) {
                Text("Архив").font(.headline)
                Text(store.archived.map(\.title).prefix(3).joined(separator: ", "))
                    .font(.subheadline).foregroundStyle(.secondary).lineLimit(1)
            }
            Spacer()
            let n = store.archived.reduce(0) { $0 + ($1.unread ?? 0) }
            if n > 0 { UnreadBadge(n: n, muted: true) }
        }
        .contentShape(Rectangle())
    }

    private var editBar: some View {
        let sel = store.items.filter { selection.contains($0.id) }
        return HStack(spacing: 10) {
            Button(sel.isEmpty ? "Прочитать все" : "Прочитать") {
                Task {
                    if sel.isEmpty { await store.readAll() } else { for c in sel { await store.toggleRead(c) } }
                    done()
                }
            }
            Button("В архив") { Task { for c in sel { await store.setting(c, "archived", true) }; done() } }
                .disabled(sel.isEmpty)
            Spacer()
            Button("Удалить", role: .destructive) { Task { for c in sel { await store.delete(c) }; done() } }
                .disabled(sel.isEmpty)
        }
        .buttonStyle(.glass)
        .padding(.horizontal, 16).padding(.vertical, 8)
    }

    private func done() { withAnimation(.snappy) { editing = false; selection = [] }; Haptic.success() }
}

// MARK: - Строка чата

struct ChatListRow: View {
    @State private var store = ChatsStore.shared
    @State private var confirm = false
    let chat: ChatItem
    var editing = false
    var open: () -> Void

    private var unreadish: Bool { (chat.unread ?? 0) > 0 || chat.marked == true }

    var body: some View {
        Button { if !editing { open() } } label: { ChatRow(chat: chat) }
            .buttonStyle(.plain)
            .listRowBackground(chat.pinned == true ? Color.sayaAccent.opacity(0.06) : Color.clear)
            .swipeActions(edge: .trailing, allowsFullSwipe: false) {
                Button { confirm = true } label: { Label("Удалить", systemImage: "trash.fill") }.tint(.red)
                Button { Task { await store.setting(chat, "archived", chat.archived != true) } } label: {
                    Label(chat.archived == true ? "Вернуть" : "В архив", systemImage: "archivebox.fill")
                }.tint(Color(hex: 0x8E8E93))
                Button { Task { await store.setting(chat, "muted", chat.muted != true) } } label: {
                    Label(chat.muted == true ? "Звук" : "Без звука", systemImage: chat.muted == true ? "bell.fill" : "bell.slash.fill")
                }.tint(.orange)
            }
            .swipeActions(edge: .leading, allowsFullSwipe: true) {
                Button { Task { await store.toggleRead(chat) } } label: {
                    Label(unreadish ? "Прочитано" : "Непрочит.", systemImage: unreadish ? "envelope.open.fill" : "envelope.badge.fill")
                }.tint(Color.sayaBlue)
                if chat.archived != true {
                    Button { Task { await store.setting(chat, "pinned", chat.pinned != true) } } label: {
                        Label(chat.pinned == true ? "Открепить" : "Закрепить", systemImage: chat.pinned == true ? "pin.slash.fill" : "pin.fill")
                    }.tint(.green)
                }
            }
            .contextMenu {
                Button { Task { await store.toggleRead(chat) } } label: { Label(unreadish ? "Пометить как прочитанное" : "Пометить как новое", systemImage: unreadish ? "envelope.open" : "envelope.badge") }
                if chat.archived != true {
                    Button { Task { await store.setting(chat, "pinned", chat.pinned != true) } } label: { Label(chat.pinned == true ? "Открепить" : "Закрепить", systemImage: chat.pinned == true ? "pin.slash" : "pin") }
                }
                Button { Task { await store.setting(chat, "muted", chat.muted != true) } } label: { Label(chat.muted == true ? "Включить звук" : "Выключить звук", systemImage: chat.muted == true ? "bell" : "bell.slash") }
                Button { Task { await store.setting(chat, "archived", chat.archived != true) } } label: { Label(chat.archived == true ? "Вернуть из архива" : "В архив", systemImage: "archivebox") }
                Divider()
                Button(role: .destructive) { confirm = true } label: { Label(chat.isChannel ? "Покинуть канал" : chat.isGroup ? "Покинуть группу" : "Удалить чат", systemImage: "trash") }
            } preview: {
                ChatPeek(chat: chat)
            }
            .confirmationDialog(chat.isPrivate ? "Удалить чат с \(chat.title)?" : "Удалить «\(chat.title)»?", isPresented: $confirm, titleVisibility: .visible) {
                if chat.isPrivate {
                    Button("Удалить только у меня", role: .destructive) { Task { await store.delete(chat) } }
                    Button("Удалить у меня и у \(chat.title.split(separator: " ").first.map(String.init) ?? "собеседника")", role: .destructive) { Task { await store.delete(chat, forAll: true) } }
                } else {
                    Button(chat.isChannel ? "Покинуть канал" : chat.isGroup ? "Покинуть группу" : "Удалить", role: .destructive) { Task { await store.delete(chat) } }
                }
            }
    }
}

struct ChatRow: View {
    let chat: ChatItem
    @State private var stories = StoriesStore.shared

    var body: some View {
        HStack(spacing: 12) {
            ZStack(alignment: .bottomTrailing) {
                let uid = chat.peer?.id ?? -1
                StoryRing(active: chat.isPrivate && stories.hasStories(uid), seen: !stories.unseen(uid), size: 56) {
                    ChatAvatar(chat: chat, size: 56)
                }
                .onTapGesture { if chat.isPrivate && stories.hasStories(uid) { stories.open(userId: uid) } }
                .allowsHitTesting(chat.isPrivate && stories.hasStories(uid))
                if chat.peer?.online == true { OnlineDot(size: 15).offset(x: -2, y: -2) }
            }
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 4) {
                    if chat.isGroup { Image(systemName: "person.2.fill").font(.caption2).foregroundStyle(.secondary) }
                    if chat.isChannel { Image(systemName: "megaphone.fill").font(.caption2).foregroundStyle(.secondary) }
                    Text(chat.isSaved ? "Избранное" : chat.title).font(.headline).lineLimit(1)
                    if chat.verified == true || chat.peer?.verified == true { VerifiedBadge(size: 14) }
                    if chat.muted == true { Image(systemName: "speaker.slash.fill").font(.caption2).foregroundStyle(.tertiary) }
                    Spacer(minLength: 4)
                    if let l = chat.last, l.out, !chat.isSaved, !chat.isChannel {
                        Image(systemName: l.read == true ? "checkmark.circle.fill" : "checkmark")
                            .font(.caption2.weight(.bold))
                            .foregroundStyle(Color.sayaAccent)
                    }
                    if let at = chat.last?.at ?? chat.at { Text(ChatTime.short(at)).font(.caption).foregroundStyle(.secondary) }
                }
                HStack(alignment: .top, spacing: 6) {
                    lastText
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .lineLimit(2)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    if let u = chat.unread, u > 0 {
                        UnreadBadge(n: u, muted: chat.muted == true)
                    } else if chat.marked == true {
                        Circle().fill(SayaGradient.bubble).frame(width: 20, height: 20)
                    } else if chat.pinned == true {
                        Image(systemName: "pin.fill").font(.caption).foregroundStyle(.tertiary).rotationEffect(.degrees(45))
                    }
                }
            }
        }
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }

    private var lastText: Text {
        guard let l = chat.last else { return Text(chat.isChannel ? "Канал создан" : "Нет сообщений") }
        var t = Text("")
        if let w = l.who, !w.isEmpty { t = Text(w + "\n").foregroundStyle(.primary) }
        else if l.out && !chat.isSaved && !chat.isChannel { t = Text("Вы: ").foregroundStyle(.primary) }
        return t + Text(l.text)
    }
}

/// Превью переписки по удержанию
struct ChatPeek: View {
    let chat: ChatItem
    @State private var msgs: [Message] = []
    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 10) {
                ChatAvatar(chat: chat, size: 36)
                Text(chat.title).font(.headline)
                Spacer()
            }
            .padding(12)
            .background(.bar)
            ZStack {
                ChatWallpaper()
                VStack(spacing: 4) {
                    Spacer(minLength: 0)
                    ForEach(msgs.suffix(8)) { m in
                        HStack {
                            if m.isOut { Spacer(minLength: 50) }
                            Text(m.isService ? m.plain : m.preview)
                                .font(.subheadline)
                                .foregroundStyle(m.isOut ? .white : .primary)
                                .padding(.horizontal, 12).padding(.vertical, 7)
                                .background(m.isOut ? AnyShapeStyle(SayaGradient.bubble) : AnyShapeStyle(Color.bubbleIn), in: RoundedRectangle(cornerRadius: 17, style: .continuous))
                            if !m.isOut { Spacer(minLength: 50) }
                        }
                    }
                }
                .padding(10)
            }
        }
        .frame(width: 340, height: 420)
        .task {
            if let r: MessagesResponse = try? await API.call("/chats/\(chat.id)/messages?limit=12") { msgs = r.messages }
        }
    }
}
