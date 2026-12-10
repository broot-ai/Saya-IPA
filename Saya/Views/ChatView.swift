import SwiftUI
import UIKit
import PhotosUI

// MARK: - Переписка

struct ChatView: View {
    let chatId: Int
    var focusMessage: Int? = nil
    @Environment(AppModel.self) private var app
    @State private var model: ChatModel
    @State private var text = ""
    @State private var replyTo: Message?
    @State private var editing: Message?
    @State private var menu: Message?
    @State private var photoItem: PhotosPickerItem?
    @State private var pendingImage: UIImage?
    @State private var viewer: URL?
    @State private var forward: Message?
    @State private var deleteAsk: Message?
    @State private var atBottom = true
    @State private var highlight: Int?
    @State private var searching = false
    @State private var searchText = ""
    @State private var searchHits: [Int] = []
    @FocusState private var focused: Bool

    init(chatId: Int, focusMessage: Int? = nil) {
        self.chatId = chatId
        self.focusMessage = focusMessage
        _model = State(initialValue: ChatModel(chatId: chatId))
    }

    private var chat: ChatItem? { model.chat ?? ChatsStore.shared.items.first { $0.id == chatId } }

    var body: some View {
        ZStack {
            ChatWallpaper().ignoresSafeArea()
            messagesList
            if let m = menu {
                MessageMenu(message: m, chat: chat, onClose: { withAnimation(.spring(response: 0.3, dampingFraction: 0.85)) { menu = nil } }, action: { act($0, m) })
                    .transition(.opacity)
                    .zIndex(5)
            }
        }
        .safeAreaInset(edge: .top, spacing: 0) {
            if let p = chat?.pinnedMessage, menu == nil {
                PinnedBar(pin: p) { jump(to: p.id) } close: {
                    if chat?.isAdmin == true || chat?.isPrivate == true || chat?.isSaved == true {
                        if let m = model.messages.first(where: { $0.id == p.id }) { Task { await model.pin(m, false) } }
                        else { model.chat?.pinnedMessage = nil }
                    } else { model.chat?.pinnedMessage = nil }
                }
            }
        }
        .safeAreaInset(edge: .bottom, spacing: 0) { if menu == nil { bottomBar } }
        .navigationBarTitleDisplayMode(.inline)
        .toolbar { header }
        .toolbar(.hidden, for: .tabBar)
        .task {
            await model.start()
            if let f = focusMessage { jump(to: f) }
            await DemoRouter.chatOpened(self.model) { m in menu = m }
        }
        .onDisappear { model.stop(); ChatsStore.shared.update(chatId) { $0.unread = 0 } }
        .onChange(of: photoItem) { _, item in
            guard let item else { return }
            Task {
                if let d = try? await item.loadTransferable(type: Data.self), let img = UIImage(data: d) { pendingImage = img }
                photoItem = nil
            }
        }
        .sheet(item: Binding(get: { pendingImage.map(PendingImage.init) }, set: { if $0 == nil { pendingImage = nil } })) { p in
            PhotoSendSheet(image: p.image) { caption in
                let r = replyTo
                replyTo = nil
                Task { await model.send(text: caption, replyTo: r, image: p.image) }
            }
        }
        .fullScreenCover(item: Binding(get: { viewer.map(ViewerURL.init) }, set: { viewer = $0?.url })) { v in PhotoViewer(url: v.url) }
        .sheet(item: $forward) { m in ForwardSheet(message: m) }
        .confirmationDialog("Удалить сообщение?", isPresented: Binding(get: { deleteAsk != nil }, set: { if !$0 { deleteAsk = nil } }), titleVisibility: .visible, presenting: deleteAsk) { m in
            if m.isOut || chat?.isPrivate == true || chat?.isAdmin == true, chat?.isSaved != true, chat?.isChannel != true {
                Button(chat?.isPrivate == true ? "Удалить у меня и у собеседника" : "Удалить для всех", role: .destructive) { Task { await model.delete(m, forAll: true) } }
            }
            if chat?.isChannel == true {
                if chat?.isAdmin == true { Button("Удалить из канала", role: .destructive) { Task { await model.delete(m, forAll: true) } } }
            } else {
                Button("Удалить только у меня", role: .destructive) { Task { await model.delete(m, forAll: false) } }
            }
        }
    }

