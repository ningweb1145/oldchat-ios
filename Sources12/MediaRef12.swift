//
//  MediaRef12.swift
//  `ocmedia://{scope}/{media_id}/{kind}` 引用 → 可用的 http 地址。
//  服务端给的引用不能直接当 URL 用，必须先走 media.getUrls 换签名地址。
//

import Foundation

enum MediaRef {

    struct Parsed {
        var scope: Int
        var mediaID: Int
        var kind: String
    }

    static func isRef(_ text: String) -> Bool {
        text.lowercased().hasPrefix("ocmedia://")
    }

    static func parse(_ text: String) -> Parsed? {
        guard isRef(text) else { return nil }
        let rest = String(text.dropFirst("ocmedia://".count))
        let parts = rest.split(separator: "/", omittingEmptySubsequences: false).map(String.init)
        guard parts.count >= 2 else { return nil }
        let scope = parts[0].lowercased() == "pub" ? 0 : (Int(parts[0]) ?? 0)
        guard let mid = Int(parts[1]), mid > 0 else { return nil }
        let kind = (parts.count >= 3 && !parts[2].isEmpty) ? parts[2] : "orig"
        return Parsed(scope: scope, mediaID: mid, kind: kind)
    }

    static func build(scope: Int, mediaID: Int, kind: String = "orig") -> String {
        "ocmedia://\(scope > 0 ? String(scope) : "pub")/\(mediaID)/\(kind)"
    }
}

final class MediaResolver {

    static let shared = MediaResolver()

    private var cache: [String: (url: String, until: Date)] = [:]
    private let lock = NSLock()

    private init() {}

    func cached(_ ref: String) -> String? {
        lock.lock(); defer { lock.unlock() }
        guard let hit = cache[ref], hit.until > Date(), !hit.url.isEmpty else { return nil }
        return hit.url
    }

    /// 普通 http 地址原样返回，ocmedia 引用换成签名地址；失败给直连兜底
    func resolve(_ raw: String) -> String {
        let text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return "" }
        if text.hasPrefix("/") { return Self.absolutize(text) }
        if !MediaRef.isRef(text), let n = Int(text), n > 0, text.count <= 9 {
            return resolve(MediaRef.build(scope: 0, mediaID: n, kind: "orig"))
        }
        guard MediaRef.isRef(text) else { return text }
        if let hit = cached(text) { return hit }
        guard let ref = MediaRef.parse(text) else { return "" }

        var url = Api.mediaURL(chatID: ref.scope, mediaID: ref.mediaID, kind: ref.kind)
        if url.isEmpty { url = Self.direct(ref) }
        if !url.isEmpty {
            lock.lock()
            cache[text] = (url, Date().addingTimeInterval(9 * 60))
            lock.unlock()
        }
        return url
    }

    /// 相对路径补域名 + token（朋友圈图片有时直接给 /v3/media/download）
    static func absolutize(_ path: String) -> String {
        let base = Prefs.baseURL.absoluteString.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        var full = path.hasPrefix("http") ? path : base + (path.hasPrefix("/") ? path : "/" + path)
        if !full.contains("token="), !Prefs.token.isEmpty,
           let token = Prefs.token.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) {
            full += (full.contains("?") ? "&" : "?") + "token=" + token
        }
        return full
    }

    private static func direct(_ ref: MediaRef.Parsed) -> String {
        let base = Prefs.baseURL.absoluteString.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        guard !base.isEmpty else { return "" }
        var comps = URLComponents(string: base + "/v3/media/download")
        var items = [URLQueryItem(name: "media_id", value: String(ref.mediaID)),
                     URLQueryItem(name: "kind", value: ref.kind)]
        if ref.scope > 0 { items.append(URLQueryItem(name: "chat_id", value: String(ref.scope))) }
        if !Prefs.token.isEmpty { items.append(URLQueryItem(name: "token", value: Prefs.token)) }
        comps?.queryItems = items
        return comps?.url?.absoluteString ?? ""
    }

    func clear() {
        lock.lock(); cache.removeAll(); lock.unlock()
    }
}
