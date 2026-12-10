import SwiftUI
import UIKit
import PhotosUI

// MARK: - Настройки

struct SettingsView: View {
    @Environment(AppModel.self) private var app
    @State private var stories = StoriesStore.shared
    @State private var confirmLogout = false
    @State private var confirmDelete = false

    var body: some View {
        @Bindable var m = app
        NavigationStack(path: $m.settingsPath) {
            List {
                Section {
                    Button { app.push(.editProfile) } label: { header }
                        .buttonStyle(.plain)
                        .listRowBackground(Color.clear)
                        .listRowInsets(EdgeInsets())
                }
                Section {
                    Button { stories.composer = true } label: { SettingsRow(symbol: "camera.circle.fill", color: .pink, title: "Новая история") }
                    Button { Task { await openSaved() } } label: { SettingsRow(symbol: "bookmark.fill", color: .sayaBlue, title: "Избранное") }
                    NavigationLink(value: Route.username) { SettingsRow(symbol: "at", color: .teal, title: "Имя пользователя", value: app.me?.username.map { "@" + $0 } ?? "не задано") }
                }
                Section {
                    NavigationLink(value: Route.collectibles) { SettingsRow(symbol: "sparkles", color: .indigo, title: "Коллекционные имена") }
                    NavigationLink(value: Route.coins) {
                        HStack(spacing: 14) {
                            SettingsIcon(symbol: "circle.hexagongrid.fill", color: .orange)
                            Text("Монеты Saya")
                            Spacer()
                            CoinAmount(n: app.me?.coins ?? 0, font: .subheadline).foregroundStyle(.secondary)
                        }
                    }
                }
                Section {
                    NavigationLink(value: Route.notifications) { SettingsRow(symbol: "bell.badge.fill", color: .red, title: "Уведомления и звуки") }
                    NavigationLink(value: Route.privacy) { SettingsRow(symbol: "lock.fill", color: .gray, title: "Конфиденциальность") }
                    NavigationLink(value: Route.appearance) { SettingsRow(symbol: "paintbrush.fill", color: .sayaBlue, title: "Оформление") }
                    NavigationLink(value: Route.dataStorage) { SettingsRow(symbol: "internaldrive.fill", color: .green, title: "Данные и память") }
                    NavigationLink(value: Route.sessions) { SettingsRow(symbol: "iphone", color: .orange, title: "Устройства") }
                }
                Section {
                    Button { app.invite = true } label: { SettingsRow(symbol: "person.crop.circle.badge.plus", color: .green, title: "Пригласить друзей") }
                    Button { app.qr = true } label: { SettingsRow(symbol: "qrcode", color: .purple, title: "Мой QR-код") }
                    NavigationLink(value: Route.about) { SettingsRow(symbol: "info.circle.fill", color: .sayaBlue, title: "О Saya") }
                }
                if app.me?.owner == true {
                    Section {
                        NavigationLink(value: Route.admin) { SettingsRow(symbol: "crown.fill", color: .yellow, title: "Панель владельца") }
                    }
                }
                Section {
                    Button(role: .destructive) { confirmLogout = true } label: { Text("Выйти").frame(maxWidth: .infinity) }
                    Button(role: .destructive) { confirmDelete = true } label: { Text("Удалить аккаунт").frame(maxWidth: .infinity) }
                        .font(.footnote)
                }
            }
            .foregroundStyle(.primary)
            .navigationTitle("Настройки")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) { Button("Изм.") { app.push(.editProfile) } }
            }
            .sayaDestinations()
            .refreshable { await app.loadMe() }
            .task { await app.loadMe() }
            .fullScreenCover(isPresented: $stories.composer) { StoryComposer() }
            .confirmationDialog("Выйти из Saya?", isPresented: $confirmLogout, titleVisibility: .visible) {
                Button("Выйти", role: .destructive) { Task { await app.signOut() } }
            } message: { Text("Чаты сохранятся на сервере — войдите снова через Telegram.") }
            .confirmationDialog("Удалить аккаунт навсегда?", isPresented: $confirmDelete, titleVisibility: .visible) {
                Button("Удалить аккаунт", role: .destructive) { Task { _ = try? await API.call("/me", method: "DELETE", as: API.OK.self); app.signOutLocal() } }
            } message: { Text("Профиль, имя пользователя и истории будут удалены. Это действие нельзя отменить.") }
        }
    }

    private var header: some View {
        VStack(spacing: 8) {
            StoryRing(active: !(stories.mine?.items.isEmpty ?? true), seen: true, size: 96) {
                Avatar(id: app.me?.id ?? 0, name: app.me?.name ?? "", photo: app.me?.photo, size: 96)
            }
            HStack(spacing: 6) {
                Text(app.me?.name ?? " ").font(.title2.bold())
                if app.me?.verified == true { VerifiedBadge(size: 19) }
            }
            Text([app.me?.username.map { "@" + $0 }, (app.me?.bio).flatMap { $0.isEmpty ? nil : $0 }].compactMap { $0 }.joined(separator: " · "))
                .font(.subheadline).foregroundStyle(.secondary).multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 10)
    }

    private func openSaved() async {
        if let c: ChatItem = try? await API.call("/chats/saved", method: "POST") { app.push(.chat(c.id)) }
    }
}

