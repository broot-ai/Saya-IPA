import SwiftUI
import UIKit
import PhotosUI

// MARK: - Ряд историй над списком чатов

struct StoriesHeaderRow: View {
    @Environment(AppModel.self) private var model
    @State private var stories = StoriesStore.shared

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(alignment: .top, spacing: 14) {
                myStory
                ForEach(stories.others) { g in
                    Button { stories.open(userId: g.user.id); Haptic.tap() } label: {
                        VStack(spacing: 5) {
                            StoryRing(active: true, seen: g.allViewed, size: 62) {
                                Avatar(id: g.user.id, name: g.user.name, photo: g.user.photo, size: 62)
                            }
                            Text(g.user.name.split(separator: " ").first.map(String.init) ?? g.user.name)
                                .font(.caption).lineLimit(1).frame(width: 72)
                                .foregroundStyle(g.allViewed ? .secondary : .primary)
                        }
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 14).padding(.vertical, 8)
        }
        .scrollClipDisabled()
    }

    private var myStory: some View {
        let mine = stories.mine
        let has = !(mine?.items.isEmpty ?? true)
        return Button {
            if has, let me = model.me { stories.open(userId: me.id) } else { stories.composer = true }
            Haptic.tap()
        } label: {
            VStack(spacing: 5) {
                ZStack(alignment: .bottomTrailing) {
                    StoryRing(active: has, seen: true, size: 62) {
                        Avatar(id: model.me?.id ?? 0, name: model.me?.name ?? "Я", photo: model.me?.photo, size: 62)
                    }
                    if !has {
                        Image(systemName: "plus").font(.system(size: 12, weight: .heavy)).foregroundStyle(.white)
                            .frame(width: 22, height: 22).background(SayaGradient.bubble, in: Circle())
                            .overlay(Circle().stroke(Color(.systemBackground), lineWidth: 2.5))
                    }
                }
                Text(has ? "Моя история" : "Добавить").font(.caption).lineLimit(1).frame(width: 72)
            }
        }
        .buttonStyle(.plain)
        .contextMenu {
            Button { stories.composer = true } label: { Label("Новая история", systemImage: "plus.circle") }
        }
    }
}

// MARK: - Просмотр историй

struct StoryViewer: View {
    let start: StoryViewerStart
    @Environment(\.dismiss) private var dismiss
    @State private var gi: Int
    @State private var ii = 0
    @State private var progress: CGFloat = 0
    @State private var paused = false
    @State private var reply = ""
    @State private var viewers = false
    @State private var drag: CGFloat = 0
    @State private var deleted = Set<Int>()
    @FocusState private var typing: Bool
    private let duration: Double = 6

    init(start: StoryViewerStart) {
        self.start = start
        _gi = State(initialValue: start.index)
    }

