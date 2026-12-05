import Foundation
import UIKit
import CryptoKit

// MARK: - 媒体上传 / 取地址

final class MediaLinkCache {
    static let shared = MediaLinkCache()

    private let lock = NSLock()
    private var map: [String: (link: MediaLink, until: Date)] = [:]

    private init() {}

    func get(_ key: String) -> MediaLink? {
        lock.lock()
        defer { lock.unlock() }
        guard let hit = map[key], hit.until > Date() else { return nil }
        return hit.link
    }

    func put(_ key: String, _ link: MediaLink) {
        lock.lock()
        // 服务端 expires_at 是秒；留 60 秒余量
        var until = Date().addingTimeInterval(9 * 60)
        if link.expiresAt > 0 {
            let exp = Date(timeIntervalSince1970: TimeInterval(link.expiresAt))
            until = min(until, exp.addingTimeInterval(-60))
        }
        if until > Date() { map[key] = (link, until) }
        lock.unlock()
    }

    func clear() {
        lock.lock(); map.removeAll(); lock.unlock()
    }
}

extension Api {

    // MARK: 哈希

    static func digests(_ data: Data) -> (md5: String, sha256: String) {
        let md5 = Insecure.MD5.hash(data: data).map { String(format: "%02x", $0) }.joined()
        let sha = SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
        return (md5, sha)
    }

    // MARK: 上传

    /// 三段式上传：check（命中秒传）→ uploadInit → 分块 → complete
    /// - Parameter progress: 0…1
    static func upload(_ data: Data, mime: String, filename: String,
                       progress: ((Double) -> Void)? = nil) async throws -> Int {
        let h = digests(data)

        // 1. 秒传：文件已在服务端就直接拿 media_id
        if let r = try? await Rpc.shared.call("media.check",
                                              ["md5": h.md5, "sha256": h.sha256, "size": data.count],
                                              token: Prefs.token) {
            let id = r.firstInt("media_id", "id")
            if id > 0 { return id }
            if let media = r.o("media"), media.firstInt("media_id", "id") > 0 {
                return media.firstInt("media_id", "id")
            }
        }

        // 2. 申请上传
        let initParams: [String: Any] = [
            "md5": h.md5, "sha256": h.sha256, "size": data.count,
            "mime": mime, "filename": filename, "accept_put": true,
        ]
        let initR = try await Rpc.shared.call("media.uploadInit", initParams, token: Prefs.token)
        let uploadID = initR.firstString("upload_id")
        let putURL = initR.firstString("put_url", "upload_url")

        // 2b. 服务端给了直传地址：一次 PUT 完事
        if !putURL.isEmpty, let url = URL(string: putURL) {
            var req = URLRequest(url: url)
            req.httpMethod = "PUT"
            req.timeoutInterval = 120
            req.setValue(mime, forHTTPHeaderField: "Content-Type")
            if let headers = initR["put_headers"] as? [String: String] {
                for (k, v) in headers { req.setValue(v, forHTTPHeaderField: k) }
            }
            _ = try await URLSession.shared.ocUpload(req, from: data)
            progress?(1)
            let done = try await Rpc.shared.call("media.uploadComplete",
                                                 ["upload_id": uploadID], token: Prefs.token)
            if let id = mediaID(from: done) { return id }
        }

        guard !uploadID.isEmpty else {
            throw RpcError.malformed("上传初始化没给 upload_id（收到：\(initR.keys.sorted().joined(separator: ", "))）")
        }

        // 3. 分块（256 KB，base64 后约 340 KB）
        let chunkSize = 256 * 1024
        var sent = 0
        while sent < data.count {
            let end = min(sent + chunkSize, data.count)
            let slice = data.subdata(in: sent..<end)
            let r = try await Rpc.shared.call("media.uploadChunk", [
                "upload_id": uploadID,
                "offset": sent,
                "data_b64": slice.base64EncodedString(),
            ], token: Prefs.token)
            let received = r.firstInt("received", "uploaded", "offset")
            sent = received > sent ? received : end
            progress?(Double(sent) / Double(max(1, data.count)))
        }

        // 4. 收尾
        var done = try await Rpc.shared.call("media.uploadComplete",
                                             ["upload_id": uploadID], token: Prefs.token)
        if let id = mediaID(from: done) { return id }
        // 有的服务端 complete 只回 ok，media_id 在 {media:{...}} 或 upload_id 本身
        if let id = Int(uploadID), id > 0 { return id }
        done = try await Rpc.shared.call("media.check",
                                         ["md5": h.md5, "sha256": h.sha256, "size": data.count],
                                         token: Prefs.token)
        if let id = mediaID(from: done) { return id }
        throw RpcError.malformed("上传完成但没拿到 media_id")
    }