// MARK: - Мой профиль

struct EditProfileView: View {
    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss
    @State private var name = ""
    @State private var bio = ""
    @State private var photo: PhotosPickerItem?
    @State private var newPhoto: UIImage?
    @State private var saving = false

    var body: some View {
        Form {
            Section {
                VStack(spacing: 10) {
                    PhotosPicker(selection: $photo, matching: .images) {
                        ZStack(alignment: .bottomTrailing) {
                            if let newPhoto { Image(uiImage: newPhoto).resizable().scaledToFill().frame(width: 110, height: 110).clipShape(Circle()) }
                            else { Avatar(id: app.me?.id ?? 0, name: app.me?.name ?? "", photo: app.me?.photo, size: 110) }
                            Image(systemName: "camera.fill").foregroundStyle(.white).frame(width: 34, height: 34).background(SayaGradient.bubble, in: Circle())
                                .overlay(Circle().stroke(Color(.systemGroupedBackground), lineWidth: 3))
                        }
                    }
                    .buttonStyle(.plain)
                    Text("Выбрать фотографию").font(.subheadline).foregroundStyle(Color.sayaAccent)
                    if app.me?.photo != nil {
                        Button("Удалить фото", role: .destructive) { Task { await removePhoto() } }.font(.footnote)
                    }
                }
                .frame(maxWidth: .infinity)
                .listRowBackground(Color.clear)
            }
            Section {
                TextField("Имя", text: $name)
            } footer: { Text("Это имя видят все в Saya.") }
            Section {
                TextField("О себе", text: $bio, axis: .vertical).lineLimit(2...4)
                    .onChange(of: bio) { _, v in if v.count > 140 { bio = String(v.prefix(140)) } }
            } header: { Text("О себе") } footer: { Text("\(140 - bio.count) · Например: дизайнер из Казани, люблю закаты.") }
            Section {
                NavigationLink(value: Route.username) { HStack { Text("Имя пользователя"); Spacer(); Text(app.me?.username.map { "@" + $0 } ?? "не задано").foregroundStyle(.secondary) } }
            }
        }
        .navigationTitle("Мой профиль").navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .confirmationAction) {
                Button(saving ? "…" : "Готово") { Task { await save() } }.fontWeight(.semibold)
                    .disabled(saving || name.trimmingCharacters(in: .whitespaces).isEmpty)
            }
        }
        .onAppear { name = app.me?.name ?? ""; bio = app.me?.bio ?? "" }
        .onChange(of: photo) { _, p in Task { if let p, let d = try? await p.loadTransferable(type: Data.self) { newPhoto = UIImage(data: d) } } }
    }

    private func save() async {
        saving = true
        do {
            var body: [String: Any] = ["name": name, "bio": bio]
            if let newPhoto { body["photo"] = try await API.upload(newPhoto, maxSide: 800).id }
            let me: Me = try await API.call("/me", method: "PATCH", body: body)
            app.me = me
            Toast.show("Профиль сохранён")
            dismiss()
        } catch { Toast.error(error); saving = false }
    }
    private func removePhoto() async {
        if let me: Me = try? await API.call("/me", method: "PATCH", body: ["photo": ""]) { app.me = me; newPhoto = nil }
    }
}

// MARK: - Имя пользователя (как в Telegram)

struct UsernameSettingsView: View {
    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss
    @State private var st: UsernameState?
    @State private var text = ""
    @State private var original = ""
    @State private var check: UsernameCheck?
    @State private var checking = false
    @State private var saving = false
    @FocusState private var focused: Bool

    private var trimmed: String { text.trimmingCharacters(in: .whitespaces).replacingOccurrences(of: "@", with: "") }
    private var canSave: Bool {
        guard trimmed != original, !saving else { return false }
        if trimmed.isEmpty { return true }
        return check?.ok == true && !checking
    }

