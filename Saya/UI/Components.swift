import SwiftUI
import UIKit
import CoreImage.CIFilterBuiltins

// MARK: - Картинка из сети с кэшем

struct RemoteImage<Placeholder: View>: View {
    let url: URL?
    var contentMode: ContentMode = .fill
    @ViewBuilder var placeholder: () -> Placeholder
    @State private var image: UIImage?

    init(url: URL?, contentMode: ContentMode = .fill, @ViewBuilder placeholder: @escaping () -> Placeholder) {
        self.url = url
        self.contentMode = contentMode
        self.placeholder = placeholder
        _image = State(initialValue: url.flatMap { ImageCache.shared.cached($0) })
    }

    var body: some View {
        ZStack {
            if let image {
                Image(uiImage: image).resizable().aspectRatio(contentMode: contentMode)
                    .transition(.opacity)
            } else {
                placeholder()
            }
        }
        .task(id: url) {
            guard let url else { image = nil; return }
            if let i = ImageCache.shared.cached(url) { image = i; return }
            let i = await ImageCache.shared.load(url)
            withAnimation(.easeOut(duration: 0.2)) { image = i }
        }
    }
}

extension RemoteImage where Placeholder == Color {
    init(url: URL?, contentMode: ContentMode = .fill) {
        self.init(url: url, contentMode: contentMode) { Color.primary.opacity(0.06) }
    }
}

// MARK: - Аватарка

struct Avatar: View {
    let id: Int
    let name: String
    var photo: String?
    var size: CGFloat = 48
    var saved = false

    var body: some View {
        Group {
            if saved {
                ZStack {
                    Circle().fill(SayaGradient.brand)
                    Image(systemName: "bookmark.fill").font(.system(size: size * 0.42, weight: .semibold)).foregroundStyle(.white)
                }
            } else if let u = API.media(photo) {
                RemoteImage(url: u) { initials }
            } else {
                initials
            }
        }
        .frame(width: size, height: size)
        .clipShape(Circle())
        .accessibilityHidden(true)
    }

    private var initials: some View {
        ZStack {
            Circle().fill(SayaGradient.peerGradient(id))
            Text(Self.letters(name))
                .font(.system(size: size * 0.38, weight: .semibold, design: .rounded))
                .foregroundStyle(.white)
        }
    }

    static func letters(_ name: String) -> String {
        let w = name.split(separator: " ").prefix(2)
        let s = w.compactMap { $0.first.map(String.init) }.joined()
        return s.isEmpty ? "?" : s.uppercased()
    }
}

/// Аватарка чата: личный, группа, канал или «Избранное»
struct ChatAvatar: View {
    let chat: ChatItem
    var size: CGFloat = 56
    var body: some View {
        if chat.isSaved {
            Avatar(id: 0, name: "Избранное", size: size, saved: true)
        } else {
            Avatar(id: chat.peer?.id ?? chat.id, name: chat.title, photo: chat.photo, size: size)
        }
    }
}

/// Кольцо историй вокруг аватарки
struct StoryRing<Content: View>: View {
    var active: Bool
    var seen: Bool
    var size: CGFloat
    @ViewBuilder var content: () -> Content

    var body: some View {
        ZStack {
            if active {
                Circle()
                    .strokeBorder(seen ? AnyShapeStyle(Color.secondary.opacity(0.45)) : AnyShapeStyle(SayaGradient.ring), lineWidth: seen ? 1.6 : 2.4)
                    .frame(width: size + 8, height: size + 8)
            }
            content().frame(width: size, height: size)
        }
        .frame(width: size + 8, height: size + 8)
    }
}

struct OnlineDot: View {
    var size: CGFloat = 14
    var body: some View {
        Circle().fill(Color.online)
            .frame(width: size, height: size)
            .overlay(Circle().stroke(Color(.systemBackground), lineWidth: size * 0.2))
    }
}

