import Foundation
import UIKit
import Security

// MARK: - Сервер Saya

enum API {
    static let defaultServer = "https://saya.brootai.workers.dev"

    static var server: String {
        let s = (UserDefaults.standard.string(forKey: "server") ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        let base = s.isEmpty ? defaultServer : s
        return base.hasSuffix("/") ? String(base.dropLast()) : base
    }

    /// Токен держим в памяти; на диске — в Связке ключей, а если она недоступна (тестовая подпись) — в настройках приложения
    nonisolated(unsafe) private static var memToken: String? = nil
    static var token: String? {
        get {
            if let t = memToken { return t }
            let t = Keychain.get("saya.token") ?? UserDefaults.standard.string(forKey: "saya.token.fallback")
            memToken = t
            return t
        }
        set {
            memToken = newValue
            if let v = newValue {
                if Keychain.set(v, for: "saya.token") { UserDefaults.standard.removeObject(forKey: "saya.token.fallback") }
                else { UserDefaults.standard.set(v, forKey: "saya.token.fallback") }
            } else {
                Keychain.delete("saya.token")
                UserDefaults.standard.removeObject(forKey: "saya.token.fallback")
            }
        }
    }

    static let decoder: JSONDecoder = {
        let d = JSONDecoder()
        d.keyDecodingStrategy = .convertFromSnakeCase
        return d
    }()

    struct ServerError: LocalizedError {
        let status: Int
        let message: String
        var errorDescription: String? { message }
    }

    private struct ErrorBody: Decodable { let error: String? }
    struct OK: Decodable { let ok: Bool? }

    static func url(_ path: String) -> URL {
        URL(string: server + path) ?? URL(string: defaultServer)!
    }

    static func request(_ path: String, method: String = "GET", body: [String: Any]? = nil) -> URLRequest {
        var r = URLRequest(url: url(path))
        r.httpMethod = method
        r.timeoutInterval = 25
        if let t = token { r.setValue("Bearer " + t, forHTTPHeaderField: "Authorization") }
        r.setValue("application/json", forHTTPHeaderField: "Accept")
        if let body {
            r.setValue("application/json", forHTTPHeaderField: "Content-Type")
            r.httpBody = try? JSONSerialization.data(withJSONObject: body)
        }
        return r
    }

    @discardableResult
    static func call<T: Decodable>(_ path: String, method: String = "GET", body: [String: Any]? = nil, as: T.Type = T.self) async throws -> T {
        try await send(request(path, method: method, body: body))
    }

    static func send<T: Decodable>(_ r: URLRequest) async throws -> T {
        let (data, resp) = try await URLSession.shared.data(for: r)
        let status = (resp as? HTTPURLResponse)?.statusCode ?? 0
        if status == 401 {
            await MainActor.run { NotificationCenter.default.post(name: .sayaUnauthorized, object: nil) }
        }
        guard (200..<300).contains(status) else {
            let msg = (try? decoder.decode(ErrorBody.self, from: data))?.error ?? "Ошибка сервера (\(status))"
            throw ServerError(status: status, message: msg)
        }
        do { return try decoder.decode(T.self, from: data) } catch {
            #if DEBUG
            print("decode error", r.url?.absoluteString ?? "", error)
            #endif
            throw ServerError(status: status, message: "Не удалось прочитать ответ сервера")
        }
    }

    static func upload(_ image: UIImage, maxSide: CGFloat = 1600, quality: CGFloat = 0.8) async throws -> MediaRef {
        let img = image.resized(maxSide: maxSide)
        var q = quality
        var data = img.jpegData(compressionQuality: q) ?? Data()
        while data.count > 1_600_000 && q > 0.3 { q -= 0.15; data = img.jpegData(compressionQuality: q) ?? data }
        var r = URLRequest(url: url("/media?w=\(Int(img.size.width))&h=\(Int(img.size.height))"))
        r.httpMethod = "POST"
        r.timeoutInterval = 60
        if let t = token { r.setValue("Bearer " + t, forHTTPHeaderField: "Authorization") }
        r.setValue("image/jpeg", forHTTPHeaderField: "Content-Type")
        r.httpBody = data
        return try await send(r)
    }

    /// Полный адрес картинки: сервер отдаёт пути вида /m/abc
    static func media(_ path: String?) -> URL? {
        guard let p = path, !p.isEmpty else { return nil }
        if p.hasPrefix("http") { return URL(string: p) }
        return URL(string: server + p)
    }

    static func profileLink(_ username: String) -> String { server + "/" + username }
}

extension Notification.Name {
    static let sayaUnauthorized = Notification.Name("sayaUnauthorized")
}

extension UIImage {
    func resized(maxSide: CGFloat) -> UIImage {
        let m = max(size.width, size.height)
        guard m > maxSide else { return self }
        let k = maxSide / m
        let s = CGSize(width: (size.width * k).rounded(), height: (size.height * k).rounded())
        let f = UIGraphicsImageRendererFormat.default()
        f.scale = 1
        return UIGraphicsImageRenderer(size: s, format: f).image { _ in draw(in: CGRect(origin: .zero, size: s)) }
    }
}

// MARK: - Связка ключей

enum Keychain {
    @discardableResult
    static func set(_ value: String, for key: String) -> Bool {
        let data = Data(value.utf8)
        delete(key)
        let q: [String: Any] = [kSecClass as String: kSecClassGenericPassword, kSecAttrAccount as String: key,
                                kSecValueData as String: data, kSecAttrAccessible as String: kSecAttrAccessibleAfterFirstUnlock]
        return SecItemAdd(q as CFDictionary, nil) == errSecSuccess
    }
    static func get(_ key: String) -> String? {
        let q: [String: Any] = [kSecClass as String: kSecClassGenericPassword, kSecAttrAccount as String: key,
                                kSecReturnData as String: true, kSecMatchLimit as String: kSecMatchLimitOne]
        var out: AnyObject?
        guard SecItemCopyMatching(q as CFDictionary, &out) == errSecSuccess, let d = out as? Data else { return nil }
        return String(data: d, encoding: .utf8)
    }
    static func delete(_ key: String) {
        let q: [String: Any] = [kSecClass as String: kSecClassGenericPassword, kSecAttrAccount as String: key]
        SecItemDelete(q as CFDictionary)
    }
}
