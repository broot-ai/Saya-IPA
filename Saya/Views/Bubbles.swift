import SwiftUI
import UIKit

// MARK: - Сообщение в ленте

struct MessageRow: View {
    let message: Message
    let chat: ChatItem?
    let pos: BubblePos
    let peerRead: Int
    var highlighted = false
    var localImage: UIImage?
    var onReply: () -> Void
    var onMenu: () -> Void
    var onReact: (String) -> Void
    var onOpenPhoto: (URL) -> Void
    var onJump: (Int) -> Void
    var onRetry: () -> Void

    @State private var dx: CGFloat = 0
    @State private var heart = false

    private var showAvatar: Bool { chat?.isGroup == true && !message.isOut }

    var body: some View {
        HStack(alignment: .bottom, spacing: 6) {
            if message.isOut { Spacer(minLength: 48) }
            if showAvatar {
                Group {
                    if pos.last, let s = message.sender {
                        Button { AppModel.shared.push(.user(s.id)) } label: { Avatar(id: s.id, name: s.name, photo: s.photo, size: 34) }
                            .buttonStyle(.plain)
                    } else { Color.clear }
                }
                .frame(width: 34, height: 34)
            }
            MessageBubble(message: message, chat: chat, pos: pos, peerRead: peerRead, localImage: localImage,
                          onReact: onReact, onOpenPhoto: onOpenPhoto, onJump: onJump)
                .overlay(alignment: .center) {
                    if heart {
                        Text("❤️").font(.system(size: 60)).transition(.scale(scale: 0.2).combined(with: .opacity))
                    }
                }
                .onTapGesture(count: 2) {
                    onReact("❤️")
                    withAnimation(.spring(response: 0.3, dampingFraction: 0.5)) { heart = true }
                    Task { try? await Task.sleep(for: .milliseconds(600)); withAnimation { heart = false } }
                }
                .onLongPressGesture(minimumDuration: 0.32) { onMenu() }
                .overlay(alignment: message.isOut ? .leading : .trailing) {
                    if message.failed == true {
                        Button(action: onRetry) { Image(systemName: "exclamationmark.circle.fill").font(.title2).foregroundStyle(.red) }
                            .offset(x: message.isOut ? -32 : 32)
                    }
                }
            if !message.isOut { Spacer(minLength: 48) }
        }
        .padding(.top, pos.first ? 6 : 1)
        .offset(x: dx)
        .background(alignment: .trailing) {
            Image(systemName: "arrowshape.turn.up.left.fill")
                .font(.system(size: 15, weight: .bold)).foregroundStyle(.white)
                .frame(width: 32, height: 32).background(.black.opacity(0.25), in: Circle())
                .opacity(Double(min(1, -dx / 60)))
                .scaleEffect(min(1, -dx / 60))
                .padding(.trailing, 6)
        }
        .simultaneousGesture(
            DragGesture(minimumDistance: 18)
                .onChanged { v in
                    guard abs(v.translation.width) > abs(v.translation.height) * 1.6, v.translation.width < 0 else { return }
                    let w = max(-90, v.translation.width)
                    if dx > -60 && w <= -60 { Haptic.tap() }
                    dx = w
                }
                .onEnded { _ in
                    if dx <= -60 { onReply() }
                    withAnimation(.spring(response: 0.3, dampingFraction: 0.7)) { dx = 0 }
                }
        )
        .background {
            if highlighted { Color.sayaAccent.opacity(0.22).padding(.horizontal, -8).transition(.opacity) }
        }
        .animation(.easeInOut(duration: 0.3), value: highlighted)
    }
}

// MARK: - Пузырь сообщения

struct MessageBubble: View {
    let message: Message
    let chat: ChatItem?
    let pos: BubblePos
    let peerRead: Int
    var localImage: UIImage?
    var onReact: (String) -> Void = { _ in }
    var onOpenPhoto: (URL) -> Void = { _ in }
    var onJump: (Int) -> Void = { _ in }
    var interactive = true