struct VerifiedBadge: View {
    var size: CGFloat = 15
    var body: some View {
        Image(systemName: "checkmark.seal.fill")
            .font(.system(size: size))
            .foregroundStyle(.white, Color.sayaAccent)
            .accessibilityLabel("Подтверждённый")
    }
}

struct UnreadBadge: View {
    let n: Int
    var muted = false
    var body: some View {
        Text(n > 999 ? "999+" : "\(n)")
            .font(.caption.weight(.semibold).monospacedDigit())
            .foregroundStyle(.white)
            .padding(.horizontal, 7).frame(minWidth: 21, minHeight: 21)
            .background(muted ? AnyShapeStyle(Color.gray.opacity(0.7)) : AnyShapeStyle(SayaGradient.bubble), in: Capsule())
            .contentTransition(.numericText())
    }
}

// MARK: - Знак Saya

struct SayaLogo: View {
    var size: CGFloat = 96
    var body: some View {
        Image("SayaIcon")
            .resizable()
            .aspectRatio(contentMode: .fill)
            .frame(width: size, height: size)
            .clipShape(RoundedRectangle(cornerRadius: size * 0.225, style: .continuous))
            .shadow(color: Color.sayaBlue.opacity(0.45), radius: size * 0.25, y: size * 0.08)
    }
}

/// Нарисованный знак: буква «С» и четырёхлучевая звезда, как на иконке
struct SayaMark: View {
    var size: CGFloat = 40
    var color: Color = .white
    var body: some View {
        Canvas { g, s in
            let w = s.width, c = CGPoint(x: w / 2, y: w / 2)
            let rO = w * 0.5, rI = w * 0.28
            var p = Path()
            p.addArc(center: c, radius: rO, startAngle: .degrees(-42), endAngle: .degrees(0), clockwise: true)
            p.addLine(to: CGPoint(x: c.x + rI, y: c.y))
            p.addArc(center: c, radius: rI, startAngle: .degrees(0), endAngle: .degrees(-42), clockwise: false)
            p.closeSubpath()
            g.fill(p, with: .color(color))
            let r = w * 0.17
            var st = Path()
            st.move(to: CGPoint(x: c.x, y: c.y - r))
            st.addQuadCurve(to: CGPoint(x: c.x + r, y: c.y), control: CGPoint(x: c.x + r * 0.12, y: c.y - r * 0.12))
            st.addQuadCurve(to: CGPoint(x: c.x, y: c.y + r), control: CGPoint(x: c.x + r * 0.12, y: c.y + r * 0.12))
            st.addQuadCurve(to: CGPoint(x: c.x - r, y: c.y), control: CGPoint(x: c.x - r * 0.12, y: c.y + r * 0.12))
            st.addQuadCurve(to: CGPoint(x: c.x, y: c.y - r), control: CGPoint(x: c.x - r * 0.12, y: c.y - r * 0.12))
            g.fill(st, with: .color(color))
        }
        .frame(width: size, height: size)
        .accessibilityHidden(true)
    }
}

/// Четырёхлучевая звезда (узор обоев, украшения)
struct Sparkle: Shape {
    func path(in r: CGRect) -> Path {
        let c = CGPoint(x: r.midX, y: r.midY), w = r.width / 2, h = r.height / 2, k: CGFloat = 0.14
        var p = Path()
        p.move(to: CGPoint(x: c.x, y: c.y - h))
        p.addQuadCurve(to: CGPoint(x: c.x + w, y: c.y), control: CGPoint(x: c.x + w * k, y: c.y - h * k))
        p.addQuadCurve(to: CGPoint(x: c.x, y: c.y + h), control: CGPoint(x: c.x + w * k, y: c.y + h * k))
        p.addQuadCurve(to: CGPoint(x: c.x - w, y: c.y), control: CGPoint(x: c.x - w * k, y: c.y + h * k))
        p.addQuadCurve(to: CGPoint(x: c.x, y: c.y - h), control: CGPoint(x: c.x - w * k, y: c.y - h * k))
        return p
    }
}

