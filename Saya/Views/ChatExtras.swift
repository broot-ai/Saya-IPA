import SwiftUI
import UIKit

// MARK: - Меню сообщения по удержанию: реакции сверху, действия снизу (как в Telegram)

struct MessageMenu: View {
    enum Action { case react(String), reply, copy, forward, pin, edit, delete, save, search, report }

    let message: Message
    let chat: ChatItem?
    var onClose: () -> Void
    var action: (Action) -> Void

    @State private var shown = false
    static let emojis = ["❤️", "👍", "🔥", "😂", "😮", "😢", "🎉", "🙏", "👏", "🤝", "💯", "😍"]

    private var canWrite: Bool { chat?.canWrite ?? true }
    private var canPin: Bool { chat == nil || chat?.isPrivate == true || chat?.isSaved == true || chat?.isAdmin == true }
    private var canEdit: Bool { message.isOut && !message.plain.isEmpty && Date().timeIntervalSince(ChatTime.date(message.at)) < 48 * 3600 && message.id > 0 }
    private var canDelete: Bool { chat?.isChannel != true || chat?.isAdmin == true }

    var body: some View {
        ZStack {
            Rectangle().fill(.ultraThinMaterial).ignoresSafeArea()
                .overlay(Color.black.opacity(0.15).ignoresSafeArea())
                .onTapGesture(perform: onClose)
            VStack(alignment: message.isOut ? .trailing : .leading, spacing: 10) {
                Spacer(minLength: 0)
                if message.id > 0 { reactionsBar }
                MessageBubble(message: message, chat: chat, pos: BubblePos(first: true, last: true), peerRead: Int.max, interactive: false)
                    .scaleEffect(shown ? 1 : 0.94)
                    .shadow(color: .black.opacity(0.2), radius: 18, y: 8)
                actions
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 14)
            .frame(maxWidth: .infinity, alignment: message.isOut ? .trailing : .leading)
        }
        .onAppear { withAnimation(.spring(response: 0.35, dampingFraction: 0.7)) { shown = true } }
    }

