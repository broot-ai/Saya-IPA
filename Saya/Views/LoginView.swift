import SwiftUI

// MARK: - Вход через Telegram-бота

struct LoginView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.openURL) private var openURL
    @State private var page = 0
    @State private var waiting = false
    @State private var code: String?
    @State private var error: String?
    @State private var poll: Task<Void, Never>?
    @State private var serverSheet = false
    @State private var anim = false

    private let pages: [(String, String, String)] = [
        ("Saya", "Быстрый и красивый мессенджер.\nЧаты, группы, каналы и истории.", "sparkle"),
        ("Истории", "Делитесь моментами — они исчезнут\nчерез 24 часа.", "circle.dashed.inset.filled"),
        ("Каналы", "Читайте любимых авторов\nи создавайте свои каналы.", "megaphone.fill"),
        ("Ваше @имя", "Выберите имя пользователя — по нему\nвас найдут друзья.", "at"),
    ]

    var body: some View {
        ZStack {
            SayaGradient.night.ignoresSafeArea()
            Sparkles().ignoresSafeArea().opacity(0.6)
            VStack(spacing: 0) {
                Spacer(minLength: 40)
                ZStack {
                    Circle().fill(Color.sayaBlue.opacity(0.35)).frame(width: 260, height: 260).blur(radius: 60)
                        .scaleEffect(anim ? 1.1 : 0.9)
                    if page == 0 {
                        SayaLogo(size: 150).transition(.scale.combined(with: .opacity))
                    } else {
                        Image(systemName: pages[page].2)
                            .font(.system(size: 76, weight: .semibold))
                            .foregroundStyle(.white)
                            .frame(width: 150, height: 150)
                            .glassEffect(.regular.tint(Color.sayaBlue.opacity(0.35)), in: .rect(cornerRadius: 40))
                            .transition(.scale.combined(with: .opacity))
                            .id(page)
                    }
                }
                .frame(height: 240)
                TabView(selection: $page) {
                    ForEach(pages.indices, id: \.self) { i in
                        VStack(spacing: 12) {
                            Text(pages[i].0).font(.system(size: 34, weight: .bold, design: .rounded))
                            Text(pages[i].1).font(.body).multilineTextAlignment(.center).opacity(0.8)
                        }
                        .foregroundStyle(.white)
                        .tag(i)
                    }
                }
                .tabViewStyle(.page(indexDisplayMode: .never))
                .frame(height: 140)
                HStack(spacing: 7) {
                    ForEach(pages.indices, id: \.self) { i in
                        Capsule().fill(.white.opacity(i == page ? 1 : 0.35)).frame(width: i == page ? 20 : 7, height: 7)
                    }
                }
                .animation(.snappy, value: page)
                Spacer()
                VStack(spacing: 14) {
                    if let error {
                        Text(error).font(.footnote).foregroundStyle(.orange).multilineTextAlignment(.center)
                    }
                    if waiting {
                        VStack(spacing: 10) {
                            HStack(spacing: 10) {
                                ProgressView().tint(.white)
                                Text("Ждём подтверждения в Telegram…").foregroundStyle(.white.opacity(0.9))
                            }
                            Text("Нажмите «Войти в Saya» в сообщении от бота и вернитесь сюда.")
                                .font(.footnote).foregroundStyle(.white.opacity(0.6)).multilineTextAlignment(.center)
                            Button("Отмена") { cancel() }.foregroundStyle(.white.opacity(0.8))
                        }
                        .padding(18)
                        .glassEffect(.regular, in: .rect(cornerRadius: 24))
                    }
                    Button { Task { await start() } } label: {
                        HStack(spacing: 10) {
                            Image(systemName: "paperplane.fill")
                            Text(waiting ? "Открыть Telegram ещё раз" : "Войти через Telegram").fontWeight(.semibold)
                        }
                        .frame(maxWidth: .infinity).padding(.vertical, 6)
                    }
                    .buttonStyle(.glassProminent)
                    .controlSize(.extraLarge)
                    .tint(Color(hex: 0x2AABEE))
                    Text("Вход подтверждается в Telegram-боте Saya.\nНомер телефона не нужен.")
                        .font(.caption).foregroundStyle(.white.opacity(0.55)).multilineTextAlignment(.center)
                        .onLongPressGesture { serverSheet = true }
                }
                .padding(.horizontal, 24)
                .padding(.bottom, 24)
            }
        }
        .onAppear { withAnimation(.easeInOut(duration: 3).repeatForever(autoreverses: true)) { anim = true } }
        .task {
            // автосмена слайдов
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(3.5))
                if !waiting { withAnimation(.smooth) { page = (page + 1) % pages.count } }
            }
        }
        .sheet(isPresented: $serverSheet) { ServerSheet().presentationDetents([.medium]) }
    }

    private func start() async {
        error = nil
        Haptic.tap()
        do {
            let r: AuthStart = try await API.call("/auth/start", method: "POST", body: ["device": UIDevice.current.name + " · iOS " + UIDevice.current.systemVersion])
            code = r.code
            if let tg = r.tg.flatMap(URL.init(string:)), UIApplication.shared.canOpenURL(tg) { openURL(tg) }
            else if let l = r.link.flatMap(URL.init(string:)) { openURL(l) }
            else { error = "Бот для входа ещё не настроен на сервере" ; return }
            withAnimation { waiting = true }
            poll?.cancel()
            poll = Task { await pollLoop(r.code) }
        } catch {
            self.error = error.localizedDescription
        }
    }

    private func pollLoop(_ c: String) async {
        for _ in 0..<300 {
            try? await Task.sleep(for: .seconds(2))
            if Task.isCancelled { return }
            guard let r: AuthPoll = try? await API.call("/auth/poll?code=\(c)") else { continue }
            if r.status == "ok", let t = r.token, let u = r.user {
                Haptic.success()
                model.signedIn(token: t, me: u)
                return
            }
            if r.status == "expired" { error = "Код устарел — попробуйте ещё раз"; waiting = false; return }
        }
    }

    private func cancel() { poll?.cancel(); withAnimation { waiting = false } }
}