// MARK: - Пустые состояния и ошибки

struct EmptyState: View {
    let icon: String
    let title: String
    var text: String? = nil
    var action: String? = nil
    var onAction: (() -> Void)? = nil

    var body: some View {
        VStack(spacing: 14) {
            ZStack {
                Circle().fill(SayaGradient.brand.opacity(0.18)).frame(width: 110, height: 110)
                Image(systemName: icon).font(.system(size: 44, weight: .semibold)).foregroundStyle(SayaGradient.brand)
            }
            Text(title).font(.title3.bold()).multilineTextAlignment(.center)
            if let text { Text(text).font(.subheadline).foregroundStyle(.secondary).multilineTextAlignment(.center) }
            if let action, let onAction {
                Button(action: onAction) { Text(action).fontWeight(.semibold).padding(.horizontal, 12) }
                    .buttonStyle(.glassProminent).controlSize(.large).padding(.top, 6)
            }
        }
        .padding(32)
        .frame(maxWidth: .infinity)
    }
}

struct ErrorView: View {
    let text: String
    var retry: () -> Void
    var body: some View {
        EmptyState(icon: "wifi.exclamationmark", title: "Нет связи с сервером", text: text, action: "Повторить", onAction: retry)
    }
}

// MARK: - Строка-кнопка настроек с цветной иконкой, как в iOS

struct SettingsIcon: View {
    let symbol: String
    let color: Color
    var body: some View {
        Image(systemName: symbol)
            .font(.system(size: 15, weight: .semibold))
            .foregroundStyle(.white)
            .frame(width: 30, height: 30)
            .background(color.gradient, in: RoundedRectangle(cornerRadius: 7.5, style: .continuous))
    }
}

struct SettingsRow: View {
    let symbol: String
    let color: Color
    let title: String
    var value: String? = nil
    var body: some View {
        HStack(spacing: 14) {
            SettingsIcon(symbol: symbol, color: color)
            Text(title)
            Spacer()
            if let value { Text(value).foregroundStyle(.secondary).lineLimit(1) }
        }
    }
}

// MARK: - Монеты Saya

struct CoinIcon: View {
    var size: CGFloat = 18
    var body: some View {
        ZStack {
            Circle().fill(LinearGradient(colors: [Color(hex: 0xFFE08A), Color(hex: 0xF5A623)], startPoint: .top, endPoint: .bottom))
            Circle().strokeBorder(Color.white.opacity(0.6), lineWidth: size * 0.06)
            Sparkle().fill(Color.white).frame(width: size * 0.5, height: size * 0.5)
        }
        .frame(width: size, height: size)
        .accessibilityHidden(true)
    }
}

struct CoinAmount: View {
    let n: Int
    var font: Font = .headline
    var body: some View {
        HStack(spacing: 5) {
            CoinIcon(size: 18)
            Text(Plural.fmt(n)).font(font.monospacedDigit())
        }
    }
}

// MARK: - QR-код

enum QR {
    static func image(_ text: String, scale: CGFloat = 12) -> UIImage? {
        let f = CIFilter.qrCodeGenerator()
        f.message = Data(text.utf8)
        f.correctionLevel = "M"
        guard let out = f.outputImage?.transformed(by: CGAffineTransform(scaleX: scale, y: scale)) else { return nil }
        let ctx = CIContext()
        guard let cg = ctx.createCGImage(out, from: out.extent) else { return nil }
        return UIImage(cgImage: cg)
    }
}

// MARK: - Мелочи

extension View {
    @ViewBuilder func `if`<C: View>(_ cond: Bool, _ f: (Self) -> C) -> some View {
        if cond { f(self) } else { self }
    }
}

struct ShareSheet: UIViewControllerRepresentable {
    let items: [Any]
    func makeUIViewController(context: Context) -> UIActivityViewController { UIActivityViewController(activityItems: items, applicationActivities: nil) }
    func updateUIViewController(_ vc: UIActivityViewController, context: Context) {}
}