    @AppStorage("textSize") private var textSize = 17.0
    @AppStorage("bubbleRadius") private var radius = 18.0

    private var out: Bool { message.isOut }
    private var isChannel: Bool { chat?.isChannel == true }
    private var fg: Color { out ? .white : .primary }
    private var accent: Color { out ? .white : Color.sayaAccent }
    private var photoOnly: Bool { message.media != nil && message.plain.isEmpty && message.reply == nil && message.fwd == nil }
    private var maxW: CGFloat { isChannel ? 330 : (message.media != nil ? 270 : 290) }

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            if pos.first, chat?.isGroup == true, !out, let s = message.sender {
                Text(s.name).font(.subheadline.weight(.semibold)).foregroundStyle(SayaGradient.peer(s.id)).lineLimit(1)
                    .padding(.horizontal, 12).padding(.top, 7)
            }
            if isChannel, pos.first, let s = message.sender, message.media == nil {
                Text(s.name).font(.subheadline.weight(.semibold)).foregroundStyle(Color.sayaAccent).lineLimit(1)
                    .padding(.horizontal, 12).padding(.top, 7)
            }
            if let f = message.fwd {
                HStack(spacing: 4) {
                    Image(systemName: "arrowshape.turn.up.right.fill").font(.caption2)
                    Text("Переслано от ").font(.caption) + Text(f).font(.caption.weight(.semibold))
                }
                .foregroundStyle(accent)
                .padding(.horizontal, 12).padding(.top, 7)
            }
            if let r = message.reply {
                Button { onJump(r.id) } label: {
                    HStack(spacing: 8) {
                        RoundedRectangle(cornerRadius: 2).fill(accent).frame(width: 3)
                        VStack(alignment: .leading, spacing: 1) {
                            Text(r.name).font(.caption.weight(.semibold)).foregroundStyle(accent).lineLimit(1)
                            Text(r.photo == true && r.text.isEmpty ? "Фотография" : r.text).font(.caption).foregroundStyle(fg.opacity(0.85)).lineLimit(1)
                        }
                        Spacer(minLength: 0)
                    }
                    .padding(.vertical, 5).padding(.trailing, 8).padding(.leading, 6)
                    .background(accent.opacity(out ? 0.18 : 0.1), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                }
                .buttonStyle(.plain)
                .disabled(!interactive)
                .padding(.horizontal, 7).padding(.top, message.fwd == nil && !(pos.first && chat?.isGroup == true && !out) ? 7 : 0)
            }
            if let s = message.story { storyRef(s) }
            if let md = message.media { photo(md) }
            if !message.plain.isEmpty {
                textBlock
            } else if !photoOnly {
                meta.frame(maxWidth: .infinity, alignment: .trailing).padding(.horizontal, 10).padding(.bottom, 6)
            }
            if let rs = message.reactions, !rs.isEmpty {
                reactions(rs).padding(.horizontal, 8).padding(.bottom, 8).padding(.top, message.plain.isEmpty ? 6 : -2)
            }
        }
        .frame(maxWidth: maxW, alignment: .leading)
        .fixedSize(horizontal: false, vertical: true)
        .background {
            if photoOnly && (message.reactions ?? []).isEmpty { Color.clear }
            else if out { BubbleShape(out: true, tail: pos.last, r: radius).fill(SayaGradient.bubble) }
            else { BubbleShape(out: false, tail: pos.last, r: radius).fill(Color.bubbleIn) }
        }
        .clipShape(BubbleShape(out: out, tail: pos.last && !photoOnly, r: radius))
        .shadow(color: .black.opacity(out ? 0 : 0.06), radius: 1, y: 1)
        .opacity(message.sending == true ? 0.75 : 1)
        .environment(\.openURL, OpenURLAction { url in
            if url.scheme == "saya" { AppModel.shared.handle(url: url); return .handled }
            return .systemAction
        })
    }

    // текст + время справа внизу, как в Telegram
    private var textBlock: some View {
        ZStack(alignment: .bottomTrailing) {
            (Text(LinkText.attributed(message.plain, out: out)) + Text(metaSpacer).font(.caption2).foregroundStyle(Color.clear))
                .font(.system(size: textSize))
                .foregroundStyle(fg)
                .tint(out ? .white : Color.sayaAccent)
                .textSelection(.disabled)
            meta.padding(.bottom, -3)
        }
        .padding(.horizontal, 12).padding(.top, message.media == nil && message.reply == nil && message.fwd == nil && !(pos.first && (chat?.isGroup == true && !out || isChannel)) ? 7 : 0)
        .padding(.bottom, 7)
    }

    private var metaSpacer: String {
        var s = "      " + ChatTime.clock(message.at)
        if message.edited == true { s += " изм. " }
        if out && chat?.isChannel != true && chat?.isSaved != true { s += "   " }
        if isChannel, let v = message.views { s += "    " + Plural.fmt(v) }
        return s
    }

    private var meta: some View {
        HStack(spacing: 3) {
            if isChannel, let v = message.views {
                Image(systemName: "eye.fill").font(.system(size: 9))
                Text(Plural.fmt(v)).padding(.trailing, 3)
            }
            if message.edited == true { Text("изм.") }
            Text(ChatTime.clock(message.at))
            if out && chat?.isChannel != true && chat?.isSaved != true {
                if message.sending == true { Image(systemName: "clock").font(.system(size: 9, weight: .semibold)) }
                else if message.failed == true { Image(systemName: "exclamationmark.circle").font(.system(size: 10, weight: .bold)) }
                else { ReadChecks(read: message.id <= peerRead) }
            }
        }
        .font(.caption2)
        .foregroundStyle(out ? Color.white.opacity(0.8) : Color.secondary)
    }

    @ViewBuilder private func photo(_ md: MediaInfo) -> some View {
        let ratio: CGFloat = {
            guard let w = md.w, let h = md.h, w > 0, h > 0 else { return 1 }
            return max(0.6, min(1.8, CGFloat(w) / CGFloat(h)))
        }()
        let url = API.media(md.url)
        ZStack(alignment: .bottomTrailing) {
            Group {
                if let localImage { Image(uiImage: localImage).resizable().scaledToFill() }
                else { RemoteImage(url: url) { ZStack { Color.primary.opacity(0.08); ProgressView() } } }
            }
            .frame(width: maxW, height: maxW / ratio)
            .clipped()
            .contentShape(Rectangle())
            .onTapGesture { if interactive, let url { onOpenPhoto(url) } }
            if message.plain.isEmpty {
                meta.foregroundStyle(.white)
                    .padding(.horizontal, 7).padding(.vertical, 3)
                    .background(.black.opacity(0.4), in: Capsule())
                    .padding(8)
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: photoOnly ? radius : max(4, radius - 6), style: .continuous))
        .padding(photoOnly ? 0 : 3)
    }

    private func storyRef(_ s: StoryRef) -> some View {
        HStack(spacing: 8) {
            ZStack {
                if s.expired == true { Color.gray.opacity(0.4) }
                else if let u = API.media(s.media) { RemoteImage(url: u) }
                else { SayaGradient.story(s.bg ?? 0) }
            }
            .frame(width: 36, height: 54)
            .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
            VStack(alignment: .leading, spacing: 1) {
                Text("История").font(.caption.weight(.semibold)).foregroundStyle(accent)
                Text(s.expired == true ? "История больше недоступна" : (s.text?.isEmpty == false ? s.text! : "Ответ на историю")).font(.caption).foregroundStyle(fg.opacity(0.8)).lineLimit(2)
            }
            Spacer(minLength: 0)
        }
        .padding(6)
        .background(accent.opacity(out ? 0.18 : 0.1), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
        .padding(.horizontal, 7).padding(.top, 7)
    }

    private func reactions(_ rs: [Reaction]) -> some View {
        FlowLayout(spacing: 5) {
            ForEach(rs, id: \.emoji) { r in
                Button { onReact(r.emoji) } label: {
                    HStack(spacing: 4) {
                        Text(r.emoji).font(.system(size: 15))
                        Text("\(r.count)").font(.caption.weight(.semibold).monospacedDigit())
                            .contentTransition(.numericText())
                    }
                    .padding(.horizontal, 8).padding(.vertical, 4)
                    .foregroundStyle(r.mine ? (out ? Color.sayaBlue : .white) : (out ? .white : Color.sayaAccent))
                    .background(r.mine ? (out ? AnyShapeStyle(Color.white) : AnyShapeStyle(SayaGradient.bubble)) : AnyShapeStyle((out ? Color.white : Color.sayaAccent).opacity(0.18)), in: Capsule())
                }
                .buttonStyle(.plain)
                .disabled(!interactive)
            }
        }
    }
}

