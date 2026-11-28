import Foundation
import SwiftUI

struct UserProfile {
    var uid: Int = 0
    var username: String = ""
    var nickname: String = ""
    var avatar: String = ""
    var signature: String = ""
    var email: String = ""

    var display: String { nickname.isEmpty ? (username.isEmpty ? "用户\(uid)" : username) : nickname }

    var initials: String {
        let text = display
        return text.isEmpty ? "?" : String(text.prefix(1))
    }

    var tint: Color { Palette.forID(uid) }

    static func from(_ raw: [String: Any]) -> UserProfile {
        var u = UserProfile()
        u.uid = (raw["uid"] as? NSNumber)?.intValue ?? (raw["user_id"] as? NSNumber)?.intValue ?? 0
        u.username = raw["username"] as? String ?? ""
        u.nickname = raw["display_name"] as? String ?? (raw["nickname"] as? String ?? "")
        u.avatar = raw["avatar_url"] as? String ?? ""
        u.signature = raw["signature"] as? String ?? (raw["bio"] as? String ?? "")
        u.email = raw["email"] as? String ?? ""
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
        let cid = (raw["chat_id"] as? NSNumber)?.intValue ?? 0
        guard cid > 0 else { return nil }
        let ms = (raw["activity_ms"] as? NSNumber)?.doubleValue ?? 0
        return Dialog(chatID: cid,
                      type: (raw["type"] as? NSNumber)?.intValue ?? 1,
                      title: raw["title"] as? String ?? "会话 \(cid)",
                      avatar: raw["avatar_url"] as? String ?? "",
                      preview: sanitize(raw["last_preview"] as? String ?? ""),
                      activity: Date(timeIntervalSince1970: ms / 1000),
                      unread: (raw["unread"] as? NSNumber)?.intValue ?? 0,
                      mentions: (raw["mentions"] as? NSNumber)?.intValue ?? 0,
                      pinned: raw["pinned"] as? Bool ?? false,
                      topSeq: (raw["top_seq"] as? NSNumber)?.intValue ?? 0,
                      peerID: (raw["peer_user_id"] as? NSNumber)?.intValue ?? 0,
                      memberCount: (raw["member_count"] as? NSNumber)?.intValue ?? 0)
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
        let uid = (raw["uid"] as? NSNumber)?.intValue ?? (raw["user_id"] as? NSNumber)?.intValue ?? 0
        guard uid > 0 else { return nil }
        return Friend(uid: uid,
                      username: raw["username"] as? String ?? "",
                      nickname: raw["nickname"] as? String ?? "",
                      remark: raw["remark"] as? String ?? "",
                      avatar: raw["avatar_url"] as? String ?? "",
                      online: raw["online"] as? Bool ?? false)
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

    var previewText: String {
        if deleted { return "[消息已撤回]" }
        switch type {
        case 2: return "[图片]"
        case 3: return voiceText.isEmpty ? "[语音]" : "[语音] \(voiceText)"
        case 4: return "[文件] \(body)"
        case 5: return "[红包]"
        case 6: return body
        default: return body
        }
    }

    static func from(_ raw: [String: Any], chatID: Int, myUID: Int, type chatType: String) -> Message? {
        let seq = (raw["seq"] as? NSNumber)?.intValue ?? 0
        guard seq > 0 else { return nil }
        let cid = (raw["chat_id"] as? NSNumber)?.intValue ?? chatID
        let sender = (raw["sender"] as? [String: Any]) ?? [:]
        let senderID = (raw["sender_id"] as? NSNumber)?.intValue
            ?? (sender["uid"] as? NSNumber)?.intValue ?? 0
        let created = (raw["created_at"] as? NSNumber)?.doubleValue
            ?? (raw["ts"] as? NSNumber)?.doubleValue ?? 0
        let ext = raw["ext"] as? [String: Any] ?? [:]
        let extra = ext["extra"] as? [String: Any] ?? [:]
        return Message(chatID: cid,
                       seq: seq,
                       senderID: senderID,
                       senderName: sender["nickname"] as? String ?? sender["username"] as? String ?? "",
                       senderAvatar: sender["avatar_url"] as? String ?? "",
                       type: (raw["type"] as? NSNumber)?.intValue ?? 1,
                       body: raw["body"] as? String ?? "",
                       mediaID: (raw["media_id"] as? NSNumber)?.intValue ?? 0,
                       deleted: raw["deleted"] as? Bool ?? false,
                       mine: senderID == myUID && myUID > 0,
                       createdAt: Date(timeIntervalSince1970: created > 0 ? created / 1000 : Date().timeIntervalSince1970),
                       durationMS: (extra["duration_ms"] as? NSNumber)?.intValue ?? 0)
    }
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
