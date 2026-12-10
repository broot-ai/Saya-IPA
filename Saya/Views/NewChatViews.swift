import SwiftUI
import UIKit
import PhotosUI

// MARK: - Новое сообщение (как в Telegram): группа, канал, контакты, поиск по @имени

struct NewMessageSheet: View {
    var onOpen: (Int) -> Void
    @Environment(\.dismiss) private var dismiss
    @Environment(AppModel.self) private var app
    @State private var contacts: [UserCard] = []
    @State private var found: [UserCard] = []
    @State private var query = ""
    @State private var path: [Step] = []

    enum Step: Hashable { case group, channel }

    var body: some View {
        NavigationStack(path: $path) {
            List {
                if query.isEmpty {
                    Section {
                        Button { path.append(.group) } label: { SettingsRow(symbol: "person.2.fill", color: .sayaBlue, title: "Создать группу") }
                        Button { path.append(.channel) } label: { SettingsRow(symbol: "megaphone.fill", color: .orange, title: "Создать канал") }
                        Button { dismiss(); app.invite = true } label: { SettingsRow(symbol: "person.crop.circle.badge.plus", color: .green, title: "Пригласить друзей") }
                    }
                    .foregroundStyle(.primary)
                }
                if !found.isEmpty {
                    Section("Глобальный поиск") {
                        ForEach(found) { u in row(u) }
                    }
                }
                Section(contacts.isEmpty ? "" : "Контакты") {
                    ForEach(filtered) { u in row(u) }
                }
            }
            .overlay {
                if contacts.isEmpty && query.isEmpty {
                    Text("Найдите людей по @имени через поиск выше").foregroundStyle(.secondary).padding(.top, 160)
                }
            }
            .searchable(text: $query, placement: .navigationBarDrawer(displayMode: .always), prompt: "Имя или @username")
            .navigationTitle("Новое сообщение")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Отмена") { dismiss() } } }
            .navigationDestination(for: Step.self) { s in
                switch s {
                case .group: GroupPickStep(kind: "group") { id in dismiss(); onOpen(id) }
                case .channel: ChannelIntroStep { id in dismiss(); onOpen(id) }
                }
            }
            .task { if let r: UsersResponse = try? await API.call("/contacts") { contacts = r.contacts } }
            .task(id: query) {
                let q = query.trimmingCharacters(in: .whitespaces)
                guard q.count >= 2 else { found = []; return }
                try? await Task.sleep(for: .milliseconds(300))
                if let r: SearchResponse = try? await API.call("/search?q=\(q.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? "")") {
                    let ids = Set(contacts.map(\.id))
                    found = r.users.filter { !ids.contains($0.id) }
                }
            }
        }
    }

    private var filtered: [UserCard] {
        let q = query.replacingOccurrences(of: "@", with: "")
        return q.isEmpty ? contacts : contacts.filter { $0.name.localizedCaseInsensitiveContains(q) || ($0.username ?? "").localizedCaseInsensitiveContains(q) }
    }

    private func row(_ u: UserCard) -> some View {
        Button { Task { await open(u) } } label: { MemberRow(u: u) }
            .buttonStyle(.plain)
            .listRowInsets(EdgeInsets())
    }

    private func open(_ u: UserCard) async {
        do {
            let c: ChatItem = try await API.call("/chats/private", method: "POST", body: ["user_id": u.id])
            dismiss()
            onOpen(c.id)
        } catch { Toast.error(error) }
    }
}

// MARK: - Выбор участников

struct MemberPicker: View {
    var title: String
    var exclude: Set<Int> = []
    var onDone: ([Int]) async -> Void
    @Environment(\.dismiss) private var dismiss
    var body: some View {
        NavigationStack {
            PeoplePicker(exclude: exclude, actionTitle: "Добавить") { ids in
                await onDone(ids)
                dismiss()
            }
            .navigationTitle(title).navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Отмена") { dismiss() } } }
        }
    }
}

struct PeoplePicker: View {
    var exclude: Set<Int> = []
    var actionTitle: String
    var allowEmpty = false
    var onNext: ([Int]) async -> Void
    @State private var contacts: [UserCard] = []
    @State private var found: [UserCard] = []
    @State private var picked: [UserCard] = []
    @State private var query = ""
    @State private var busy = false