struct ReadChecks: View {
    let read: Bool
    var body: some View {
        ZStack(alignment: .leading) {
            Image(systemName: "checkmark").font(.system(size: 10, weight: .bold))
            if read { Image(systemName: "checkmark").font(.system(size: 10, weight: .bold)).offset(x: 4) }
        }
        .frame(width: 15, alignment: .leading)
        .accessibilityLabel(read ? "Прочитано" : "Доставлено")
    }
}

/// Пузырь с хвостиком
struct BubbleShape: Shape {
    let out: Bool
    let tail: Bool
    var r: CGFloat = 18

    func path(in rect: CGRect) -> Path {
        let r = min(self.r, rect.height / 2, rect.width / 2)
        let small: CGFloat = min(6, r)
        var p = Path()
        let w = rect.width, h = rect.height
        if out {
            p.move(to: CGPoint(x: r, y: 0))
            p.addLine(to: CGPoint(x: w - r, y: 0))
            p.addArc(tangent1End: CGPoint(x: w, y: 0), tangent2End: CGPoint(x: w, y: r), radius: r)
            if tail {
                p.addLine(to: CGPoint(x: w, y: h - 8))
                p.addQuadCurve(to: CGPoint(x: w + 6, y: h), control: CGPoint(x: w, y: h - 1))
                p.addQuadCurve(to: CGPoint(x: w - 12, y: h - 3), control: CGPoint(x: w - 4, y: h + 1))
                p.addQuadCurve(to: CGPoint(x: w - r, y: h), control: CGPoint(x: w - 15, y: h))
            } else {
                p.addLine(to: CGPoint(x: w, y: h - small))
                p.addArc(tangent1End: CGPoint(x: w, y: h), tangent2End: CGPoint(x: w - small, y: h), radius: small)
            }
            p.addLine(to: CGPoint(x: r, y: h))
            p.addArc(tangent1End: CGPoint(x: 0, y: h), tangent2End: CGPoint(x: 0, y: h - r), radius: r)
            p.addLine(to: CGPoint(x: 0, y: r))
            p.addArc(tangent1End: CGPoint(x: 0, y: 0), tangent2End: CGPoint(x: r, y: 0), radius: r)
        } else {
            p.move(to: CGPoint(x: w - r, y: 0))
            p.addLine(to: CGPoint(x: r, y: 0))
            p.addArc(tangent1End: CGPoint(x: 0, y: 0), tangent2End: CGPoint(x: 0, y: r), radius: r)
            if tail {
                p.addLine(to: CGPoint(x: 0, y: h - 8))
                p.addQuadCurve(to: CGPoint(x: -6, y: h), control: CGPoint(x: 0, y: h - 1))
                p.addQuadCurve(to: CGPoint(x: 12, y: h - 3), control: CGPoint(x: 4, y: h + 1))
                p.addQuadCurve(to: CGPoint(x: r, y: h), control: CGPoint(x: 15, y: h))
            } else {
                p.addLine(to: CGPoint(x: 0, y: h - small))
                p.addArc(tangent1End: CGPoint(x: 0, y: h), tangent2End: CGPoint(x: small, y: h), radius: small)
            }
            p.addLine(to: CGPoint(x: w - r, y: h))
            p.addArc(tangent1End: CGPoint(x: w, y: h), tangent2End: CGPoint(x: w, y: h - r), radius: r)
            p.addLine(to: CGPoint(x: w, y: r))
            p.addArc(tangent1End: CGPoint(x: w, y: 0), tangent2End: CGPoint(x: w - r, y: 0), radius: r)
        }
        p.closeSubpath()
        return p
    }
}

