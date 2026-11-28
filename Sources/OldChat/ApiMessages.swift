import Foundation

// MARK: - 消息：搜索 / 文件 / 富类型发送 / 转发

extension Api {

    /// 轮询用：只要 anchor 之后的新消息
    static func newer(chatID: Int, after seq: Int, limit: Int = 40) async throws -> [Message] {
        var params: [String: Any] = ["chat_id": chatID, "dir": "after", "limit": limit]
        if seq > 0 { params["anchor_seq"] = seq }
        let r = try await Rpc.shared.call("messages.getHistory", params, token: Prefs.token)
        let users = r.arr("users")
        var profiles: [Int: [String: Any]] = [:]
        for u in users {
            let uid = u.firstInt("uid", "user_id")
            if uid > 0 { profiles[uid] = u }
        }
        var list = r.arr("messages")
        if list.isEmpty { list = r.arr("items") }
        var out: [Message] = []
        for raw in list {
            var item = raw
            let sid = item.firstInt("sender_id")
            if item["sender"] == nil, sid > 0, let p = profiles[sid] { item["sender"] = p }
            if let m = Message.from(item, chatID: chatID, myUID: Prefs.uid, type: "group") {
                if seq == 0 || m.seq > seq { out.append(m) }
            }
        }
        return out.sorted { $0.seq < $1.seq }
    }

    /// 会话内搜索。服务端返回的 messages 里通常已带 sender
    static func searchMessages(chatID: Int, keyword: String,
                               beforeSeq: Int = 0, limit: Int = 30) async throws -> [Message] {
        var params: [String: Any] = ["chat_id": chatID, "keyword": keyword, "limit": limit]
        if beforeSeq > 0 { params["before_seq"] = beforeSeq }
        let r = try await Rpc.shared.call("messages.search", params, token: Prefs.token)
        var list = r.arr("messages")
        if list.isEmpty { list = r.arr("items") }
        if list.isEmpty { list = r.arr("results") }
        let users = r.arr("users")
        var profiles: [Int: [String: Any]] = [:]
        for u in users {
            let uid = u.firstInt("uid", "user_id")
            if uid > 0 { profiles[uid] = u }
        }
        var out: [Message] = []
        for raw in list {
            var item = raw
            let sid = item.firstInt("sender_id")
            if item["sender"] == nil, sid > 0, let p = profiles[sid] { item["sender"] = p }
            if let m = Message.from(item, chatID: chatID, myUID: Prefs.uid, type: "group") {
                out.append(m)
            }
        }
        return out.sorted { $0.seq > $1.seq }
    }

    static func chatFiles(chatID: Int, beforeSeq: Int = 0, limit: Int = 50) async throws -> [ChatFile] {
        var params: [String: Any] = ["chat_id": chatID, "limit": limit]
        if beforeSeq > 0 { params["before_seq"] = beforeSeq }
        let r = try await Rpc.shared.call("messages.listFiles", params, token: Prefs.token)
        var list = r.arr("files")
        if list.isEmpty { list = r.arr("items") }
        if list.isEmpty { list = r.arr("messages") }
        return list.compactMap { ChatFile.from($0) }
    }

    /// 统一发送入口：文本 / 图片 / 语音 / 文件 / 转发
    static func sendRich(chatID: Int, type: Int, body: String,
                         mediaID: Int = 0, mentions: [Int] = [],
                         durationMS: Int = 0, forwardMediaIDs: [Int] = [],
                         extra: [String: Any] = [:]) async throws -> Message? {
        var params: [String: Any] = [
            "chat_id": chatID,
            "random_id": Int.random(in: 1...Int(Int32.max)),
            "type": type,
            "body": body,
        ]
        if mediaID > 0 { params["media_id"] = mediaID }
        if !mentions.isEmpty { params["mentions"] = mentions }
        if !forwardMediaIDs.isEmpty { params["forward_media_ids"] = forwardMediaIDs }
        var merged = extra
        if durationMS > 0 { merged["duration_ms"] = durationMS }
        if !merged.isEmpty { params["extra"] = merged }
        let r = try await Rpc.shared.call("messages.send", params, token: Prefs.token)
        let raw = r.o("message") ?? r
        if raw.firstInt("seq", "message_id", "id") == 0 { return nil }
        return Message.from(raw, chatID: chatID, myUID: Prefs.uid, type: "group")
    }

    /// 转发到多个会话：文本直接复制，媒体用 forward_media_ids 让服务端引用原文件
    static func forward(_ message: Message, to chatIDs: [Int]) async throws -> Int {
        var ok = 0
        for chatID in chatIDs {
            do {
                if message.mediaID > 0 {
                    _ = try await sendRich(chatID: chatID, type: message.type,
                                           body: message.body, mentions: [],
                                           durationMS: message.durationMS,
                                           forwardMediaIDs: [message.mediaID])
                } else if message.type == 1 || message.type == 6 {
                    _ = try await sendRich(chatID: chatID, type: 1, body: message.body)
                } else if message.type == 5 {
                    // 红包不转发，跳过
                    continue
                } else {
                    _ = try await sendRich(chatID: chatID, type: message.type, body: message.body)
                }
                ok += 1
            } catch {
                continue
            }
        }
        return ok
    }

    /// 合并转发：把若干条消息打成一个 `[[OC_FWD_V1]]` 包，作为一条 text 发出去。
    /// 官方 APK 就是这么存的，接收端会渲染成「聊天记录」卡片。
    static func forwardMerged(bundle: ForwardBundle, to chatIDs: [Int]) async throws -> Int {
        let body = bundle.encoded()
        var ok = 0
        for chatID in chatIDs {
            do {
                _ = try await sendRich(chatID: chatID, type: 1, body: body)
                ok += 1
            } catch {
                continue
            }
        }
        return ok
    }

    /// 精确已读：把 max_seq 提到指定值，而不是永远用 Int64.max
    static func markRead(chatID: Int, maxSeq: Int) async {
        _ = try? await Rpc.shared.call("messages.read",
                                       ["chat_id": chatID, "max_seq": maxSeq], token: Prefs.token)
    }
}
