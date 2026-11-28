import Foundation
import SwiftUI

struct UserProfile {
    var uid: Int = 0
    var username: String = ""
    var nickname: String = ""
    var avatar: String = ""
    var signature: String = ""
    var email: String = ""
    var title: String = ""
    var reputation: Int = 0
    var coins: Int = 0

    var display: String { nickname.isEmpty ? (username.isEmpty ? "用户\(uid)" : username) : nickname }

    var initials: String {
        let text = display
        return text.isEmpty ? "?" : String(text.prefix(1))
    }

    var tint: Color { Palette.forID(uid) }

    static func from(_ raw: [String: Any]) -> UserProfile {
        var u = UserProfile()
        u.uid = raw.firstInt("uid", "user_id", "id")
        u.username = raw.firstString("username")
        u.nickname = raw.firstString("display_name", "nickname", "name")
        u.avatar = raw.firstString("avatar_url", "avatar")
        u.signature = raw.firstString("signature", "bio")
        u.email = raw.firstString("email", "bound_email")
        u.title = raw.firstString("user_title", "title")
        u.reputation = raw.firstInt("reputation_score", "reputation")
        u.coins = raw.firstInt("coin_balance", "coins")
        return u
    }
}

struct Dialog: Identifiable, Equatable {
    var chatID: Int
    var type: Int            // 1 私聊 / 2 群聊
    var title: String
    var avatar: String
    var preview: String
    var activity: Date
    var unread: Int
    var mentions: Int
    var pinned: Bool
    var topSeq: Int
    var peerID: Int
    var memberCount: Int

    var id: Int { chatID }
    var isGroup: Bool { type == 2 }
    var initials: String { title.isEmpty ? "#" : String(title.prefix(1)) }
    var tint: Color { Palette.forID(chatID) }

    static func from(_ raw: [String: Any]) -> Dialog? {
        let cid = raw.firstInt("chat_id", "id")
        guard cid > 0 else { return nil }
        let ms = jsonDouble(raw["activity_ms"]) ?? jsonDouble(raw["last_msg_at"]) ?? 0
        let kind = raw.firstInt("type", "chat_type")
        return Dialog(chatID: cid,
                      type: kind == 0 ? 1 : kind,
                      title: {
                          let t = raw.firstString("title", "name")
                          return t.isEmpty ? "会话 \(cid)" : t
                      }(),
                      avatar: raw.firstString("avatar_url", "avatar"),
                      preview: sanitize(raw.firstString("last_preview", "preview")),
                      activity: Date(timeIntervalSince1970: ms > 1_000_000_000_000 ? ms / 1000 : ms),
                      unread: raw.i("unread"),
                      mentions: raw.i("mentions"),
                      pinned: raw.b("pinned"),
                      topSeq: raw.firstInt("top_seq", "max_seq"),
                      peerID: raw.firstInt("peer_user_id", "peer_id"),
                      memberCount: raw.firstInt("member_count", "members"))
    }

    private static func sanitize(_ s: String) -> String {
        s.replacingOccurrences(of: "\n", with: " ").trimmingCharacters(in: .whitespacesAndNewlines)
    }
}

struct Friend: Identifiable, Equatable {
    var uid: Int
    var username: String
    var nickname: String
    var remark: String
    var avatar: String
    var online: Bool

    var id: Int { uid }
    var display: String { remark.isEmpty ? (nickname.isEmpty ? username : nickname) : remark }
    var initials: String { display.isEmpty ? "?" : String(display.prefix(1)) }
    var tint: Color { Palette.forID(uid) }

    static func from(_ raw: [String: Any]) -> Friend? {
        let uid = raw.firstInt("uid", "user_id", "id")
        guard uid > 0 else { return nil }
        return Friend(uid: uid,
                      username: raw.firstString("username"),
                      nickname: raw.firstString("nickname", "display_name", "name"),
                      remark: raw.firstString("remark", "alias"),
                      avatar: raw.firstString("avatar_url", "avatar"),
                      online: raw.b("online"))
    }
}

struct Message: Identifiable, Equatable {
    var chatID: Int
    var seq: Int
    var senderID: Int
    var senderName: String
    var senderAvatar: String
    var type: Int
    var body: String
    var mediaID: Int
    var deleted: Bool
    var mine: Bool
    var createdAt: Date
    var durationMS: Int

    var id: String { "\(chatID):\(seq)" }
    var isImage: Bool { type == 2 && mediaID > 0 }
    var isVoice: Bool { type == 3 }
    var isSystem: Bool { type == 6 }

    var voiceSeconds: Int { max(1, durationMS / 1000) }