// MARK: - Ссылки и @упоминания в тексте

enum LinkText {
    static func attributed(_ s: String, out: Bool) -> AttributedString {
        var a = AttributedString(s)
        let ns = s as NSString
        if let det = try? NSDataDetector(types: NSTextCheckingResult.CheckingType.link.rawValue) {
            for m in det.matches(in: s, range: NSRange(location: 0, length: ns.length)) {
                guard let url = m.url, let r = Range(m.range, in: s), let ar = Range(r, in: a) else { continue }
                a[ar].link = url
            }
        }
        if let re = try? NSRegularExpression(pattern: "(?<![A-Za-z0-9_])@([A-Za-z][A-Za-z0-9_]{0,31})") {
            for m in re.matches(in: s, range: NSRange(location: 0, length: ns.length)) {
                guard let r = Range(m.range, in: s), let ar = Range(r, in: a), let nr = Range(m.range(at: 1), in: s) else { continue }
                a[ar].link = URL(string: "saya://u/" + s[nr])
                a[ar].inlinePresentationIntent = .stronglyEmphasized
            }
        }
        return a
    }
}

// MARK: - Раскладка «в строку с переносом»

struct FlowLayout: Layout {
    var spacing: CGFloat = 6
    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let maxW = proposal.width ?? .infinity
        var x: CGFloat = 0, y: CGFloat = 0, rowH: CGFloat = 0, w: CGFloat = 0
        for s in subviews {
            let sz = s.sizeThatFits(.unspecified)
            if x + sz.width > maxW && x > 0 { x = 0; y += rowH + spacing; rowH = 0 }
            x += sz.width + spacing; rowH = max(rowH, sz.height); w = max(w, x - spacing)
        }
        return CGSize(width: w, height: y + rowH)
    }
    func placeSubviews(in b: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var x = b.minX, y = b.minY, rowH: CGFloat = 0
        for s in subviews {
            let sz = s.sizeThatFits(.unspecified)
            if x + sz.width > b.maxX && x > b.minX { x = b.minX; y += rowH + spacing; rowH = 0 }
            s.place(at: CGPoint(x: x, y: y), proposal: ProposedViewSize(sz))
            x += sz.width + spacing; rowH = max(rowH, sz.height)
        }
    }
}