    var body: some View {
        List {
            if !picked.isEmpty {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(picked) { u in
                            Button { withAnimation { picked.removeAll { $0.id == u.id } } } label: {
                                HStack(spacing: 6) {
                                    Avatar(id: u.id, name: u.name, photo: u.photo, size: 26)
                                    Text(u.name.split(separator: " ").first.map(String.init) ?? u.name).font(.subheadline)
                                    Image(systemName: "xmark").font(.caption2.bold())
                                }
                                .padding(.leading, 3).padding(.trailing, 10).padding(.vertical, 3)
                                .background(Color.sayaAccent.opacity(0.15), in: Capsule())
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
                .listRowInsets(EdgeInsets(top: 8, leading: 14, bottom: 8, trailing: 14))
            }
            ForEach(list) { u in
                Button { toggle(u) } label: {
                    HStack {
                        MemberRow(u: u)
                        Image(systemName: picked.contains { $0.id == u.id } ? "checkmark.circle.fill" : "circle")
                            .font(.title3).foregroundStyle(picked.contains { $0.id == u.id } ? Color.sayaAccent : .secondary)
                            .padding(.trailing, 16)
                    }
                }
                .buttonStyle(.plain)
                .listRowInsets(EdgeInsets())
            }
        }
        .listStyle(.plain)
        .searchable(text: $query, prompt: "Кого добавить?")
        .toolbar {
            ToolbarItem(placement: .confirmationAction) {
                Button(busy ? "…" : actionTitle) { Task { busy = true; await onNext(picked.map(\.id)); busy = false } }
                    .disabled((picked.isEmpty && !allowEmpty) || busy).fontWeight(.semibold)
            }
        }
        .task { if let r: UsersResponse = try? await API.call("/contacts") { contacts = r.contacts.filter { !exclude.contains($0.id) } } }
        .task(id: query) {
            let q = query.trimmingCharacters(in: .whitespaces)
            guard q.count >= 2 else { found = []; return }
            try? await Task.sleep(for: .milliseconds(300))
            if let r: SearchResponse = try? await API.call("/search?q=\(q.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? "")") {
                found = r.users.filter { !exclude.contains($0.id) }
            }
        }
    }

    private var list: [UserCard] {
        let q = query.replacingOccurrences(of: "@", with: "")
        let c = q.isEmpty ? contacts : contacts.filter { $0.name.localizedCaseInsensitiveContains(q) || ($0.username ?? "").localizedCaseInsensitiveContains(q) }
        let ids = Set(c.map(\.id))
        return c + found.filter { !ids.contains($0.id) }
    }

    private func toggle(_ u: UserCard) {
        withAnimation(.snappy) {
            if let i = picked.firstIndex(where: { $0.id == u.id }) { picked.remove(at: i) } else { picked.append(u) }
        }
        Haptic.select()
    }
}

// MARK: - Создание группы

struct GroupPickStep: View {
    let kind: String
    var onCreated: (Int) -> Void
    @State private var ids: [Int]?
    var body: some View {
        PeoplePicker(actionTitle: "Далее", allowEmpty: kind == "channel") { picked in ids = picked }
            .navigationTitle(kind == "channel" ? "Подписчики" : "Новая группа")
            .navigationBarTitleDisplayMode(.inline)
            .navigationDestination(isPresented: Binding(get: { ids != nil }, set: { if !$0 { ids = nil } })) {
                GroupFormStep(kind: kind, members: ids ?? [], onCreated: onCreated)
            }
    }
}

struct GroupFormStep: View {
    let kind: String
    let members: [Int]
    var onCreated: (Int) -> Void
    @State private var title = ""
    @State private var about = ""
    @State private var photo: PhotosPickerItem?
    @State private var image: UIImage?
    @State private var publicLink = false
    @State private var username = ""
    @State private var check: UsernameCheck?
    @State private var busy = false
    private var isChannel: Bool { kind == "channel" }

    var body: some View {
        Form {
            Section {
                HStack(spacing: 14) {
                    PhotosPicker(selection: $photo, matching: .images) {
                        ZStack {
                            if let image { Image(uiImage: image).resizable().scaledToFill() }
                            else { Circle().fill(SayaGradient.brand); Image(systemName: "camera.fill").foregroundStyle(.white).font(.title3) }
                        }
                        .frame(width: 64, height: 64).clipShape(Circle())
                    }
                    TextField(isChannel ? "Название канала" : "Название группы", text: $title).font(.title3)
                }
                TextField("Описание (необязательно)", text: $about, axis: .vertical).lineLimit(1...4)
            }
            Section {
                Toggle(isChannel ? "Публичный канал" : "Публичная группа", isOn: $publicLink.animation())
                if publicLink {
                    HStack(spacing: 0) {
                        Text("@").foregroundStyle(.secondary)
                        TextField("ссылка", text: $username).textInputAutocapitalization(.never).autocorrectionDisabled()
                    }
                }
            } footer: {
                if publicLink {
                    Text(check?.ok == false ? (check?.error ?? "") : check?.ok == true ? (check?.text ?? "Свободно") : "По публичной ссылке \(isChannel ? "канал" : "группу") найдут в поиске.")
                        .foregroundStyle(check?.ok == false ? .red : check?.ok == true ? .green : .secondary)
                } else {
                    Text("Вступить можно будет только по ссылке-приглашению.")
                }
            }
            if !members.isEmpty {
                Section { Text(Plural.members(members.count + 1, channel: isChannel)).foregroundStyle(.secondary) }
            }
        }
        .navigationTitle(isChannel ? "Новый канал" : "Новая группа")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .confirmationAction) {
                Button(busy ? "…" : "Создать") { Task { await create() } }
                    .disabled(busy || title.trimmingCharacters(in: .whitespaces).isEmpty || (publicLink && check?.ok != true)).fontWeight(.semibold)
            }
        }
        .onChange(of: photo) { _, p in Task { if let p, let d = try? await p.loadTransferable(type: Data.self) { image = UIImage(data: d) } } }
        .task(id: username) {
            guard publicLink, !username.isEmpty else { check = nil; return }
            try? await Task.sleep(for: .milliseconds(350))
            check = try? await API.call("/username/check?u=\(username)")
        }
    }