    private static func mediaID(from r: [String: Any]) -> Int? {
        let direct = r.firstInt("media_id", "id")
        if direct > 0 { return direct }
        if let media = r.o("media") {
            let id = media.firstInt("media_id", "id")
            if id > 0 { return id }
        }
        return nil
    }

    // MARK: 取地址

    static func mediaLinks(chatID: Int, items: [(mediaID: Int, kind: String)]) async throws -> [MediaLink] {
        guard !items.isEmpty else { return [] }
        let payload: [[String: Any]] = items.map { ["media_id": $0.mediaID, "kind": $0.kind] }
        let r = try await Rpc.shared.call("media.getUrls",
                                          ["chat_id": chatID, "items": payload], token: Prefs.token)
        var raw = r.arr("urls")
        if raw.isEmpty { raw = r.arr("items") }
        var out: [MediaLink] = []
        for item in raw {
            var link = MediaLink()
            link.url = item.firstString("url", "signed_url")
            link.fallback = item.firstString("fallback_url", "fallback")
            link.expiresAt = item.firstInt("expires_at", "expire")
            link.name = item.firstString("filename", "name")
            link.size = item.firstInt("size")
            out.append(link)
        }
        return out
    }

    /// 单条媒体的可用地址：先查缓存，再换签名地址；失败返回空串
    static func mediaURL(chatID: Int, mediaID: Int, kind: String = "orig") async -> String {
        guard mediaID > 0 else { return "" }
        let key = "\(chatID):\(mediaID):\(kind)"
        if let hit = MediaLinkCache.shared.get(key) {
            return hit.url.isEmpty ? hit.fallback : hit.url
        }
        guard let list = try? await mediaLinks(chatID: chatID, items: [(mediaID, kind)]),
              let link = list.first else { return "" }
        MediaLinkCache.shared.put(key, link)
        return link.url.isEmpty ? link.fallback : link.url
    }

    /// 取一批（图片九宫格用），返回与输入同序
    static func mediaURLs(chatID: Int, mediaIDs: [Int], kind: String = "orig") async -> [String] {
        guard !mediaIDs.isEmpty else { return [] }
        var missing: [(Int, String)] = []
        var result = Array(repeating: "", count: mediaIDs.count)
        for (idx, id) in mediaIDs.enumerated() {
            let key = "\(chatID):\(id):\(kind)"
            if let hit = MediaLinkCache.shared.get(key) {
                result[idx] = hit.url.isEmpty ? hit.fallback : hit.url
            } else {
                missing.append((id, kind))
            }
        }
        if !missing.isEmpty,
           let list = try? await mediaLinks(chatID: chatID, items: missing) {
            var cursor = 0
            for (idx, id) in mediaIDs.enumerated() where result[idx].isEmpty {
                guard cursor < list.count else { break }
                let link = list[cursor]
                cursor += 1
                MediaLinkCache.shared.put("\(chatID):\(id):\(kind)", link)
                result[idx] = link.url.isEmpty ? link.fallback : link.url
            }
        }
        return result
    }

    // MARK: 发送

    /// 发图片：压缩到 JPEG 后上传，再发 type=2
    @discardableResult
    static func sendImage(chatID: Int, image: UIImage,
                          progress: ((Double) -> Void)? = nil) async throws -> Message? {
        guard let data = image.jpegData(compressionQuality: 0.82) else {
            throw RpcError.malformed("图片编码失败")
        }
        let id = try await upload(data, mime: "image/jpeg",
                                  filename: "img_\(Int(Date().timeIntervalSince1970)).jpg",
                                  progress: progress)
        return try await sendRich(chatID: chatID, type: 2, body: "", mediaID: id)
    }

    /// 发表情：还是图片消息，但 body 里带 `emoji` 标记，
    /// 客户端认出来后按小尺寸贴纸渲染，不套气泡。
    @discardableResult
    static func sendSticker(chatID: Int, data: Data, size: CGSize,
                            progress: ((Double) -> Void)? = nil) async throws -> Message? {
        let isPNG = data.count > 8 && data[0] == 0x89 && data[1] == 0x50
        let id = try await upload(data, mime: isPNG ? "image/png" : "image/jpeg",
                                  filename: "emoji_\(Int(Date().timeIntervalSince1970)).\(isPNG ? "png" : "jpg")",
                                  progress: progress)
        let w = max(1, Int(size.width.rounded()))
        let h = max(1, Int(size.height.rounded()))
        let body = "{\"emoji\":1,\"w\":\(w),\"h\":\(h)}"
        return try await sendRich(chatID: chatID, type: 2, body: body, mediaID: id,
                                  extra: ["emoji": 1])
    }