    var body: some View {
        List {
            Section {
                HStack(spacing: 2) {
                    Text("@").foregroundStyle(.secondary)
                    TextField("имя пользователя", text: $text)
                        .textInputAutocapitalization(.never).autocorrectionDisabled().keyboardType(.asciiCapable)
                        .focused($focused).submitLabel(.done)
                        .onSubmit { if canSave { Task { await save() } } }
                        .onChange(of: text) { _, v in
                            let f = String(v.filter { $0.isASCII && ($0.isLetter || $0.isNumber || $0 == "_") }.prefix(st?.max ?? 32))
                            if f != v { text = f }
                        }
                    if checking { ProgressView().controlSize(.small) }
                    else if !text.isEmpty { Button { text = "" } label: { Image(systemName: "xmark.circle.fill").foregroundStyle(.tertiary) }.buttonStyle(.plain) }
                }
            } header: { Text("Имя пользователя") } footer: {
                VStack(alignment: .leading, spacing: 10) {
                    statusLine
                    Text("Вы можете выбрать публичное имя пользователя в Saya. Тогда другие люди смогут найти вас по этому имени и написать вам, не зная номера.\n\nМожно использовать a–z, 0–9 и подчёркивания. Минимальная длина — \(st?.min ?? 5) символов.")
                    if !original.isEmpty && trimmed == original {
                        VStack(alignment: .leading, spacing: 6) {
                            Text("Эта ссылка открывает ваш профиль:")
                            HStack(spacing: 14) {
                                Button { UIPasteboard.general.string = API.profileLink(original); Toast.show("Ссылка скопирована", icon: "link") } label: {
                                    Text(API.profileLink(original).replacingOccurrences(of: "https://", with: "")).foregroundStyle(Color.sayaAccent).lineLimit(1)
                                }
                                .buttonStyle(.plain)
                                ShareLink(item: URL(string: API.profileLink(original))!) { Image(systemName: "square.and.arrow.up").foregroundStyle(Color.sayaAccent) }
                            }
                        }
                    }
                }
            }
            if let st, !st.extra.isEmpty {
                Section {
                    ForEach(st.extra) { e in
                        HStack(spacing: 12) {
                            Image(systemName: e.collectible ? "sparkles" : "at").foregroundStyle(e.collectible ? .indigo : .secondary).frame(width: 24)
                            VStack(alignment: .leading, spacing: 2) {
                                Text("@" + e.username).font(.body.weight(.medium))
                                Text(e.active ? "показывается в профиле" : "скрыто").font(.caption).foregroundStyle(e.active ? Color.sayaAccent : .secondary)
                            }
                            Spacer()
                            Toggle("", isOn: Binding(get: { e.active }, set: { v in Task { await toggle(e, v) } })).labelsHidden()
                        }
                    }
                } header: { Text("Дополнительные имена") } footer: {
                    Text("Коллекционные имена, которые вы купили. Включите, чтобы показать их в профиле — по ним вас тоже найдут.")
                }
            }
            Section {
                NavigationLink(value: Route.collectibles) {
                    HStack(spacing: 12) {
                        Image(systemName: "sparkles").foregroundStyle(.indigo)
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Коллекционные имена")
                            Text("Короткие @имена за монеты Saya").font(.caption).foregroundStyle(.secondary)
                        }
                    }
                }
            }
        }
        .navigationTitle("Имя пользователя").navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .confirmationAction) {
                Button(saving ? "…" : "Готово") { Task { await save() } }.fontWeight(.semibold).disabled(!canSave)
            }
        }
        .task {
            if let s: UsernameState = try? await API.call("/username") {
                st = s; original = s.username ?? ""; if text.isEmpty { text = original }
            }
            focused = true
        }
        .task(id: text) {
            let t = trimmed
            guard !t.isEmpty, t != original else { check = nil; checking = false; return }
            checking = true
            try? await Task.sleep(for: .milliseconds(350))
            if Task.isCancelled { return }
            check = try? await API.call("/username/check?u=\(t)")
            checking = false
        }
    }

    @ViewBuilder private var statusLine: some View {
        if let c = check, trimmed != original, !trimmed.isEmpty {
            if c.ok {
                Label(c.text ?? "Имя свободно", systemImage: "checkmark.circle.fill").foregroundStyle(.green)
            } else if c.collectible == true {
                VStack(alignment: .leading, spacing: 4) {
                    Label(c.error ?? "", systemImage: "sparkles").foregroundStyle(.indigo)
                    NavigationLink("Посмотреть @\(trimmed) →", value: Route.collectibles).foregroundStyle(Color.sayaAccent)
                }
            } else {
                Label(c.error ?? "Недоступно", systemImage: "xmark.circle.fill").foregroundStyle(.red)
            }
        }
    }

    private func save() async {
        saving = true
        do {
            let me: Me = try await API.call("/username", method: "POST", body: ["username": trimmed])
            app.me = me
            original = trimmed
            Haptic.success()
            Toast.show(trimmed.isEmpty ? "Имя пользователя удалено" : "Теперь вы @\(trimmed)", icon: "at")
            dismiss()
        } catch { Toast.error(error) }
        saving = false
    }

    private func toggle(_ e: UsernameState.Extra, _ v: Bool) async {
        _ = try? await API.call("/username/extra/\(e.username)", method: "POST", body: ["active": v], as: API.OK.self)
        if let i = st?.extra.firstIndex(where: { $0.id == e.id }) { st?.extra[i].active = v }
        await app.loadMe()
    }
}

