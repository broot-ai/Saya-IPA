import SwiftUI
import UIKit

// MARK: - Цвета Saya (из иконки: глубокий синий → королевский → небесный)

extension Color {
    init(hex: UInt32, alpha: Double = 1) {
        self.init(.sRGB, red: Double((hex >> 16) & 0xFF) / 255, green: Double((hex >> 8) & 0xFF) / 255, blue: Double(hex & 0xFF) / 255, opacity: alpha)
    }
    static let sayaNight = Color(hex: 0x020829)
    static let sayaDeep = Color(hex: 0x0A1FD0)
    static let sayaBlue = Color(hex: 0x2F6BFF)
    static let sayaSky = Color(hex: 0x7DB9FF)
    static let sayaIce = Color(hex: 0xCFEFFF)
    static let sayaLilac = Color(hex: 0x7B7CF6)
    /// акцент, читаемый на светлом и тёмном фоне
    static let sayaAccent = Color(uiColor: UIColor { $0.userInterfaceStyle == .dark ? UIColor(red: 0.38, green: 0.58, blue: 1, alpha: 1) : UIColor(red: 0.18, green: 0.42, blue: 1, alpha: 1) })
    static let bubbleIn = Color(uiColor: UIColor { $0.userInterfaceStyle == .dark ? UIColor(red: 0.13, green: 0.14, blue: 0.20, alpha: 1) : .white })
    static let online = Color(hex: 0x34C759)
}

enum SayaGradient {
    static let brand = LinearGradient(colors: [Color(hex: 0x0A1FD0), Color(hex: 0x2F6BFF), Color(hex: 0x7DB9FF)], startPoint: .bottomLeading, endPoint: .topTrailing)
    static let bubble = LinearGradient(colors: [Color(hex: 0x4D86FF), Color(hex: 0x1F4FF0)], startPoint: .top, endPoint: .bottom)
    static let ring = AngularGradient(colors: [Color(hex: 0x7DB9FF), Color(hex: 0x2F6BFF), Color(hex: 0x7B7CF6), Color(hex: 0x0A1FD0), Color(hex: 0x7DB9FF)], center: .center)
    static let night = LinearGradient(colors: [Color(hex: 0x01041A), Color(hex: 0x061A9E), Color(hex: 0x3D7BFF)], startPoint: .topLeading, endPoint: .bottomTrailing)

    /// Фоны текстовых историй
    static let stories: [[Color]] = [
        [Color(hex: 0x0A1FD0), Color(hex: 0x7DB9FF)],
        [Color(hex: 0x7B2FF7), Color(hex: 0xF107A3)],
        [Color(hex: 0x00C6A7), Color(hex: 0x1E4DD8)],
        [Color(hex: 0xFF8A00), Color(hex: 0xE52E71)],
        [Color(hex: 0x141E30), Color(hex: 0x243B55)],
        [Color(hex: 0x56CCF2), Color(hex: 0x2F80ED)],
    ]
    static func story(_ i: Int) -> LinearGradient {
        let c = stories[((i % stories.count) + stories.count) % stories.count]
        return LinearGradient(colors: c, startPoint: .topLeading, endPoint: .bottomTrailing)
    }

    /// Цвет имени/аватарки по id, как в Telegram
    static let palette: [UInt32] = [0xFF6B6B, 0xFF9F43, 0x8E7CFF, 0x2ECC71, 0x2F6BFF, 0x00B8D9, 0xE056FD, 0xF368E0]
    static func peer(_ id: Int) -> Color { Color(hex: palette[abs(id) % palette.count]) }
    static func peerGradient(_ id: Int) -> LinearGradient {
        let c = Color(hex: palette[abs(id) % palette.count])
        return LinearGradient(colors: [c.opacity(0.75), c], startPoint: .top, endPoint: .bottom)
    }
}

// MARK: - Тактильный отклик

enum Haptic {
    static var on: Bool { UserDefaults.standard.object(forKey: "haptics") as? Bool ?? true }
    static func tap() { guard on else { return }; UIImpactFeedbackGenerator(style: .light).impactOccurred() }
    static func soft() { guard on else { return }; UIImpactFeedbackGenerator(style: .soft).impactOccurred() }
    static func medium() { guard on else { return }; UIImpactFeedbackGenerator(style: .medium).impactOccurred() }
    static func select() { guard on else { return }; UISelectionFeedbackGenerator().selectionChanged() }
    static func success() { guard on else { return }; UINotificationFeedbackGenerator().notificationOccurred(.success) }
    static func error() { guard on else { return }; UINotificationFeedbackGenerator().notificationOccurred(.error) }
}

// MARK: - Время

enum ChatTime {
    static let ru = Locale(identifier: "ru_RU")
    static func date(_ ms: Double) -> Date { Date(timeIntervalSince1970: ms / 1000) }

    static func f(_ format: String) -> DateFormatter {
        let d = DateFormatter(); d.locale = ru; d.dateFormat = format; return d
    }
    private static let hm = f("HH:mm")
    private static let dm = f("d MMM")
    private static let dmy = f("dd.MM.yy")
    private static let dayLong = f("d MMMM")
    private static let dayLongY = f("d MMMM yyyy")
    private static let wd = f("EE")

    static func clock(_ ms: Double) -> String { hm.string(from: date(ms)) }