// MARK: - Обои чата: мягкий градиент Saya + узор из звёздочек

struct ChatWallpaper: View {
    @AppStorage("wallpaper") private var wallpaper = "saya"
    @Environment(\.colorScheme) private var scheme

    static let presets: [(id: String, name: String)] = [("saya", "Saya"), ("night", "Ночь"), ("mint", "Мята"), ("peach", "Персик"), ("lilac", "Сирень"), ("plain", "Без узора")]

    static func colors(_ id: String, dark: Bool) -> [Color] {
        switch (id, dark) {
        case ("night", _): return [0x020829, 0x0A1A6E, 0x101C4F, 0x1B2F9E, 0x04103D, 0x2A2F8F, 0x020829, 0x0B1450, 0x050A2E].map { Color(hex: $0) }
        case ("mint", false): return [0xBFF5E4, 0x9EE6D6, 0xD6F7C4, 0x86D9C9, 0xC9F2E1, 0xA7E8C8, 0xE2FAEE, 0x93DDD0, 0xC2F0D8].map { Color(hex: $0) }
        case ("mint", true): return [0x062B26, 0x0B3D35, 0x0F2E22, 0x0C4A3F, 0x08332B, 0x14513F, 0x041F1B, 0x0B3A33, 0x07302A].map { Color(hex: $0) }
        case ("peach", false): return [0xFFD9C2, 0xFFC1B5, 0xFFE7C2, 0xFFB7A8, 0xFFD6CB, 0xFFC9A3, 0xFFE9DC, 0xFFB9B9, 0xFFDDBF].map { Color(hex: $0) }
        case ("peach", true): return [0x3A1A1A, 0x4A2222, 0x3D2A1A, 0x55262A, 0x40201E, 0x4F2F20, 0x2E1515, 0x4A2328, 0x3B2419].map { Color(hex: $0) }
        case ("lilac", false): return [0xE2D9FF, 0xCFC5FF, 0xF0D9FF, 0xC2C9FF, 0xDCD2FF, 0xE9CCFA, 0xF2EDFF, 0xC9C0F8, 0xE1D4FF].map { Color(hex: $0) }
        case ("lilac", true): return [0x1A1240, 0x24185A, 0x2D1650, 0x1E1D66, 0x221550, 0x351E62, 0x140E33, 0x261B5C, 0x1D1447].map { Color(hex: $0) }
        case ("plain", false): return Array(repeating: Color(hex: 0xEEF1F7), count: 9)
        case ("plain", true): return Array(repeating: Color(hex: 0x0B0D14), count: 9)
        case (_, true): return [0x03082E, 0x0A1B8A, 0x0D1250, 0x173BC4, 0x071353, 0x2A2C9C, 0x040A33, 0x0F2A9E, 0x08103F].map { Color(hex: $0) }
        default: return [0xB9DBFF, 0x9CC4FF, 0xD3E9FF, 0x8DB5FF, 0xC2DCFF, 0xA7B8FF, 0xDDEFFF, 0x98C9FF, 0xBFD3FF].map { Color(hex: $0) }
        }
    }