// MARK: - Коллекционные имена

struct CollectiblesView: View {
    @Environment(AppModel.self) private var app
    @State private var data: CollectiblesResponse?
    @State private var open: String?
    @State private var filter = 0

    var body: some View {
        ScrollView {
            VStack(spacing: 18) {
                VStack(spacing: 10) {
                    ZStack {
                        Circle().fill(SayaGradient.ring).frame(width: 96, height: 96).blur(radius: 18).opacity(0.7)
                        Image(systemName: "at").font(.system(size: 48, weight: .bold)).foregroundStyle(.white)
                            .frame(width: 92, height: 92).background(SayaGradient.brand, in: Circle())
                    }
                    Text("Коллекционные имена").font(.title2.bold())
                    Text("Короткие и красивые @имена. Покупайте за монеты Saya, показывайте в профиле и продавайте другим.")
                        .font(.subheadline).foregroundStyle(.secondary).multilineTextAlignment(.center).padding(.horizontal)
                    NavigationLink(value: Route.coins) {
                        HStack(spacing: 6) { Text("Баланс:"); CoinAmount(n: data?.balance ?? app.me?.coins ?? 0, font: .subheadline.weight(.semibold)) }
                            .padding(.horizontal, 16).padding(.vertical, 9)
                    }
                    .buttonStyle(.plain)
                    .glassEffect(.regular.interactive(), in: .capsule)
                }
                Picker("", selection: $filter) { Text("В продаже").tag(0); Text("Мои").tag(1); Text("Все").tag(2) }.pickerStyle(.segmented)
                LazyVGrid(columns: [GridItem(.flexible(), spacing: 12), GridItem(.flexible(), spacing: 12)], spacing: 12) {
                    ForEach(items) { c in
                        Button { open = c.username } label: { tile(c) }.buttonStyle(.plain)
                    }
                }
                if items.isEmpty && data != nil {
                    Text(filter == 1 ? "У вас пока нет коллекционных имён" : "Сейчас ничего не продаётся").foregroundStyle(.secondary).padding(30)
                }
            }
            .padding(16)
        }
        .background(Color(.systemGroupedBackground))
        .navigationTitle("Коллекционные").navigationBarTitleDisplayMode(.inline)
        .task { await load(); if let d = DemoRouter.collectible { open = d; DemoRouter.collectible = nil } }
        .refreshable { await load() }
        .sheet(item: Binding(get: { open.map(JoinCode.init) }, set: { open = $0?.code }), onDismiss: { Task { await load() } }) { c in
            CollectibleSheet(username: c.code).presentationDetents([.medium, .large])
        }
    }

    private var items: [CollectibleItem] {
        let all = data?.items ?? []
        switch filter {
        case 0: return all.filter(\.forSale)
        case 1: return all.filter(\.mine)
        default: return all
        }
    }

    private func tile(_ c: CollectibleItem) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Image(systemName: "sparkles").foregroundStyle(.white.opacity(0.9))
                Spacer()
                if c.mine { Text("ВАШЕ").font(.caption2.weight(.heavy)).foregroundStyle(.white).padding(.horizontal, 7).padding(.vertical, 3).background(.white.opacity(0.25), in: Capsule()) }
            }
            Text("@" + c.username).font(.title3.weight(.heavy)).foregroundStyle(.white).lineLimit(1).minimumScaleFactor(0.6)
            if let p = c.price, c.forSale {
                HStack(spacing: 5) { CoinIcon(size: 16); Text(Plural.fmt(p)).font(.subheadline.weight(.bold).monospacedDigit()) }.foregroundStyle(.white)
            } else {
                Text(c.owner.map { "Владелец: " + $0.name } ?? "Продано").font(.caption).foregroundStyle(.white.opacity(0.85)).lineLimit(1)
            }
        }
        .padding(14)
        .frame(maxWidth: .infinity, minHeight: 112, alignment: .leading)
        .background(SayaGradient.story([0, 1, 2, 3, 5][c.username.unicodeScalars.reduce(0) { $0 + Int($1.value) } % 5]), in: RoundedRectangle(cornerRadius: 22, style: .continuous))
        .overlay(alignment: .bottomTrailing) { SparklePattern().foregroundStyle(.white.opacity(0.12)).frame(width: 80, height: 60).clipped().allowsHitTesting(false) }
    }

    private func load() async { data = try? await API.call("/collectibles") }
}