    /// 发动图：原样上传 GIF，不做 JPEG 转码，body 里留 gif 标记与尺寸
    @discardableResult
    static func sendGif(chatID: Int, data: Data, size: CGSize,
                        progress: ((Double) -> Void)? = nil) async throws -> Message? {
        let id = try await upload(data, mime: "image/gif",
                                  filename: "gif_\(Int(Date().timeIntervalSince1970)).gif",
                                  progress: progress)
        let w = max(1, Int(size.width.rounded()))
        let h = max(1, Int(size.height.rounded()))
        let body = "{\"gif\":1,\"w\":\(w),\"h\":\(h)}"
        return try await sendRich(chatID: chatID, type: 2, body: body, mediaID: id,
                                  extra: ["gif": 1, "w": w, "h": h])
    }

    /// 发视频：官方客户端用 type=9，body 是
    /// `{"text":"[视频] 文件名","video":{media_id,thumb_media_id,duration_ms,width,height,size,file_name,mime}}`。
    /// 2.3.6 及以前发的是 type=4 资源，别的客户端一律当文件渲染（气泡里只写 “orig · 点击下载并打开”）。
    @discardableResult
    static func sendVideo(chatID: Int, fileURL: URL, size: CGSize, durationMS: Int,
                          progress: ((Double) -> Void)? = nil) async throws -> Message? {
        let data = try Data(contentsOf: fileURL)
        // 文件名一律以 .mp4 结尾：服务端按扩展名 + mime 归类，留 .mov 会掉进「文件」
        var name = fileURL.lastPathComponent
        if name.isEmpty { name = "video_\(Int(Date().timeIntervalSince1970))" }
        if let dot = name.range(of: ".", options: .backwards), dot.lowerBound > name.startIndex {
            name = String(name[..<dot.lowerBound])
        }
        name += ".mp4"

        let id = try await upload(data, mime: "video/mp4", filename: name, progress: progress)

        // 首帧缩略图跟着一起传：官方客户端靠 thumb_media_id 画气泡，
        // 没有它就只剩一个文件图标。传失败不影响视频本身。
        var thumbID = 0
        if let frame = VideoTool.thumbnail(url: fileURL, maxSide: 720),
           let jpeg = frame.jpegData(compressionQuality: 0.72) {
            thumbID = (try? await upload(jpeg, mime: "image/jpeg",
                                         filename: "thumb_\(Int(Date().timeIntervalSince1970)).jpg")) ?? 0
        }

        let w = max(1, Int(size.width.rounded()))
        let h = max(1, Int(size.height.rounded()))
        var video: [String: Any] = [
            "media_id": id,
            "duration_ms": max(0, durationMS),
            "width": w,
            "height": h,
            "size": data.count,
            "file_name": name,
            "mime": "video/mp4",
        ]
        if thumbID > 0 { video["thumb_media_id"] = thumbID }
        let payload: [String: Any] = ["text": "[视频] \(name)", "video": video]
        let body = (try? JSONSerialization.data(withJSONObject: payload))
            .flatMap { String(data: $0, encoding: .utf8) } ?? "[视频] \(name)"
        return try await sendRich(chatID: chatID, type: 9, body: body, mediaID: id,
                                  durationMS: max(0, durationMS),
                                  extra: ["w": w, "h": h])
    }

    /// 发文件：type=4，body 是文件名
    @discardableResult
    static func sendFile(chatID: Int, fileURL: URL,
                         progress: ((Double) -> Void)? = nil) async throws -> Message? {
        let scoped = fileURL.startAccessingSecurityScopedResource()
        defer { if scoped { fileURL.stopAccessingSecurityScopedResource() } }
        let data = try Data(contentsOf: fileURL)
        let name = fileURL.lastPathComponent
        let mime = mimeType(for: fileURL.pathExtension)
        let id = try await upload(data, mime: mime, filename: name, progress: progress)
        return try await sendRich(chatID: chatID, type: 4, body: name, mediaID: id)
    }

    /// 发语音：type=3，body 是 `{"voice_text":""}`，时长放 extra
    @discardableResult
    static func sendVoice(chatID: Int, fileURL: URL, durationMS: Int) async throws -> Message? {
        let data = try Data(contentsOf: fileURL)
        let id = try await upload(data, mime: "audio/mp4",
                                  filename: "voice_\(Int(Date().timeIntervalSince1970)).m4a")
        let body = "{\"voice_text\":\"\"}"
        return try await sendRich(chatID: chatID, type: 3, body: body,
                                  mediaID: id, durationMS: durationMS)
    }

    static func mimeType(for ext: String) -> String {
        switch ext.lowercased() {
        case "jpg", "jpeg": return "image/jpeg"
        case "png": return "image/png"
        case "gif": return "image/gif"
        case "heic": return "image/heic"
        case "mp4", "m4v": return "video/mp4"
        case "m4a": return "audio/mp4"
        case "mp3": return "audio/mpeg"
        case "pdf": return "application/pdf"
        case "zip": return "application/zip"
        case "txt", "md": return "text/plain"
        case "json": return "application/json"
        default: return "application/octet-stream"
        }
    }
}