    var body: some View {
        let dark = scheme == .dark
        ZStack {
            MeshGradient(width: 3, height: 3, points: [
                [0, 0], [0.5, 0], [1, 0],
                [0, 0.5], [0.55, 0.45], [1, 0.5],
                [0, 1], [0.5, 1], [1, 1],
            ], colors: Self.colors(wallpaper, dark: dark))
            if wallpaper != "plain" {
                SparklePattern()
                    .foregroundStyle(dark ? Color.white.opacity(0.07) : Color(hex: 0x1F3FBF).opacity(0.10))
            }
        }
    }
}

struct SparklePattern: View {
    var body: some View {
        Canvas { g, size in
            let step: CGFloat = 46
            var rng = SplitRandom(seed: 3)
            var y: CGFloat = 10
            var row = 0
            while y < size.height + step {
                var x: CGFloat = row % 2 == 0 ? 8 : 8 + step / 2
                while x < size.width + step {
                    let s = 6 + rng.next() * 9
                    let jx = (rng.next() - 0.5) * 14, jy = (rng.next() - 0.5) * 14
                    let r = CGRect(x: x + jx, y: y + jy, width: s, height: s)
                    if rng.next() < 0.18 {
                        g.stroke(Path(ellipseIn: r.insetBy(dx: s * 0.2, dy: s * 0.2)), with: .foreground, lineWidth: 1.2)
                    } else {
                        g.fill(Sparkle().path(in: r), with: .foreground)
                    }
                    x += step
                }
                y += step * 0.75; row += 1
            }
        }
        .allowsHitTesting(false)
    }
}