struct CollectibleSheet: View {
    let username: String
    @Environment(\.dismiss) private var dismiss
    @Environment(AppModel.self) private var app
    @State private var info: CollectibleInfo?
    @State private var price = ""
    @State private var busy = false
    @State private var confirm = false

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 16) {
                    ZStack {
                        SayaGradient.brand
                        SparklePattern().foregroundStyle(.white.opacity(0.14))
                        VStack(spacing: 6) {
                            Image(systemName: "sparkles").font(.title).foregroundStyle(.white)
                            Text("@" + username).font(.system(size: 40, weight: .heavy, design: .rounded)).foregroundStyle(.white).minimumScaleFactor(0.5).lineLimit(1)
                            Text("Коллекционное имя").font(.subheadline.weight(.semibold)).foregroundStyle(.white.opacity(0.85))
                        }
                        .padding()
                    }
                    .frame(height: 190)
                    .clipShape(RoundedRectangle(cornerRadius: 28, style: .continuous))
                    if let i = info {
                        VStack(spacing: 0) {
                            InfoRow(title: "владелец") {
                                if let o = i.owner { HStack(spacing: 8) { Avatar(id: o.id, name: o.name, photo: o.photo, size: 26); Text(o.mine ?? false ? "Вы" : o.name) } }
                                else { Text("Saya — продаётся впервые") }
                            }
                            Divider().padding(.leading, 16)
                            InfoRow(title: "статус") { Text(i.forSale ? "В продаже" : "Не продаётся").foregroundStyle(i.forSale ? .green : .secondary) }
                            if let p = i.price, i.forSale {
                                Divider().padding(.leading, 16)
                                InfoRow(title: "цена") { CoinAmount(n: p) }
                            }
                            if let a = i.acquired {
                                Divider().padding(.leading, 16)
                                InfoRow(title: "куплено") { Text(ChatTime.day(a)) }
                            }
                        }
                        .glassEffect(.regular, in: .rect(cornerRadius: 22))
                        if i.mine {
                            VStack(alignment: .leading, spacing: 10) {
                                Text("Продать имя").font(.headline)
                                HStack {
                                    CoinIcon(size: 20)
                                    TextField("Цена в монетах", text: $price).keyboardType(.numberPad)
                                }
                                .padding(12).background(Color.primary.opacity(0.06), in: RoundedRectangle(cornerRadius: 12))
                                HStack {
                                    Button(i.forSale ? "Изменить цену" : "Выставить на продажу") { Task { await sell(Int(price) ?? 0) } }
                                        .buttonStyle(.glassProminent).disabled((Int(price) ?? 0) <= 0)
                                    if i.forSale { Button("Снять с продажи") { Task { await sell(0) } }.buttonStyle(.glass) }
                                }
                            }
                            .padding(16)
                            .glassEffect(.regular, in: .rect(cornerRadius: 22))
                        } else if i.forSale, let p = i.price {
                            Button { confirm = true } label: {
                                HStack(spacing: 8) { Text("Купить за").fontWeight(.semibold); CoinIcon(size: 18); Text(Plural.fmt(p)).fontWeight(.bold) }
                                    .frame(maxWidth: .infinity)
                            }
                            .buttonStyle(.glassProminent).controlSize(.extraLarge).disabled(busy)
                            Text("Ваш баланс: \(Plural.fmt(i.balance)) монет").font(.footnote).foregroundStyle(i.balance >= p ? .secondary : Color.red)
                        }
                    } else { ProgressView().padding() }
                }
                .padding(16)
            }
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Закрыть") { dismiss() } } }
            .task { await load() }
            .confirmationDialog("Купить @\(username)?", isPresented: $confirm, titleVisibility: .visible) {
                Button("Купить за \(Plural.fmt(info?.price ?? 0)) монет") { Task { await buy() } }
            } message: { Text("Имя появится в вашем профиле. Его можно будет продать.") }
        }
    }

    private func load() async {
        info = try? await API.call("/collectibles/\(username)")
        if let p = info?.price { price = String(p) }
    }
    private func buy() async {
        busy = true
        do {
            _ = try await API.call("/collectibles/\(username)/buy", method: "POST", as: API.OK.self)
            Haptic.success()
            Toast.show("@\(username) теперь ваше!", icon: "sparkles")
            await app.loadMe(); await load()
        } catch { Toast.error(error) }
        busy = false
    }
    private func sell(_ p: Int) async {
        do {
            _ = try await API.call("/collectibles/\(username)/sell", method: "POST", body: ["price": p], as: API.OK.self)
            Toast.show(p > 0 ? "Выставлено на продажу" : "Снято с продажи", icon: "tag.fill")
            await load()
        } catch { Toast.error(error) }
    }
}