    private var group: StoryGroup { start.groups[gi] }
    private var items: [StoryItem] { group.items.filter { !deleted.contains($0.id) } }
    private var item: StoryItem? { items.indices.contains(ii) ? items[ii] : nil }

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()
            if let item {
                content(item)
                    .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
                    .overlay(alignment: .top) { topBar(item) }
                    .overlay(alignment: .bottom) { bottomBar(item) }
                    .overlay {
                        HStack(spacing: 0) {
                            Color.clear.contentShape(Rectangle()).onTapGesture { prev() }
                            Color.clear.contentShape(Rectangle()).onTapGesture { next() }
                                .frame(maxWidth: .infinity)
                        }
                        .padding(.top, 90).padding(.bottom, 110)
                        .onLongPressGesture(minimumDuration: 0.2, pressing: { p in paused = p }, perform: {})
                    }
                    .id(item.id)
                    .transition(.opacity)
            }
        }
        .offset(y: max(0, drag))
        .scaleEffect(1 - max(0, drag) / 2000)
        .gesture(DragGesture().onChanged { v in if v.translation.height > 0 { drag = v.translation.height } }
            .onEnded { v in if v.translation.height > 140 { dismiss() } else { withAnimation(.spring) { drag = 0 } } })
        .statusBarHidden()
        .preferredColorScheme(.dark)
        .task(id: "\(gi)-\(ii)") { await tick() }
        .sheet(isPresented: $viewers, onDismiss: { paused = false }) {
            if let item { StoryViewersSheet(story: item).presentationDetents([.medium, .large]) }
        }
        .onChange(of: typing) { _, t in paused = t }
    }

    @ViewBuilder private func content(_ s: StoryItem) -> some View {
        GeometryReader { geo in
            ZStack {
                if let u = API.media(s.media) {
                    RemoteImage(url: u) { ZStack { SayaGradient.story(s.bg); ProgressView().tint(.white) } }
                        .frame(width: geo.size.width, height: geo.size.height).clipped()
                    if !s.text.isEmpty {
                        VStack {
                            Spacer()
                            Text(s.text).font(.title3.weight(.semibold)).foregroundStyle(.white).multilineTextAlignment(.center)
                                .padding(.horizontal, 16).padding(.vertical, 10)
                                .background(.black.opacity(0.35), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                                .padding(.bottom, 130).padding(.horizontal, 24)
                        }
                    }
                } else {
                    SayaGradient.story(s.bg)
                    Text(s.text).font(.system(size: 30, weight: .bold, design: .rounded)).foregroundStyle(.white)
                        .multilineTextAlignment(.center).padding(32)
                        .shadow(color: .black.opacity(0.2), radius: 8)
                }
            }
        }
    }

    private func topBar(_ s: StoryItem) -> some View {
        VStack(spacing: 10) {
            HStack(spacing: 4) {
                ForEach(Array(items.enumerated()), id: \.element.id) { i, _ in
                    GeometryReader { g in
                        Capsule().fill(.white.opacity(0.35))
                            .overlay(alignment: .leading) {
                                Capsule().fill(.white).frame(width: g.size.width * (i < ii ? 1 : i == ii ? progress : 0))
                            }
                    }
                    .frame(height: 2.5)
                }
            }
            HStack(spacing: 10) {
                Avatar(id: group.user.id, name: group.user.name, photo: group.user.photo, size: 36)
                VStack(alignment: .leading, spacing: 0) {
                    Text(group.me ? "Моя история" : group.user.name).font(.subheadline.weight(.semibold))
                    Text(ChatTime.ago(s.at) + (s.privacy == "contacts" ? " · контакты" : "")).font(.caption).opacity(0.75)
                }
                Spacer()
                if paused { Image(systemName: "pause.fill").font(.caption) }
                if group.me {
                    Menu {
                        Button(role: .destructive) { Task { await delete(s) } } label: { Label("Удалить историю", systemImage: "trash") }
                    } label: { Image(systemName: "ellipsis").font(.headline).frame(width: 36, height: 36) }
                }
                Button { dismiss() } label: { Image(systemName: "xmark").font(.headline).frame(width: 36, height: 36) }
            }
            .foregroundStyle(.white)
        }
        .padding(.horizontal, 12).padding(.top, 10)
        .background(LinearGradient(colors: [.black.opacity(0.45), .clear], startPoint: .top, endPoint: .bottom).allowsHitTesting(false))
    }

    @ViewBuilder private func bottomBar(_ s: StoryItem) -> some View {
        if group.me {
            Button { paused = true; viewers = true } label: {
                HStack(spacing: 6) {
                    Image(systemName: "eye.fill")
                    Text(s.views.map { "\($0) " + Plural.ru($0, "просмотр", "просмотра", "просмотров") } ?? "Просмотры")
                }
                .font(.subheadline.weight(.semibold)).foregroundStyle(.white)
                .padding(.horizontal, 18).padding(.vertical, 12)
            }
            .glassEffect(.regular.interactive(), in: .capsule)
            .padding(.bottom, 20)
        } else {
            HStack(spacing: 10) {
                TextField("Ответить \(group.user.name.split(separator: " ").first.map(String.init) ?? "")…", text: $reply)
                    .focused($typing)
                    .submitLabel(.send)
                    .onSubmit { Task { await sendReply(s) } }
                    .padding(.horizontal, 16).padding(.vertical, 12)
                    .glassEffect(.regular.interactive(), in: .capsule)
                ForEach(["❤️", "🔥"], id: \.self) { e in
                    Button { Task { await react(s, e) } } label: { Text(e).font(.title2).frame(width: 46, height: 46) }
                        .glassEffect(.regular.interactive(), in: .circle)
                }
            }
            .buttonStyle(.plain)
            .padding(.horizontal, 12).padding(.bottom, 14)
        }
    }

    // MARK: логика

    private func tick() async {
        progress = 0
        guard let s = item else { return }
        if !group.me { StoriesStore.shared.markViewed(s.id); Task { _ = try? await API.call("/stories/\(s.id)/view", method: "POST", as: API.OK.self) } }
        let step = 0.03
        while progress < 1 {
            try? await Task.sleep(for: .seconds(step))
            if Task.isCancelled { return }
            if !paused { progress += CGFloat(step / duration) }
        }
        next()
    }

    private func next() {
        Haptic.select()
        if ii + 1 < items.count { withAnimation(.easeInOut(duration: 0.2)) { ii += 1 } }
        else if gi + 1 < start.groups.count { withAnimation(.easeInOut(duration: 0.3)) { gi += 1; ii = 0 } }
        else { dismiss() }
    }

    private func prev() {
        Haptic.select()
        if ii > 0 { withAnimation(.easeInOut(duration: 0.2)) { ii -= 1 } }
        else if gi > 0 { withAnimation(.easeInOut(duration: 0.3)) { gi -= 1; ii = 0 } }
        else { progress = 0 }
    }

    private func sendReply(_ s: StoryItem) async {
        let t = reply.trimmingCharacters(in: .whitespaces)
        guard !t.isEmpty else { return }
        reply = ""; typing = false
        do {
            _ = try await API.call("/stories/\(s.id)/reply", method: "POST", body: ["text": t], as: API.OK.self)
            Toast.show("Ответ отправлен", icon: "paperplane.fill")
        } catch { Toast.error(error) }
    }

    private func react(_ s: StoryItem, _ e: String) async {
        Haptic.success()
        _ = try? await API.call("/stories/\(s.id)/react", method: "POST", body: ["emoji": e], as: API.OK.self)
        Toast.show("Реакция \(e) отправлена", icon: "heart.fill")
    }

    private func delete(_ s: StoryItem) async {
        do {
            _ = try await API.call("/stories/\(s.id)", method: "DELETE", as: API.OK.self)
            deleted.insert(s.id)
            await StoriesStore.shared.load()
            if items.isEmpty { dismiss() } else { ii = min(ii, items.count - 1) }
            Toast.show("История удалена", icon: "trash.fill")
        } catch { Toast.error(error) }
    }
}