    private func create() async {
        busy = true
        do {
            var body: [String: Any] = ["kind": kind, "title": title, "about": about, "members": members]
            if publicLink { body["username"] = username }
            if let image { body["photo"] = try await API.upload(image, maxSide: 640).id }
            let c: ChatItem = try await API.call("/chats", method: "POST", body: body)
            await ChatsStore.shared.load()
            Haptic.success()
            onCreated(c.id)
        } catch { Toast.error(error); busy = false }
    }
}

// MARK: - «Что такое канал?»

struct ChannelIntroStep: View {
    var onCreated: (Int) -> Void
    @State private var go = false
    var body: some View {
        VStack(spacing: 18) {
            Spacer()
            ZStack {
                Circle().fill(SayaGradient.brand).frame(width: 130, height: 130)
                    .shadow(color: Color.sayaBlue.opacity(0.5), radius: 30, y: 10)
                Image(systemName: "megaphone.fill").font(.system(size: 54, weight: .semibold)).foregroundStyle(.white)
            }
            Text("Что такое канал?").font(.title.bold())
            Text("Каналы — это инструмент для публикаций на неограниченную аудиторию. Подписчики видят ваши посты, ставят реакции, а количество просмотров видно под каждой публикацией.")
                .multilineTextAlignment(.center).foregroundStyle(.secondary).padding(.horizontal, 28)
            Spacer()
            Button { go = true } label: { Text("Создать канал").fontWeight(.semibold).frame(maxWidth: .infinity) }
                .buttonStyle(.glassProminent).controlSize(.extraLarge).padding(.horizontal, 24).padding(.bottom, 20)
        }
        .navigationBarTitleDisplayMode(.inline)
        .navigationDestination(isPresented: $go) { GroupFormStep(kind: "channel", members: [], onCreated: onCreated) }
    }
}

// MARK: - Приглашение по ссылке

struct JoinPreviewSheet: View {
    let code: String
    @Environment(\.dismiss) private var dismiss
    @Environment(AppModel.self) private var app
    @State private var c: ChatItem?
    @State private var error: String?
    var body: some View {
        VStack(spacing: 14) {
            if let c {
                ChatAvatar(chat: c, size: 90).padding(.top, 28)
                Text(c.title).font(.title2.bold())
                Text(Plural.members(c.membersCount ?? 0, channel: c.isChannel)).foregroundStyle(.secondary)
                if let a = c.about, !a.isEmpty { Text(a).font(.subheadline).multilineTextAlignment(.center).foregroundStyle(.secondary).padding(.horizontal) }
                Spacer()
                Button { Task { await join(c) } } label: {
                    Text(c.member == true ? "Открыть" : c.isChannel ? "Подписаться на канал" : "Вступить в группу").fontWeight(.semibold).frame(maxWidth: .infinity)
                }
                .buttonStyle(.glassProminent).controlSize(.extraLarge).padding(.horizontal, 20).padding(.bottom, 16)
            } else if let error {
                EmptyState(icon: "link.badge.plus", title: "Ссылка недействительна", text: error)
            } else { ProgressView().padding(60) }
        }
        .task {
            do { c = try await API.call("/join/\(code)") } catch { self.error = error.localizedDescription }
        }
    }
    private func join(_ c: ChatItem) async {
        do {
            if c.member != true { let _: ChatItem = try await API.call("/join/\(code)", method: "POST"); await ChatsStore.shared.load() }
            dismiss()
            app.openChat(c.id)
        } catch { Toast.error(error) }
    }
}