    // MARK: шапка

    @ToolbarContentBuilder private var header: some ToolbarContent {
        ToolbarItem(placement: .principal) {
            Button { openInfo() } label: {
                VStack(spacing: 1) {
                    HStack(spacing: 4) {
                        Text(chat?.isSaved == true ? "Избранное" : (chat?.title ?? " ")).font(.headline).lineLimit(1)
                        if chat?.verified == true || model.peer?.verified == true { VerifiedBadge(size: 13) }
                        if chat?.muted == true { Image(systemName: "speaker.slash.fill").font(.caption2).foregroundStyle(.secondary) }
                    }
                    subtitle.font(.caption).lineLimit(1)
                        .contentTransition(.opacity)
                }
                .padding(.horizontal, 14).padding(.vertical, 4)
            }
            .buttonStyle(.plain)
        }
        ToolbarItem(placement: .topBarTrailing) {
            if let c = chat {
                Button { openInfo() } label: {
                    StoryRing(active: c.isPrivate && StoriesStore.shared.hasStories(c.peer?.id ?? -1), seen: !StoriesStore.shared.unseen(c.peer?.id ?? -1), size: 34) {
                        ChatAvatar(chat: c, size: 34)
                    }
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Профиль")
            }
        }
    }

    @ViewBuilder private var subtitle: some View {
        if !model.typing.isEmpty {
            HStack(spacing: 4) {
                TypingDots()
                Text(chat?.isGroup == true ? "\(model.typing.joined(separator: ", ")) печатает" : "печатает")
            }
            .foregroundStyle(Color.sayaAccent)
        } else if let c = chat {
            if c.isSaved { Text("заметки и пересланное").foregroundStyle(.secondary) }
            else if c.isPrivate, let p = model.peer ?? c.peer {
                Text(p.statusText).foregroundStyle(p.online == true ? Color.sayaAccent : .secondary)
            } else if c.isGroup || c.isChannel {
                Text(Plural.members(c.membersCount ?? 0, channel: c.isChannel)).foregroundStyle(.secondary)
            }
        } else { Text("загрузка…").foregroundStyle(.secondary) }
    }

    private func openInfo() {
        guard let c = chat else { return }
        Haptic.tap()
        if c.isPrivate, let p = c.peer { app.push(.user(p.id)) }
        else if !c.isSaved { app.push(.info(c.id)) }
    }

    // MARK: лента

    private var rows: [Row] { Row.build(model.messages, chat: chat) }

    private var messagesList: some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(spacing: 2) {
                    if model.hasMore && !model.messages.isEmpty {
                        ProgressView().padding(10).onAppear { Task { await model.loadOlder() } }
                    }
                    if model.messages.isEmpty && !model.loading {
                        emptyChat.padding(.top, 120)
                    }
                    ForEach(rows) { row in
                        switch row.kind {
                        case .date(let s):
                            Text(s).font(.footnote.weight(.semibold)).foregroundStyle(.white)
                                .padding(.horizontal, 12).padding(.vertical, 5)
                                .background(.black.opacity(0.22), in: Capsule())
                                .glassEffect(.clear, in: .capsule)
                                .padding(.vertical, 8)
                        case .message(let m, let pos):
                            if m.isService {
                                Text(m.plain).font(.footnote.weight(.medium)).foregroundStyle(.white)
                                    .multilineTextAlignment(.center)
                                    .padding(.horizontal, 12).padding(.vertical, 6)
                                    .background(.black.opacity(0.22), in: Capsule())
                                    .padding(.vertical, 6).padding(.horizontal, 30)
                                    .id(m.id)
                            } else {
                                MessageRow(message: m, chat: chat, pos: pos, peerRead: model.peerRead, highlighted: highlight == m.id || searchHits.first == m.id,
                                           localImage: model.localImages[m.id],
                                           onReply: { withAnimation(.snappy) { replyTo = m; editing = nil }; focused = true },
                                           onMenu: { withAnimation(.spring(response: 0.32, dampingFraction: 0.82)) { menu = m }; Haptic.medium() },
                                           onReact: { e in Task { await model.react(m, e) } },
                                           onOpenPhoto: { viewer = $0 },
                                           onJump: { jump(to: $0) },
                                           onRetry: { Task { await model.retry(m) } })
                                    .id(m.id)
                                    .transition(.asymmetric(insertion: .move(edge: .bottom).combined(with: .opacity), removal: .scale(scale: 0.6).combined(with: .opacity)))
                            }
                        }
                    }
                    Color.clear.frame(height: 6).id("bottom")
                        .onAppear { atBottom = true; model.newCount = 0 }
                        .onDisappear { atBottom = false }
                }
                .padding(.horizontal, 8)
            }
            .defaultScrollAnchor(.bottom)
            .scrollDismissesKeyboard(.interactively)
            .overlay {
                if model.loading { ProgressView().controlSize(.large) }
                else if let e = model.error, model.messages.isEmpty { ErrorView(text: e) { Task { await model.loadInitial() } } }
            }
            .overlay(alignment: .bottomTrailing) {
                if !atBottom {
                    Button {
                        withAnimation(.snappy) { proxy.scrollTo("bottom", anchor: .bottom) }
                        model.newCount = 0
                    } label: {
                        Image(systemName: "chevron.down").font(.headline).frame(width: 44, height: 44)
                            .glassEffect(.regular.interactive(), in: .circle)
                            .overlay(alignment: .top) {
                                if model.newCount > 0 { UnreadBadge(n: model.newCount).offset(y: -12) }
                            }
                    }
                    .buttonStyle(.plain)
                    .padding(.trailing, 12).padding(.bottom, 10)
                    .transition(.scale.combined(with: .opacity))
                }
            }
            .onChange(of: model.scrollTarget) { _, t in
                guard t != nil else { return }
                withAnimation(.snappy) { proxy.scrollTo("bottom", anchor: .bottom) }
                model.scrollTarget = nil
            }
            .onChange(of: model.messages.count) { old, new in
                if new > old && atBottom { withAnimation(.snappy) { proxy.scrollTo("bottom", anchor: .bottom) } }
            }
            .onChange(of: highlight) { _, h in
                if let h { withAnimation(.snappy) { proxy.scrollTo(h, anchor: .center) } }
            }
            .onChange(of: searchHits) { _, h in
                if let f = h.first { withAnimation(.snappy) { proxy.scrollTo(f, anchor: .center) } }
            }
        }
    }

    private var emptyChat: some View {
        VStack(spacing: 10) {
            if chat?.isSaved == true {
                Image(systemName: "bookmark.fill").font(.system(size: 40)).foregroundStyle(.white)
                Text("Избранное").font(.headline).foregroundStyle(.white)
                Text("Сохраняйте здесь заметки, ссылки и пересылайте важные сообщения.").font(.subheadline).foregroundStyle(.white.opacity(0.85)).multilineTextAlignment(.center)
            } else {
                Text("👋").font(.system(size: 54))
                Text("Сообщений пока нет").font(.headline).foregroundStyle(.white)
                Text("Отправьте сообщение или нажмите на приветствие.").font(.subheadline).foregroundStyle(.white.opacity(0.85)).multilineTextAlignment(.center)
                if chat?.canWrite == true {
                    Button("Привет! 👋") { Task { await model.send(text: "Привет! 👋", replyTo: nil) } }
                        .buttonStyle(.glass).padding(.top, 4)
                }
            }
        }
        .padding(24)
        .background(.black.opacity(0.2), in: RoundedRectangle(cornerRadius: 28, style: .continuous))
        .padding(.horizontal, 40)
    }

    private func jump(to id: Int) {
        highlight = id
        Task {
            try? await Task.sleep(for: .seconds(1.4))
            withAnimation { if highlight == id { highlight = nil } }
        }
    }

    // MARK: нижняя панель

    @ViewBuilder private var bottomBar: some View {
        if searching {
            HStack(spacing: 10) {
                Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
                TextField("Поиск в чате", text: $searchText).submitLabel(.search).onSubmit { Task { await search() } }
                if !searchHits.isEmpty {
                    Text("\(searchHits.count)").font(.caption.monospacedDigit()).foregroundStyle(.secondary)
                    Button { let f = searchHits.removeFirst(); searchHits.append(f) } label: { Image(systemName: "chevron.up") }
                }
                Button("Готово") { withAnimation { searching = false; searchHits = []; searchText = "" } }
            }
            .padding(.horizontal, 16).padding(.vertical, 12)
            .glassEffect(.regular, in: .capsule)
            .padding(.horizontal, 10).padding(.bottom, 6)
        } else if let c = chat, !c.canWrite {
            Group {
                if c.member != true {
                    Button { Task { await model.join() } } label: {
                        Text(c.isChannel ? "Подписаться" : "Вступить в группу").fontWeight(.semibold).frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.glassProminent)
                } else {
                    Button { Task { await model.setMuted(c.muted != true) } } label: {
                        Label(c.muted == true ? "Включить звук" : "Выключить звук", systemImage: c.muted == true ? "bell.fill" : "bell.slash.fill")
                            .fontWeight(.semibold).frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.glass)
                }
            }
            .controlSize(.large)
            .padding(.horizontal, 14).padding(.bottom, 8)
        } else {
            Composer(text: $text, replyTo: $replyTo, editing: $editing, photoItem: $photoItem, focused: $focused, isChannel: chat?.isChannel == true) {
                let t = text
                if let e = editing {
                    text = ""; editing = nil
                    Task { await model.edit(e, text: t) }
                } else {
                    let r = replyTo
                    text = ""; replyTo = nil
                    Task { await model.send(text: t, replyTo: r) }
                }
            }
            .onChange(of: text) { _, v in if !v.isEmpty && editing == nil { model.typingPing() } }
        }
    }

    private func search() async {
        struct R: Decodable { struct X: Decodable { let id: Int }; let results: [X] }
        guard let r: R = try? await API.call("/chats/\(chatId)/search?q=\(searchText.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? "")") else { return }
        searchHits = r.results.map(\.id)
        if searchHits.isEmpty { Toast.show("Ничего не найдено", icon: "magnifyingglass") }
    }

    // MARK: действия меню

    private func act(_ a: MessageMenu.Action, _ m: Message) {
        withAnimation(.spring(response: 0.3, dampingFraction: 0.85)) { menu = nil }
        switch a {
        case .react(let e): Task { await model.react(m, e) }
        case .reply: withAnimation(.snappy) { replyTo = m; editing = nil }; focused = true
        case .copy: UIPasteboard.general.string = m.plain; Toast.show("Скопировано", icon: "doc.on.doc.fill")
        case .forward: forward = m
        case .pin: Task { await model.pin(m, m.pinned != true) }
        case .edit: withAnimation(.snappy) { editing = m; replyTo = nil; text = m.plain }; focused = true
        case .delete: deleteAsk = m
        case .save:
            if let u = API.media(m.media?.url) {
                Task { if let img = await ImageCache.shared.load(u) { UIImageWriteToSavedPhotosAlbum(img, nil, nil, nil); Toast.show("Фото сохранено", icon: "photo.fill") } }
            }
        case .search: withAnimation { searching = true }
        case .report:
            Task {
                _ = try? await API.call("/report", method: "POST", body: ["target": "message:\(m.id)", "reason": "spam"], as: API.OK.self)
                Toast.show("Жалоба отправлена", icon: "exclamationmark.bubble.fill")
            }
        }
    }
}