/// Мерцающие звёздочки на фоне
struct Sparkles: View {
    var count = 26
    var body: some View {
        TimelineView(.animation(minimumInterval: 1 / 20)) { tl in
            Canvas { g, size in
                let t = tl.date.timeIntervalSinceReferenceDate
                var rng = SplitRandom(seed: 7)
                for i in 0..<count {
                    let x = rng.next() * size.width, y = rng.next() * size.height
                    let s = 4 + rng.next() * 10
                    let a = 0.25 + 0.75 * (0.5 + 0.5 * sin(t * (0.6 + rng.next()) + Double(i)))
                    g.opacity = a * 0.7
                    g.fill(Sparkle().path(in: CGRect(x: x, y: y, width: s, height: s)), with: .color(.white))
                }
            }
        }
        .allowsHitTesting(false)
    }
}

struct SplitRandom {
    var state: UInt64
    init(seed: UInt64) { state = seed &+ 0x9E37_79B9_7F4A_7C15 }
    mutating func next() -> Double {
        state &+= 0x9E37_79B9_7F4A_7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        z = z ^ (z >> 31)
        return Double(z % 10_000) / 10_000
    }
}

struct ServerSheet: View {
    @Environment(\.dismiss) private var dismiss
    @State private var server = UserDefaults.standard.string(forKey: "server") ?? ""
    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField(API.defaultServer, text: $server)
                        .keyboardType(.URL).textInputAutocapitalization(.never).autocorrectionDisabled()
                } header: { Text("Адрес сервера") } footer: { Text("Оставьте пустым, чтобы использовать сервер Saya по умолчанию.") }
            }
            .navigationTitle("Сервер")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Готово") {
                        UserDefaults.standard.set(server.trimmingCharacters(in: .whitespaces), forKey: "server")
                        dismiss()
                    }
                }
            }
        }
    }
}