extension UserCard { var mine: Bool? { isMe } }

// MARK: - Монеты

struct CoinsView: View {
    @State private var data: CoinsResponse?
    var body: some View {
        List {
            Section {
                VStack(spacing: 10) {
                    CoinIcon(size: 72).shadow(color: .orange.opacity(0.5), radius: 20, y: 8)
                    Text(Plural.fmt(data?.balance ?? 0)).font(.system(size: 44, weight: .heavy, design: .rounded)).contentTransition(.numericText())
                    Text("монет Saya").foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity).padding(.vertical, 14)
                .listRowBackground(Color.clear)
            }
            Section {
                Label("Монеты нужны для покупки коллекционных имён. Продайте своё имя — монеты придут на баланс.", systemImage: "info.circle")
                    .font(.subheadline).foregroundStyle(.secondary)
                Button { Toast.show("Оплата пока не подключена", icon: "creditcard.trianglebadge.exclamationmark") } label: { Label("Пополнить баланс", systemImage: "plus.circle.fill") }
            }
            Section("История") {
                if (data?.history ?? []).isEmpty { Text("Пока пусто").foregroundStyle(.secondary) }
                ForEach(data?.history ?? [], id: \.self) { h in
                    HStack {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(h.reason)
                            Text(ChatTime.day(h.at) + ", " + ChatTime.clock(h.at)).font(.caption).foregroundStyle(.secondary)
                        }
                        Spacer()
                        Text((h.amount > 0 ? "+" : "") + Plural.fmt(h.amount)).font(.body.weight(.semibold).monospacedDigit()).foregroundStyle(h.amount > 0 ? .green : .primary)
                    }
                }
            }
        }
        .navigationTitle("Монеты Saya").navigationBarTitleDisplayMode(.inline)
        .task { data = try? await API.call("/coins") }
    }
}

// MARK: - Конфиденциальность

struct PrivacyView: View {
    @Environment(AppModel.self) private var app
    @State private var p = Privacy(lastSeen: "all", messages: "all", photo: "all")
    @State private var loaded = false

    var body: some View {
        Form {
            Section {
                Picker(selection: $p.lastSeen) { Text("Все").tag("all"); Text("Мои контакты").tag("contacts"); Text("Никто").tag("nobody") } label: { SettingsRow(symbol: "clock.fill", color: .green, title: "Время захода") }
                Picker(selection: $p.photo) { Text("Все").tag("all"); Text("Мои контакты").tag("contacts"); Text("Никто").tag("nobody") } label: { SettingsRow(symbol: "person.crop.circle.fill", color: .orange, title: "Фото профиля") }
                Picker(selection: $p.messages) { Text("Все").tag("all"); Text("Мои контакты").tag("contacts") } label: { SettingsRow(symbol: "message.fill", color: .sayaBlue, title: "Кто может писать") }
            } header: { Text("Конфиденциальность") } footer: {
                Text("Если скрыть время захода, вы тоже не увидите его у других. Вместо точного времени будет «был(а) недавно».")
            }
            Section {
                NavigationLink(value: Route.sessions) { SettingsRow(symbol: "iphone", color: .orange, title: "Устройства") }
            } header: { Text("Безопасность") }
        }
        .navigationTitle("Конфиденциальность").navigationBarTitleDisplayMode(.inline)
        .onAppear { if let pr = app.me?.privacy { p = pr }; loaded = true }
        .onChange(of: p) { _, v in
            guard loaded else { return }
            Task {
                if let me: Me = try? await API.call("/me", method: "PATCH", body: ["privacy": ["last_seen": v.lastSeen, "messages": v.messages, "photo": v.photo]]) { app.me = me }
                Haptic.select()
            }
        }
    }
}

// MARK: - Оформление

struct AppearanceView: View {
    @AppStorage("theme") private var theme = "system"
    @AppStorage("wallpaper") private var wallpaper = "saya"
    @AppStorage("textSize") private var textSize = 17.0
    @AppStorage("bubbleRadius") private var radius = 18.0

    private var demo: [Message] {
        let now = Date().timeIntervalSince1970 * 1000
        return [
            Message(id: 1, chatId: 0, kind: "text", text: "Доброе утро! 👋", at: now - 120_000, out: false, sender: Sender(id: 2, name: "Амина")),
            Message(id: 2, chatId: 0, kind: "text", text: "Привет! Как тебе новые обои в Saya?", at: now - 60_000, out: true, reactions: [Reaction(emoji: "🔥", count: 1, mine: false)]),
        ]
    }