struct PendingImage: Identifiable { let image: UIImage; var id: ObjectIdentifier { ObjectIdentifier(image) } }
struct ViewerURL: Identifiable { let url: URL; var id: String { url.absoluteString } }

// MARK: - Строки ленты: даты и группировка подряд идущих сообщений

struct Row: Identifiable {
    enum Kind { case date(String), message(Message, BubblePos) }
    let id: String
    let kind: Kind

    static func build(_ ms: [Message], chat: ChatItem?) -> [Row] {
        var out: [Row] = []
        for (i, m) in ms.enumerated() {
            let prev = i > 0 ? ms[i - 1] : nil
            let next = i + 1 < ms.count ? ms[i + 1] : nil
            if prev == nil || !ChatTime.sameDay(prev!.at, m.at) {
                out.append(Row(id: "d\(m.id)", kind: .date(ChatTime.day(m.at))))
            }
            func same(_ o: Message?) -> Bool {
                guard let o, !o.isService, !m.isService else { return false }
                return o.sender?.id == m.sender?.id && abs(o.at - m.at) < 5 * 60_000 && ChatTime.sameDay(o.at, m.at)
            }
            let first = !same(prev), last = !same(next)
            out.append(Row(id: "m\(m.id)", kind: .message(m, BubblePos(first: first, last: last))))
        }
        return out
    }
}