    private var reactionsBar: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 4) {
                ForEach(Array(Self.emojis.enumerated()), id: \.offset) { i, e in
                    let mine = message.reactions?.contains { $0.emoji == e && $0.mine } == true
                    Button { action(.react(e)) } label: {
                        Text(e).font(.system(size: 28))
                            .frame(width: 42, height: 42)
                            .background(mine ? Color.sayaAccent.opacity(0.25) : .clear, in: Circle())
                            .scaleEffect(shown ? 1 : 0.2)
                            .animation(.spring(response: 0.4, dampingFraction: 0.55).delay(Double(i) * 0.025), value: shown)
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 8).padding(.vertical, 4)
        }
        .frame(maxWidth: 300)
        .glassEffect(.regular, in: .capsule)
    }

    private var actions: some View {
        VStack(spacing: 0) {
            if canWrite && message.id > 0 { row("Ответить", "arrowshape.turn.up.left", .reply) }
            if !message.plain.isEmpty { row("Копировать", "doc.on.doc", .copy) }
            if message.id > 0 { row("Переслать", "arrowshape.turn.up.right", .forward) }
            if canPin && message.id > 0 { row(message.pinned == true ? "Открепить" : "Закрепить", message.pinned == true ? "pin.slash" : "pin", .pin) }
            if canEdit { row("Изменить", "pencil", .edit) }
            if message.media != nil { row("Сохранить фото", "square.and.arrow.down", .save) }
            row("Поиск в чате", "magnifyingglass", .search)
            if !message.isOut && message.id > 0 && chat?.isSaved != true { row("Пожаловаться", "exclamationmark.bubble", .report) }
            if canDelete { row("Удалить", "trash", .delete, destructive: true) }
        }
        .frame(width: 250)
        .glassEffect(.regular, in: .rect(cornerRadius: 22))
        .scaleEffect(shown ? 1 : 0.6, anchor: message.isOut ? .topTrailing : .topLeading)
        .opacity(shown ? 1 : 0)
    }

    private func row(_ title: String, _ icon: String, _ a: Action, destructive: Bool = false) -> some View {
        Button { Haptic.select(); action(a) } label: {
            HStack {
                Text(title)
                Spacer()
                Image(systemName: icon)
            }
            .foregroundStyle(destructive ? Color.red : .primary)
            .padding(.horizontal, 16).padding(.vertical, 11)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

// MARK: - Просмотр фото

struct PhotoViewer: View {
    let url: URL
    @Environment(\.dismiss) private var dismiss
    @State private var scale: CGFloat = 1
    @State private var last: CGFloat = 1
    @State private var offset: CGSize = .zero
    @State private var drag: CGSize = .zero
    @State private var share = false

    var body: some View {
        ZStack {
            Color.black.opacity(Double(max(CGFloat(0), 1 - abs(drag.height) / CGFloat(400)))).ignoresSafeArea()
            RemoteImage(url: url, contentMode: .fit) { ProgressView().tint(.white) }
                .scaleEffect(scale)
                .offset(x: offset.width + drag.width, y: offset.height + drag.height)
                .gesture(MagnifyGesture().onChanged { v in scale = max(1, min(5, last * v.magnification)) }.onEnded { _ in last = scale; if scale == 1 { withAnimation { offset = .zero } } })
                .simultaneousGesture(DragGesture().onChanged { v in
                    if scale > 1 { offset = CGSize(width: v.translation.width, height: v.translation.height) } else { drag = v.translation }
                }.onEnded { v in
                    if scale == 1 && abs(v.translation.height) > 120 { dismiss() } else { withAnimation(.spring) { drag = .zero } }
                })
                .onTapGesture(count: 2) { withAnimation(.spring) { scale = scale > 1 ? 1 : 2.5; last = scale; offset = .zero } }
        }
        .overlay(alignment: .top) {
            HStack {
                Button { dismiss() } label: { Image(systemName: "xmark").font(.headline).frame(width: 44, height: 44) }
                    .glassEffect(.regular.interactive(), in: .circle)
                Spacer()
                Button {
                    Task { if let img = await ImageCache.shared.load(url) { UIImageWriteToSavedPhotosAlbum(img, nil, nil, nil); Toast.show("Фото сохранено", icon: "photo.fill") } }
                } label: { Image(systemName: "square.and.arrow.down").font(.headline).frame(width: 44, height: 44) }
                    .glassEffect(.regular.interactive(), in: .circle)
                Button { share = true } label: { Image(systemName: "square.and.arrow.up").font(.headline).frame(width: 44, height: 44) }
                    .glassEffect(.regular.interactive(), in: .circle)
            }
            .buttonStyle(.plain)
            .foregroundStyle(.white)
            .padding(.horizontal, 16)
            .opacity(drag == .zero ? 1 : 0)
        }
        .sheet(isPresented: $share) {
            ShareImageSheet(url: url)
        }
        .preferredColorScheme(.dark)
    }
}

struct ShareImageSheet: View {
    let url: URL
    @State private var img: UIImage?
    var body: some View {
        Group {
            if let img { ShareSheet(items: [img]) } else { ProgressView() }
        }
        .task { img = await ImageCache.shared.load(url) }
    }
}

// MARK: - Пересылка

struct ForwardSheet: View {
    let message: Message
    @Environment(\.dismiss) private var dismiss
    @State private var store = ChatsStore.shared
    @State private var picked = Set<Int>()
    @State private var query = ""
    @State private var sending = false

    private var list: [ChatItem] {
        let base = store.items.filter { $0.canWrite }
        let saved = base.filter(\.isSaved)
        let rest = base.filter { !$0.isSaved }
        let all = saved + rest
        return query.isEmpty ? all : all.filter { $0.title.localizedCaseInsensitiveContains(query) }
    }

    var body: some View {
        NavigationStack {
            List(list) { c in
                Button {
                    if picked.contains(c.id) { picked.remove(c.id) } else { picked.insert(c.id) }
                    Haptic.select()
                } label: {
                    HStack(spacing: 12) {
                        ChatAvatar(chat: c, size: 42)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(c.isSaved ? "Избранное" : c.title).font(.body.weight(.medium))
                            if c.isGroup || c.isChannel { Text(Plural.members(c.membersCount ?? 0, channel: c.isChannel)).font(.caption).foregroundStyle(.secondary) }
                        }
                        Spacer()
                        Image(systemName: picked.contains(c.id) ? "checkmark.circle.fill" : "circle")
                            .font(.title3).foregroundStyle(picked.contains(c.id) ? Color.sayaAccent : Color.secondary)
                    }
                }
                .buttonStyle(.plain)
            }
            .listStyle(.plain)
            .searchable(text: $query, prompt: "Кому переслать")
            .navigationTitle("Переслать").navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Отмена") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button(sending ? "…" : "Отправить") { Task { await send() } }
                        .disabled(picked.isEmpty || sending).fontWeight(.semibold)
                }
            }
            .task { if !store.loaded { await store.load() } }
        }
    }

    private func send() async {
        sending = true
        do {
            _ = try await API.call("/messages/\(message.id)/forward", method: "POST", body: ["chat_ids": Array(picked)], as: API.OK.self)
            Toast.show(picked.count == 1 ? "Сообщение переслано" : "Переслано в \(picked.count) чата", icon: "arrowshape.turn.up.right.fill")
            dismiss()
            await store.load()
        } catch { Toast.error(error); sending = false }
    }
}