    var body: some View {
        Form {
            Section {
                ZStack {
                    ChatWallpaper()
                    VStack(spacing: 6) {
                        ForEach(demo) { m in
                            HStack {
                                if m.isOut { Spacer() }
                                MessageBubble(message: m, chat: nil, pos: BubblePos(first: true, last: true), peerRead: 10, interactive: false)
                                if !m.isOut { Spacer() }
                            }
                        }
                    }
                    .padding(12)
                }
                .frame(height: 190)
                .listRowInsets(EdgeInsets())
            }
            Section("Тема") {
                Picker("Тема", selection: $theme) {
                    Text("Системная").tag("system"); Text("Светлая").tag("light"); Text("Тёмная").tag("dark")
                }
                .pickerStyle(.segmented)
            }
            Section("Обои чатов") {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 12) {
                        ForEach(ChatWallpaper.presets, id: \.id) { w in
                            Button { withAnimation { wallpaper = w.id }; Haptic.select() } label: {
                                VStack(spacing: 6) {
                                    WallpaperThumb(id: w.id)
                                        .frame(width: 70, height: 110)
                                        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                                        .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).stroke(Color.sayaAccent, lineWidth: wallpaper == w.id ? 3 : 0))
                                    Text(w.name).font(.caption)
                                }
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(.vertical, 6)
                }
            }
            Section("Размер текста: \(Int(textSize))") {
                HStack {
                    Text("A").font(.footnote)
                    Slider(value: $textSize, in: 13...23, step: 1)
                    Text("A").font(.title2)
                }
            }
            Section("Скругление сообщений: \(Int(radius))") {
                Slider(value: $radius, in: 6...22, step: 1)
            }
        }
        .navigationTitle("Оформление").navigationBarTitleDisplayMode(.inline)
    }
}

struct WallpaperThumb: View {
    let id: String
    @Environment(\.colorScheme) private var scheme
    var body: some View {
        ZStack {
            MeshGradient(width: 3, height: 3, points: [[0, 0], [0.5, 0], [1, 0], [0, 0.5], [0.55, 0.45], [1, 0.5], [0, 1], [0.5, 1], [1, 1]],
                         colors: ChatWallpaper.colors(id, dark: scheme == .dark))
            if id != "plain" { SparklePattern().foregroundStyle(scheme == .dark ? Color.white.opacity(0.08) : Color(hex: 0x1F3FBF).opacity(0.12)) }
        }
    }
}

// MARK: - Уведомления

struct NotificationsSettingsView: View {
    @AppStorage("sounds") private var sounds = true
    @AppStorage("haptics") private var haptics = true
    @AppStorage("banners") private var banners = true
    @AppStorage("preview") private var preview = true
    var body: some View {
        Form {
            Section {
                Toggle(isOn: $banners) { SettingsRow(symbol: "app.badge.fill", color: .red, title: "Баннеры в приложении") }
                Toggle(isOn: $preview) { SettingsRow(symbol: "text.bubble.fill", color: .sayaBlue, title: "Показывать текст") }
            } header: { Text("Сообщения") }
            Section {
                Toggle(isOn: $sounds) { SettingsRow(symbol: "speaker.wave.2.fill", color: .pink, title: "Звуки в приложении") }
                Toggle(isOn: $haptics) { SettingsRow(symbol: "iphone.radiowaves.left.and.right", color: .orange, title: "Тактильный отклик") }
            } header: { Text("В приложении") } footer: { Text("Push-уведомления появятся после публикации в App Store.") }
            Section {
                Button("Включить звук во всех чатах") {
                    Task {
                        for c in ChatsStore.shared.items where c.muted == true { await ChatsStore.shared.setting(c, "muted", false) }
                        Toast.show("Звук включён во всех чатах", icon: "bell.fill")
                    }
                }
            }
        }
        .navigationTitle("Уведомления").navigationBarTitleDisplayMode(.inline)
    }
}

// MARK: - Данные и память

struct DataStorageView: View {
    @State private var size = 0
    var body: some View {
        Form {
            Section {
                HStack { Text("Кэш фото"); Spacer(); Text(ByteCountFormatter.string(fromByteCount: Int64(size), countStyle: .file)).foregroundStyle(.secondary) }
                Button("Очистить кэш", role: .destructive) { ImageCache.shared.clear(); size = 0; Toast.show("Кэш очищен", icon: "trash.fill") }
            } footer: { Text("Фото останутся на сервере и загрузятся снова, когда понадобятся.") }
            Section("Сервер") {
                Text(API.server).font(.footnote.monospaced()).foregroundStyle(.secondary)
            }
        }
        .navigationTitle("Данные и память").navigationBarTitleDisplayMode(.inline)
        .onAppear { size = ImageCache.shared.diskSize }
    }
}

// MARK: - Устройства