struct BubblePos: Hashable { let first: Bool; let last: Bool }

// MARK: - Индикатор «печатает»

struct TypingDots: View {
    var body: some View {
        TimelineView(.animation(minimumInterval: 1 / 15)) { tl in
            let t = tl.date.timeIntervalSinceReferenceDate
            HStack(spacing: 2.5) {
                ForEach(0..<3) { i in
                    Circle().frame(width: 4, height: 4)
                        .opacity(0.35 + 0.65 * max(0, sin(t * 6 - Double(i) * 0.9)))
                }
            }
        }
    }
}

// MARK: - Закреплённое сообщение

struct PinnedBar: View {
    let pin: PinnedRef
    var tap: () -> Void
    var close: () -> Void
    var body: some View {
        HStack(spacing: 10) {
            Capsule().fill(SayaGradient.bubble).frame(width: 3, height: 34)
            VStack(alignment: .leading, spacing: 1) {
                Text("Закреплённое сообщение").font(.caption.weight(.semibold)).foregroundStyle(Color.sayaAccent)
                Text(pin.text).font(.subheadline).lineLimit(1)
            }
            Spacer()
            Button(action: close) { Image(systemName: "xmark").font(.footnote.weight(.semibold)).foregroundStyle(.secondary) }
                .buttonStyle(.plain)
        }
        .padding(.horizontal, 14).padding(.vertical, 8)
        .contentShape(Rectangle())
        .onTapGesture(perform: tap)
        .glassEffect(.regular, in: .rect(cornerRadius: 20))
        .padding(.horizontal, 10).padding(.top, 4)
    }
}

