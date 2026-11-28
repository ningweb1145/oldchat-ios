import Foundation
import UIKit

/// 服务端把媒体引用存成 `ocmedia://{scope}/{media_id}/{kind}`（scope 为 `pub` 表示公共媒体，
/// 头像、表情、朋友圈封面都走这个）。这个引用不能直接当 URL 用，必须先调
/// `media.getUrls` 换成签名地址。旧版把整串当 http 地址加载，所以头像一片空白。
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

    /// 拼回引用（上传完拿 media_id 后本地预览用）
    static func build(scope: Int, mediaID: Int, kind: String = "orig") -> String {
        "ocmedia://\(scope > 0 ? String(scope) : "pub")/\(mediaID)/\(kind)"
    }
}

/// 引用 → 可用 http 地址，带缓存与并发去重
final class MediaResolver {
    static let shared = MediaResolver()

    private var cache: [String: (url: String, until: Date)] = [:]
    private var inflight: [String: Task<String, Never>] = [:]
    private let lock = NSLock()

    private init() {}

    func cached(_ ref: String) -> String? {
        lock.lock(); defer { lock.unlock() }
        guard let hit = cache[ref], hit.until > Date(), !hit.url.isEmpty else { return nil }
        return hit.url
    }

    /// 普通 http 地址原样返回；ocmedia 引用换成签名地址；失败返回空串
    func resolve(_ raw: String) async -> String {
        let text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return "" }
        // 相对路径（/v3/media/download?...）：补上接口域名和 token
        if text.hasPrefix("/") { return MediaResolver.absolutize(text) }
        // 只有一串数字时当作公共 media_id
        if !MediaRef.isRef(text), let n = Int(text), n > 0, text.count <= 9 {
            return await resolve(MediaRef.build(scope: 0, mediaID: n))
        }
        guard MediaRef.isRef(text) else { return text }
        if let hit = cached(text) { return hit }

        lock.lock()
        if let task = inflight[text] {
            lock.unlock()
            return await task.value
        }
        let task = Task<String, Never> { [weak self] in
            guard let self, let ref = MediaRef.parse(text) else { return "" }
            var url = await Api.mediaURL(chatID: ref.scope, mediaID: ref.mediaID, kind: ref.kind)
            // 换签名失败时退回带 token 的直连下载（公共媒体也能用）
            if url.isEmpty {
                url = await self.directDownload(ref: ref)
            }
            if !url.isEmpty {
                self.store(text, url)
            }
            return url
        }
        inflight[text] = task
        lock.unlock()

        let value = await task.value

        lock.lock()
        inflight[text] = nil
        lock.unlock()
        return value
    }

    /// 同步等一小会儿（列表滚动时用，避免 cell 反复闪）
    func resolveFast(_ raw: String, timeout: TimeInterval = 1.2) async -> String {
        let text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard MediaRef.isRef(text) else { return text }
        if let hit = cached(text) { return hit }
        return await withTaskGroup(of: String?.self) { group in
            group.addTask { await self.resolve(text) }
            group.addTask {
                try? await Task.sleep(nanoseconds: UInt64(timeout * 1_000_000_000))
                return nil
            }
            let first = await group.next() ?? nil
            group.cancelAll()
            return first ?? ""
        }
    }

    private func store(_ ref: String, _ url: String) {
        lock.lock()
        cache[ref] = (url, Date().addingTimeInterval(9 * 60))
        lock.unlock()
    }

    private func directDownload(ref: MediaRef.Parsed) async -> String {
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

    /// 相对路径补全 + 带 token（朋友圈图片有时给的是 /v3/media/download 这种路径）
    static func absolutize(_ path: String) -> String {
        let base = Prefs.baseURL.absoluteString.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        var full = path.hasPrefix("http") ? path : base + (path.hasPrefix("/") ? path : "/" + path)
        if !full.contains("token="), !Prefs.token.isEmpty,
           let token = Prefs.token.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) {
            full += (full.contains("?") ? "&" : "?") + "token=" + token
        }
        return full
    }

    /// 批量换地址：列表一次进 10 个头像时，逐个 resolve 会打 10 次 RPC，
    /// 这里按 scope 合并成一次 media.getUrls。
    func prefetch(_ refs: [String]) async {
        var groups: [Int: [(ref: String, parsed: MediaRef.Parsed)]] = [:]
        var seen = Set<String>()
        for raw in refs {
            let text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            guard MediaRef.isRef(text), cached(text) == nil, !seen.contains(text) else { continue }
            guard let parsed = MediaRef.parse(text) else { continue }
            seen.insert(text)
            groups[parsed.scope, default: []].append((text, parsed))
        }
        for (scope, items) in groups {
            let query = items.map { (mediaID: $0.parsed.mediaID, kind: $0.parsed.kind) }
            guard let links = try? await Api.mediaLinks(chatID: scope, items: query) else { continue }
            for (idx, item) in items.enumerated() where idx < links.count {
                let url = links[idx].url.isEmpty ? links[idx].fallback : links[idx].url
                if !url.isEmpty { store(item.ref, url) }
            }
        }
    }

    func clear() {
        lock.lock(); cache.removeAll(); lock.unlock()
    }
}

extension UIImage {
    /// 等比缩到最长边不超过 `max`（头像 512 足够，服务端上限 5MB）
    func ocScaled(max: CGFloat) -> UIImage {
        let longest = Swift.max(size.width, size.height)
        guard longest > max, longest > 0 else { return self }
        let ratio = max / longest
        let target = CGSize(width: size.width * ratio, height: size.height * ratio)
        UIGraphicsBeginImageContextWithOptions(target, false, 1)
        draw(in: CGRect(origin: .zero, size: target))
        let out = UIGraphicsGetImageFromCurrentImageContext() ?? self
        UIGraphicsEndImageContext()
        return out
    }
}