struct SessionsView: View {
    @State private var list: [SessionsResponse.S] = []
    var body: some View {
        List {
            if let cur = list.first(where: \.current) {
                Section("Это устройство") { row(cur) }
                if list.count > 1 {
                    Section {
                        Button("Завершить другие сеансы", role: .destructive) {
                            Task { _ = try? await API.call("/auth/sessions/others", method: "DELETE", as: API.OK.self); await load(); Toast.show("Другие сеансы завершены", icon: "iphone.slash") }
                        }
                    }
                }
            }
            let others = list.filter { !$0.current }
            if !others.isEmpty {
                Section("Активные сеансы") {
                    ForEach(others) { s in
                        row(s).swipeActions {
                            Button(role: .destructive) { Task { _ = try? await API.call("/auth/sessions/\(s.id)", method: "DELETE", as: API.OK.self); await load() } } label: { Label("Завершить", systemImage: "xmark") }
                        }
                    }
                }
            }
        }
        .navigationTitle("Устройства").navigationBarTitleDisplayMode(.inline)
        .task { await load() }
    }
    private func row(_ s: SessionsResponse.S) -> some View {
        HStack(spacing: 12) {
            SettingsIcon(symbol: "iphone", color: s.current ? .sayaBlue : .gray)
            VStack(alignment: .leading, spacing: 2) {
                Text(s.device).font(.body.weight(.medium))
                Text(s.current ? "в сети" : "активен " + ChatTime.ago(s.lastUsed)).font(.caption).foregroundStyle(s.current ? Color.sayaAccent : .secondary)
            }
        }
    }
    private func load() async { if let r: SessionsResponse = try? await API.call("/auth/sessions") { list = r.sessions } }
}

// MARK: - О приложении

struct AboutView: View {
    var body: some View {
        VStack(spacing: 14) {
            Spacer()
            SayaLogo(size: 120)
            Text("Saya").font(.largeTitle.bold())
            Text("Версия \(Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "1.0") (\(Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? "1"))").foregroundStyle(.secondary)
            Text("Быстрый и красивый мессенджер для iPhone: чаты, группы, каналы, истории и имена пользователей.")
                .multilineTextAlignment(.center).foregroundStyle(.secondary).padding(.horizontal, 30)
            Spacer()
            Text("Сделано с ✦ в Saya").font(.footnote).foregroundStyle(.tertiary).padding(.bottom)
        }
        .frame(maxWidth: .infinity)
        .navigationBarTitleDisplayMode(.inline)
    }
}

// MARK: - Панель владельца

struct AdminView: View {
    @State private var stats: AdminStats?
    @State private var name = ""
    @State private var price = "500"
    @State private var uid = ""
    @State private var amount = "1000"
    var body: some View {
        Form {
            if let s = stats {
                Section("Статистика") {
                    LabeledContent("Пользователей", value: Plural.fmt(s.users))
                    LabeledContent("Сейчас в сети", value: Plural.fmt(s.online))
                    LabeledContent("Личных чатов", value: Plural.fmt(s.chats))
                    LabeledContent("Групп", value: Plural.fmt(s.groups))
                    LabeledContent("Каналов", value: Plural.fmt(s.channels))
                    LabeledContent("Сообщений", value: Plural.fmt(s.messages))
                    LabeledContent("Историй сейчас", value: Plural.fmt(s.stories))
                }
            }
            Section {
                HStack { Text("@"); TextField("имя", text: $name).textInputAutocapitalization(.never).autocorrectionDisabled() }
                HStack { CoinIcon(); TextField("цена", text: $price).keyboardType(.numberPad) }
                Button("Выпустить имя") {
                    Task {
                        do { _ = try await API.call("/admin/collectibles", method: "POST", body: ["username": name, "price": Int(price) ?? 100], as: API.OK.self); Toast.show("@\(name) выставлено на продажу", icon: "sparkles"); name = "" } catch { Toast.error(error) }
                    }
                }.disabled(name.isEmpty)
            } header: { Text("Коллекционное имя") } footer: { Text("Продавать можно только имена, выпущенные владельцем.") }
            Section("Начислить монеты") {
                TextField("ID пользователя (пусто — себе)", text: $uid).keyboardType(.numberPad)
                TextField("Сумма", text: $amount).keyboardType(.numbersAndPunctuation)
                Button("Начислить") {
                    Task {
                        do { _ = try await API.call("/admin/coins", method: "POST", body: ["user_id": Int(uid) ?? 0, "amount": Int(amount) ?? 0], as: API.OK.self); Toast.show("Монеты начислены", icon: "circle.hexagongrid.fill"); await AppModel.shared.loadMe() } catch { Toast.error(error) }
                    }
                }
            }
        }
        .navigationTitle("Панель владельца").navigationBarTitleDisplayMode(.inline)
        .task { stats = try? await API.call("/admin/stats") }
    }
}