// MARK: - Кто посмотрел

struct StoryViewersSheet: View {
    let story: StoryItem
    @State private var list: [UserCard] = []
    @State private var loaded = false
    var body: some View {
        NavigationStack {
            List(list) { u in
                HStack(spacing: 12) {
                    Avatar(id: u.id, name: u.name, photo: u.photo, size: 42)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(u.name).font(.body.weight(.medium))
                        if let t = u.viewedAt { Text(ChatTime.ago(t)).font(.caption).foregroundStyle(.secondary) }
                    }
                    Spacer()
                    if let r = u.reaction { Text(r).font(.title3) }
                }
            }
            .listStyle(.plain)
            .overlay { if loaded && list.isEmpty { EmptyState(icon: "eye.slash", title: "Пока никто не посмотрел") } }
            .navigationTitle("\(list.count) " + Plural.ru(list.count, "просмотр", "просмотра", "просмотров"))
            .navigationBarTitleDisplayMode(.inline)
            .task {
                if let r: ViewersResponse = try? await API.call("/stories/\(story.id)/viewers") { list = r.viewers }
                loaded = true
            }
        }
    }
}

// MARK: - Новая история

struct StoryComposer: View {
    @Environment(\.dismiss) private var dismiss
    @State private var item: PhotosPickerItem?
    @State private var image: UIImage?
    @State private var text = ""
    @State private var bg = 0
    @State private var privacy = "all"
    @State private var sending = false
    @FocusState private var focused: Bool

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()
            ZStack {
                if let image {
                    Image(uiImage: image).resizable().scaledToFill()
                } else {
                    SayaGradient.story(bg)
                }
                if image == nil {
                    TextField("Напишите что-нибудь…", text: $text, axis: .vertical)
                        .font(.system(size: 30, weight: .bold, design: .rounded))
                        .multilineTextAlignment(.center)
                        .foregroundStyle(.white)
                        .tint(.white)
                        .focused($focused)
                        .padding(32)
                } else {
                    VStack {
                        Spacer()
                        TextField("Подпись", text: $text, axis: .vertical)
                            .font(.title3.weight(.semibold)).multilineTextAlignment(.center).foregroundStyle(.white)
                            .padding(12).background(.black.opacity(0.35), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                            .focused($focused)
                            .padding(.horizontal, 28).padding(.bottom, 150)
                    }
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
            .ignoresSafeArea(.keyboard)
            VStack {
                HStack {
                    Button { dismiss() } label: { Image(systemName: "xmark").font(.headline).frame(width: 44, height: 44) }
                        .glassEffect(.regular.interactive(), in: .circle)
                    Spacer()
                    Menu {
                        Picker("Кто увидит", selection: $privacy) {
                            Label("Все", systemImage: "globe").tag("all")
                            Label("Только контакты", systemImage: "person.2.fill").tag("contacts")
                        }
                    } label: {
                        Label(privacy == "all" ? "Все" : "Контакты", systemImage: privacy == "all" ? "globe" : "person.2.fill")
                            .font(.subheadline.weight(.semibold)).padding(.horizontal, 14).frame(height: 44)
                    }
                    .glassEffect(.regular.interactive(), in: .capsule)
                }
                .foregroundStyle(.white)
                .padding(.horizontal, 14)
                Spacer()
                if image == nil {
                    HStack(spacing: 10) {
                        ForEach(SayaGradient.stories.indices, id: \.self) { i in
                            Button { withAnimation { bg = i }; Haptic.select() } label: {
                                Circle().fill(SayaGradient.story(i)).frame(width: 30, height: 30)
                                    .overlay(Circle().stroke(.white, lineWidth: bg == i ? 3 : 0))
                            }
                        }
                    }
                    .padding(10).glassEffect(.regular, in: .capsule)
                }
                HStack(spacing: 12) {
                    PhotosPicker(selection: $item, matching: .images) {
                        Label(image == nil ? "Фото" : "Другое фото", systemImage: "photo.on.rectangle")
                            .font(.headline).padding(.horizontal, 18).frame(height: 52)
                    }
                    .glassEffect(.regular.interactive(), in: .capsule)
                    if image != nil {
                        Button { withAnimation { image = nil } } label: { Image(systemName: "textformat").font(.headline).frame(width: 52, height: 52) }
                            .glassEffect(.regular.interactive(), in: .circle)
                    }
                    Spacer()
                    Button { Task { await publish() } } label: {
                        HStack(spacing: 6) {
                            if sending { ProgressView().tint(.white) }
                            Text("Опубликовать").font(.headline)
                        }
                        .foregroundStyle(.white).padding(.horizontal, 20).frame(height: 52)
                        .background(SayaGradient.bubble, in: Capsule())
                    }
                    .disabled(sending || (image == nil && text.trimmingCharacters(in: .whitespaces).isEmpty))
                }
                .foregroundStyle(.white)
                .buttonStyle(.plain)
                .padding(.horizontal, 14).padding(.bottom, 10)
            }
        }
        .preferredColorScheme(.dark)
        .onChange(of: item) { _, i in
            guard let i else { return }
            Task {
                if let d = try? await i.loadTransferable(type: Data.self), let img = UIImage(data: d) { withAnimation { image = img } }
            }
        }
        .onAppear { if image == nil { focused = true } }
    }

    private func publish() async {
        sending = true
        do {
            var body: [String: Any] = ["text": text.trimmingCharacters(in: .whitespacesAndNewlines), "bg": bg, "privacy": privacy]
            if let image { body["media_id"] = try await API.upload(image, maxSide: 1600).id }
            struct R: Decodable { let id: Int }
            let _: R = try await API.call("/stories", method: "POST", body: body)
            await StoriesStore.shared.load()
            Toast.show("История опубликована", icon: "sparkles")
            dismiss()
        } catch { Toast.error(error); sending = false }
    }
}