    /// время в списке чатов
    static func short(_ ms: Double) -> String {
        let d = date(ms), c = Calendar.current
        if c.isDateInToday(d) { return hm.string(from: d) }
        if c.isDateInYesterday(d) { return "вчера" }
        if let days = c.dateComponents([.day], from: d, to: Date()).day, days < 7 { return wd.string(from: d).capitalized }
        if c.component(.year, from: d) == c.component(.year, from: Date()) { return dm.string(from: d) }
        return dmy.string(from: d)
    }

    /// разделитель дат в переписке
    static func day(_ ms: Double) -> String {
        let d = date(ms), c = Calendar.current
        if c.isDateInToday(d) { return "Сегодня" }
        if c.isDateInYesterday(d) { return "Вчера" }
        if c.component(.year, from: d) == c.component(.year, from: Date()) { return dayLong.string(from: d) }
        return dayLongY.string(from: d)
    }

    static func ago(_ ms: Double) -> String {
        let s = Date().timeIntervalSince(date(ms))
        if s < 60 { return "только что" }
        if s < 3600 { return "\(Int(s / 60)) мин назад" }
        if s < 86400 { return "\(Int(s / 3600)) ч назад" }
        return short(ms)
    }

    static func sameDay(_ a: Double, _ b: Double) -> Bool { Calendar.current.isDate(date(a), inSameDayAs: date(b)) }
}

enum PeerStatus {
    static func text(_ u: UserCard) -> String {
        if u.isMe == true { return "это вы" }
        if u.deleted == true { return "аккаунт удалён" }
        if u.online == true { return "в сети" }
        if let ls = u.lastSeen, ls > 0 {
            let s = Date().timeIntervalSince(ChatTime.date(ls))
            if s < 3600 { let m = max(1, Int(s / 60)); return "был(а) \(m) " + Plural.ru(m, "минуту", "минуты", "минут") + " назад" }
            if Calendar.current.isDateInToday(ChatTime.date(ls)) { return "был(а) сегодня в " + ChatTime.clock(ls) }
            if Calendar.current.isDateInYesterday(ChatTime.date(ls)) { return "был(а) вчера в " + ChatTime.clock(ls) }
            return "был(а) " + ChatTime.short(ls)
        }
        return u.seenRecently == true ? "был(а) недавно" : "был(а) давно"
    }
}

enum Plural {
    static func ru(_ n: Int, _ one: String, _ few: String, _ many: String) -> String {
        let n10 = n % 10, n100 = n % 100
        if n10 == 1 && n100 != 11 { return one }
        if (2...4).contains(n10) && !(12...14).contains(n100) { return few }
        return many
    }
    static func members(_ n: Int, channel: Bool) -> String {
        channel ? "\(n) " + ru(n, "подписчик", "подписчика", "подписчиков") : "\(n) " + ru(n, "участник", "участника", "участников")
    }
    static func fmt(_ n: Int) -> String {
        if n >= 1_000_000 { return String(format: "%.1fM", Double(n) / 1_000_000).replacingOccurrences(of: ".0", with: "") }
        if n >= 10_000 { return String(format: "%.1fK", Double(n) / 1000).replacingOccurrences(of: ".0", with: "") }
        let f = NumberFormatter(); f.numberStyle = .decimal; f.groupingSeparator = " "
        return f.string(from: NSNumber(value: n)) ?? "\(n)"
    }
}

// MARK: - Всплывающие уведомления и подтверждения (в стиле iOS)

@MainActor @Observable
final class Toast {
    static let shared = Toast()
    struct Item: Identifiable, Equatable { let id = UUID(); let icon: String; let title: String; var message: String? = nil; var error = false }
    var item: Item?

    static func show(_ title: String, icon: String = "checkmark.circle.fill", message: String? = nil) {
        shared.present(Item(icon: icon, title: title, message: message))
        Haptic.success()
    }
    static func error(_ text: String) {
        shared.present(Item(icon: "exclamationmark.triangle.fill", title: text, error: true))
        Haptic.error()
    }
    static func error(_ e: Error) { error(e.localizedDescription) }

    private func present(_ i: Item) {
        withAnimation(.spring(response: 0.42, dampingFraction: 0.8)) { item = i }
        let id = i.id
        Task { @MainActor in
            try? await Task.sleep(for: .seconds(2.6))
            if self.item?.id == id { withAnimation(.easeInOut(duration: 0.3)) { self.item = nil } }
        }
    }
}

struct ToastOverlay: View {
    @State private var toast = Toast.shared
    var body: some View {
        VStack {
            if let t = toast.item {
                HStack(spacing: 12) {
                    Image(systemName: t.icon)
                        .font(.title3)
                        .foregroundStyle(t.error ? Color.orange : Color.sayaAccent)
                        .symbolEffect(.bounce, value: t.id)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(t.title).font(.subheadline.weight(.semibold))
                        if let m = t.message { Text(m).font(.caption).foregroundStyle(.secondary) }
                    }
                    Spacer(minLength: 0)
                }
                .padding(.horizontal, 18).padding(.vertical, 14)
                .glassEffect(.regular, in: .capsule)
                .padding(.horizontal, 16)
                .transition(.move(edge: .top).combined(with: .opacity).combined(with: .scale(scale: 0.9)))
                .onTapGesture { withAnimation { toast.item = nil } }
            }
            Spacer()
        }
        .padding(.top, 6)
        .allowsHitTesting(toast.item != nil)
    }
}