    var isRedPacket: Bool { type == 5 && !deleted }

    /// 红包消息的 body 是 JSON：{ "text": 标题, "packet_id": "..." }
    var redPacketBody: [String: Any] {
        guard let data = body.data(using: .utf8),
              let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return [:] }
        return obj
    }

    var redPacketID: String {
        (redPacketBody["packet_id"] as? String) ?? ""
    }

    var redPacketTitle: String {
        let t = ((redPacketBody["text"] as? String) ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        return t.isEmpty ? "恭喜发财，大吉大利" : t
    }

    /// 语音消息的 body 是一段 JSON，取里面的转写文本
    var voiceText: String {
        guard let data = body.data(using: .utf8),
              let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return "" }
        return (obj["voice_text"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// 正文其实是 JSON：`{"text":"…","quote":{"from_name":"…","text":"…"}}`。
    /// 之前直接当纯文本显示，聊天里就会出现一整段花括号。
    var rich: [String: Any] {
        guard body.hasPrefix("{"), let data = body.data(using: .utf8),
              let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return [:] }
        return obj
    }

    var quoted: QuoteInfo? {
        for key in ["quote", "reply", "thumb", "reference"] {
            guard let raw = rich[key] as? [String: Any] else { continue }
            let name = raw.firstString("from_name", "name", "nickname")
            let text = raw.firstString("text", "content", "body")
            if name.isEmpty && text.isEmpty { continue }
            return QuoteInfo(name: name,
                             text: text,
                             uid: raw.firstInt("from_uid", "uid", "user_id"))
        }
        return nil
    }

    /// 去掉信封后的可读正文
    var displayText: String {
        let obj = rich
        if let t = obj["text"] as? String, !t.isEmpty { return t }
        if let t = obj["content"] as? String, !t.isEmpty { return t }
        return body
    }

    var previewText: String {
        if deleted { return "[消息已撤回]" }
        switch type {
        case 2: return "[图片]"
        case 3: return voiceText.isEmpty ? "[语音]" : "[语音] \(voiceText)"
        case 4: return "[文件] \(body)"
        case 5: return "[红包]"
        case 6: return displayText
        default:
            if let q = quoted { return "引用 \(q.name)：\(q.text)" }
            return displayText
        }
    }

    static func from(_ raw: [String: Any], chatID: Int, myUID: Int, type chatType: String) -> Message? {
        let seq = raw.firstInt("seq", "message_id", "id")
        guard seq > 0 else { return nil }
        let cid = raw.firstInt("chat_id") == 0 ? chatID : raw.firstInt("chat_id")
        let sender = raw.o("sender") ?? [:]
        let senderID = raw.firstInt("sender_id") == 0
            ? sender.firstInt("uid", "user_id", "id")
            : raw.firstInt("sender_id")
        let created = jsonDouble(raw["created_at"]) ?? jsonDouble(raw["ts"]) ?? 0
        let ext = raw.o("ext") ?? [:]
        let extra = ext.o("extra") ?? [:]
        return Message(chatID: cid,
                       seq: seq,
                       senderID: senderID,
                       senderName: sender.firstString("nickname", "display_name", "username", "name"),
                       senderAvatar: sender.firstString("avatar_url", "avatar"),
                       type: raw.i("type") == 0 ? 1 : raw.i("type"),
                       body: raw.firstString("body", "text"),
                       mediaID: raw.firstInt("media_id", "media"),
                       deleted: raw.b("deleted"),
                       mine: senderID == myUID && myUID > 0,
                       createdAt: Date(timeIntervalSince1970: created > 0 ? (created > 1_000_000_000_000 ? created / 1000 : created) : Date().timeIntervalSince1970),
                       durationMS: extra.firstInt("duration_ms"))
    }
}

struct QuoteInfo: Equatable {
    var name: String
    var text: String
    var uid: Int
}

enum Palette {
    static let colors: [Color] = [
        Color(red: 0.36, green: 0.47, blue: 0.66),
        Color(red: 0.55, green: 0.42, blue: 0.62),
        Color(red: 0.30, green: 0.55, blue: 0.50),
        Color(red: 0.68, green: 0.48, blue: 0.36),
        Color(red: 0.45, green: 0.50, blue: 0.62),
        Color(red: 0.62, green: 0.38, blue: 0.42),
        Color(red: 0.40, green: 0.52, blue: 0.36),
        Color(red: 0.50, green: 0.44, blue: 0.30),
    ]

    static func forID(_ id: Int) -> Color {
        guard !colors.isEmpty else { return .gray }
        return colors[abs(id) % colors.count]
    }
}