// MARK: - Поле ввода

struct Composer: View {
    @Binding var text: String
    @Binding var replyTo: Message?
    @Binding var editing: Message?
    @Binding var photoItem: PhotosPickerItem?
    var focused: FocusState<Bool>.Binding
    var isChannel: Bool
    var send: () -> Void

    private var canSend: Bool { !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }

    var body: some View {
        VStack(spacing: 6) {
            if let r = replyTo ?? editing {
                HStack(spacing: 10) {
                    Image(systemName: editing != nil ? "pencil" : "arrowshape.turn.up.left.fill").foregroundStyle(Color.sayaAccent)
                    Capsule().fill(Color.sayaAccent).frame(width: 2.5, height: 30)
                    VStack(alignment: .leading, spacing: 1) {
                        Text(editing != nil ? "Редактирование" : "Ответ \(r.sender?.name ?? "")").font(.caption.weight(.semibold)).foregroundStyle(Color.sayaAccent)
                        Text(r.preview).font(.caption).lineLimit(1).foregroundStyle(.secondary)
                    }
                    Spacer()
                    Button {
                        withAnimation(.snappy) { if editing != nil { text = "" }; replyTo = nil; editing = nil }
                    } label: { Image(systemName: "xmark.circle.fill").font(.title3).foregroundStyle(.secondary) }
                        .buttonStyle(.plain)
                }
                .padding(.horizontal, 14).padding(.vertical, 8)
                .glassEffect(.regular, in: .rect(cornerRadius: 18))
                .transition(.move(edge: .bottom).combined(with: .opacity))
            }
            GlassEffectContainer(spacing: 10) {
                HStack(alignment: .bottom, spacing: 8) {
                    if editing == nil {
                        PhotosPicker(selection: $photoItem, matching: .images) {
                            Image(systemName: "paperclip").font(.system(size: 19, weight: .medium)).frame(width: 44, height: 44)
                        }
                        .buttonStyle(.plain)
                        .glassEffect(.regular.interactive(), in: .circle)
                        .accessibilityLabel("Прикрепить фото")
                    }
                    HStack(alignment: .bottom) {
                        TextField(isChannel ? "Публикация" : "Сообщение", text: $text, axis: .vertical)
                            .lineLimit(1...6)
                            .focused(focused)
                            .padding(.vertical, 11)
                            .padding(.leading, 16)
                        Image(systemName: "face.smiling").font(.title3).foregroundStyle(.secondary).padding(.bottom, 10).padding(.trailing, 12)
                            .opacity(canSend ? 0 : 1)
                    }
                    .frame(minHeight: 44)
                    .glassEffect(.regular.interactive(), in: .rect(cornerRadius: 22))
                    if canSend {
                        Button(action: send) {
                            Image(systemName: editing != nil ? "checkmark" : "arrow.up")
                                .font(.system(size: 18, weight: .bold)).foregroundStyle(.white)
                                .frame(width: 44, height: 44)
                                .background(SayaGradient.bubble, in: Circle())
                        }
                        .buttonStyle(.plain)
                        .glassEffect(.regular.interactive(), in: .circle)
                        .transition(.scale.combined(with: .opacity))
                        .accessibilityLabel("Отправить")
                    }
                }
            }
            .animation(.spring(response: 0.3, dampingFraction: 0.75), value: canSend)
        }
        .padding(.horizontal, 10).padding(.bottom, 6).padding(.top, 4)
    }
}

// MARK: - Отправка фото с подписью

struct PhotoSendSheet: View {
    let image: UIImage
    var onSend: (String) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var caption = ""
    var body: some View {
        NavigationStack {
            VStack(spacing: 14) {
                Image(uiImage: image).resizable().scaledToFit()
                    .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
                    .frame(maxHeight: .infinity)
                HStack(spacing: 8) {
                    TextField("Добавить подпись…", text: $caption, axis: .vertical).lineLimit(1...4)
                        .padding(.horizontal, 16).padding(.vertical, 12)
                        .glassEffect(.regular.interactive(), in: .rect(cornerRadius: 22))
                    Button { onSend(caption); dismiss() } label: {
                        Image(systemName: "arrow.up").font(.system(size: 18, weight: .bold)).foregroundStyle(.white)
                            .frame(width: 46, height: 46).background(SayaGradient.bubble, in: Circle())
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding()
            .navigationTitle("Фото").navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Отмена") { dismiss() } } }
        }
    }
}
