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
    /// 1.0.40 起 `users.profile` 直接告诉你关系，不用再拿 friends.list 比对
    var isFriend: Bool = false
    var isSelf: Bool = false
    var checkedInToday: Bool = false
    var scratchLeft: Int = 0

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
        u.isFriend = raw.b("is_friend")
        u.checkedInToday = raw.b("checked_in_today")
        u.scratchLeft = raw.firstInt("scratch_remaining", "scratch_left")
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
    /// 1.0.40 新增：免打扰 / 折叠 / 对方已读到哪 / 群是否开启入群审批
    var muted: Bool = false
    var muteUntil: Int = 0
    var folded: Bool = false
    var outboxReadSeq: Int = 0
    var joinApproval: Bool = false

    var id: Int { chatID }
    var isGroup: Bool { type == 2 }
    /// 免打扰是否仍在生效：mute_until = 0 表示永久
    var isMuted: Bool {
        guard muted else { return false }
        if muteUntil <= 0 { return true }
        let ms = muteUntil > 1_000_000_000_000 ? muteUntil / 1000 : muteUntil
        return Date().timeIntervalSince1970 < Double(ms)
    }
    /// 列表用：服务端没给标题时不硬造名字，交给详情页补
    var displayTitle: String { title.isEmpty ? "会话 \(chatID)" : title }
    var initials: String { displayTitle.isEmpty ? "#" : String(displayTitle.prefix(1)) }
    var tint: Color { Palette.forID(chatID) }

    static func from(_ raw: [String: Any]) -> Dialog? {
        let cid = raw.firstInt("chat_id", "id")
        guard cid > 0 else { return nil }
        let ms = jsonDouble(raw["activity_ms"]) ?? jsonDouble(raw["last_msg_at"]) ?? 0
        let kind = raw.firstInt("type", "chat_type")
        // 1.0.40 把免打扰/折叠拍平进了会话项，也可能包在 dialog_settings 里
        let settings = raw.o("dialog_settings") ?? [:]
        return Dialog(chatID: cid,
                      type: kind == 0 ? 1 : kind,
                      title: raw.firstString("title", "name"),
                      avatar: raw.firstString("avatar_url", "avatar"),
                      preview: TextPreview.of(raw.firstString("last_preview", "preview")),
                      activity: Date(timeIntervalSince1970: ms > 1_000_000_000_000 ? ms / 1000 : ms),
                      unread: raw.i("unread"),
                      mentions: raw.i("mentions"),
                      pinned: raw.b("pinned"),
                      topSeq: raw.firstInt("top_seq", "max_seq"),
                      peerID: raw.firstInt("peer_user_id", "peer_uid", "peer_id"),
                      memberCount: raw.firstInt("member_count", "members"),
                      muted: raw.b("muted") || settings.b("muted"),
                      muteUntil: raw.firstInt("mute_until") != 0 ? raw.firstInt("mute_until") : settings.firstInt("mute_until"),
                      folded: raw.b("folded") || settings.b("folded"),
                      outboxReadSeq: raw.firstInt("outbox_read_seq", "read_seq"),
                      joinApproval: raw.b("join_approval"))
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
        // friends.list 的一项形如
        // {"user":{"user_id":10001,"nickname":"…","avatar_url":"ocmedia://pub/53/orig"},
        //  "chat_id":9,"remark":"…","is_online":true}
        // 老版本是扁平结构，两种都认；之前只读顶层 uid，导致好友列表恒为 0。
        let user = raw.o("user") ?? [:]
        var uid = user.firstInt("uid", "user_id", "id")
        if uid == 0 { uid = raw.firstInt("uid", "user_id", "friend_user_id", "id") }
        guard uid > 0 else { return nil }
        let nickname = user.firstString("nickname", "display_name", "name")
        let avatar = user.firstString("avatar_url", "avatar")
        return Friend(uid: uid,
                      username: user.firstString("username").isEmpty ? raw.firstString("username") : user.firstString("username"),
                      nickname: nickname.isEmpty ? raw.firstString("nickname", "display_name", "name") : nickname,
                      remark: raw.firstString("remark", "remark_name", "alias"),
                      avatar: avatar.isEmpty ? raw.firstString("avatar_url", "avatar") : avatar,
                      online: raw.b("is_online") || user.b("is_online") || raw.b("online"))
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
    /// 表情贴纸：也是图片消息，body 里带 `{"emoji":1}`，按无气泡的小图渲染
    var isSticker: Bool {
        guard isImage else { return false }
        if rich.firstInt("emoji") == 1 || rich.firstString("kind") == "emoji" { return true }
        return StickerMarks.has(mediaID)
    }
    var isVoice: Bool { type == 3 }
    var isSystem: Bool { type == 6 }

    /// 视频：官方客户端是 type=9，body 里带 `video` 对象；
    /// 老版本 / 本客户端 2.3.6 及以前发的是 type=4 资源，按扩展名认。
    var isVideo: Bool {
        guard !deleted, mediaID > 0 else { return false }
        if type == 9 { return true }
        guard type == 4 else { return false }
        if durationMS > 0 { return true }
        let name = body.lowercased()
        return name.hasSuffix(".mp4") || name.hasSuffix(".mov")
            || name.hasSuffix(".m4v") || name.hasSuffix(".qt")
    }

    /// body 里的 `video` 对象：media_id / thumb_media_id / duration_ms / width / height / file_name
    var videoBody: [String: Any] {
        (rich["video"] as? [String: Any]) ?? [:]
    }

    /// 官方客户端会顺手传一张首帧缩略图，有它就不用为了封面把整段视频拉下来
    var videoThumbMediaID: Int { videoBody.firstInt("thumb_media_id") }

    var videoSize: CGSize? {
        let w = videoBody.firstInt("w", "width")
        let h = videoBody.firstInt("h", "height")
        guard w > 0, h > 0 else { return nil }
        return CGSize(width: w, height: h)
    }

    /// 视频文件名（兼容 body 是 JSON 的写法）
    var videoName: String {
        let trimmed = body.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.hasPrefix("{"), let data = trimmed.data(using: .utf8),
           let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] {
            if let video = obj["video"] as? [String: Any] {
                let name = video.firstString("file_name", "filename", "name")
                if !name.isEmpty { return name }
            }
            let name = obj.firstString("name", "filename", "file")
            if !name.isEmpty { return name }
            // 官方只留了一句 "[视频] xxx.mp4"
            if let text = obj["text"] as? String, !text.isEmpty {
                return text.replacingOccurrences(of: "[视频]", with: "")
                    .trimmingCharacters(in: .whitespacesAndNewlines)
            }
        }
        return trimmed
    }

    var videoSecondsText: String {
        let total = max(0, durationMS / 1000)
        return String(format: "%d:%02d", total / 60, total % 60)
    }

    /// 动图：图片消息，body 里带 gif 标记，或文件名是 .gif
    var isGif: Bool {
        guard isImage, !isSticker else { return false }
        if rich.firstInt("gif") == 1 || rich.firstString("kind") == "gif" { return true }
        let lower = body.lowercased()
        return lower.contains(".gif") || lower.contains("\"gif\"")
    }

    var voiceSeconds: Int { max(1, durationMS / 1000) }

    var isRedPacket: Bool { type == 5 && !deleted }

    /// 引用信封里 `type` 用的是字符串，和官方客户端的 msgType 一致
    var quoteTypeName: String {
        switch type {
        case 2: return "image"
        case 3: return "voice"
        case 4: return "resource"
        case 5: return "red_packet"
        case 6: return "system"
        case 7: return "card"
        case 9: return "video"
        default: return "text"
        }
    }

    // MARK: - 名片（1.0.40 新增 type=7）

    /// body 形如 `{"card":{"kind":"user","id":"10001","ncuid":"…","name":"…"}}`
    var card: CardInfo? {
        guard type == 7, !deleted else { return nil }
        let inner = rich["card"] as? [String: Any] ?? rich
        let kind = inner.firstString("kind", "type").lowercased()
        var id = inner.firstInt("id", "user_id", "chat_id", "uid")
        if id == 0 { id = Int(inner.firstString("id", "user_id", "chat_id")) ?? 0 }
        let name = inner.firstString("name", "display_name", "nickname", "title")
        // 没有 kind 也没有 id 的，说明不是名片，别硬渲染
        guard !kind.isEmpty || id > 0 || !name.isEmpty else { return nil }
        return CardInfo(kind: kind.isEmpty ? "user" : kind,
                        id: id,
                        ncuid: inner.firstString("ncuid", "uid_code"),
                        name: name,
                        avatar: inner.firstString("avatar", "avatar_url"),
                        title: inner.firstString("title", "user_title"),
                        subtitle: inner.firstString("subtitle"),
                        memberCount: inner.firstInt("member_count"))
    }

    var isCard: Bool { card != nil }

    /// 图片原始尺寸：服务端从 1.0.40 起在 ext.extra 里给 w/h，用来在下载前占位
    var imageSize: CGSize? {
        let extra = (rich["ext"] as? [String: Any]).flatMap { $0["extra"] as? [String: Any] } ?? [:]
        let w = extra.firstInt("w", "width")
        let h = extra.firstInt("h", "height")
        guard w > 0, h > 0 else { return nil }
        return CGSize(width: w, height: h)
    }

    /// @ 了哪些人
    var mentions: [Int] {
        guard let ext = rich["ext"] as? [String: Any],
              let list = ext["mentions"] as? [Any] else { return [] }
        return list.compactMap { item -> Int? in
            if let n = item as? Int { return n }
            if let n = item as? NSNumber { return n.intValue }
            if let s = item as? String { return Int(s) }
            return nil
        }
    }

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
            var text = TextClean.of(raw.firstString("text", "content", "body"))
            var qtype = raw.firstString("type", "msg_type").lowercased()
            if qtype.isEmpty { qtype = "text" }
            // 引用图片/语音时服务端常常把 text 留空，按类型补个占位，
            // 否则引用框里会显示成「原消息内容已不可用」
            if text.isEmpty { text = QuoteInfo.placeholder(type: qtype, raw: raw) }
            if name.isEmpty && text.isEmpty { continue }
            // 官方信封里带 `id: "chat_id:seq"`，没有的话用 chat_id + seq 自己拼，
            // 少一个字段就永远点不回原消息（安卓端也有这个兜底）。
            var qid = raw.firstString("id", "msg_id", "message_id")
            if qid.isEmpty {
                let qseq = raw.firstInt("seq")
                if qseq > 0 {
                    let cid = raw.firstInt("chat_id", "chat")
                    qid = "\(cid > 0 ? cid : chatID):\(qseq)"
                }
            }
            return QuoteInfo(name: name,
                             text: text,
                             uid: raw.firstInt("from_uid", "uid", "user_id"),
                             id: qid,
                             type: qtype)
        }
        return nil
    }

    /// 去掉信封后的可读正文
    var displayText: String {
        let obj = rich
        if let t = obj["text"] as? String, !t.isEmpty { return TextClean.of(t) }
        if let t = obj["content"] as? String, !t.isEmpty { return TextClean.of(t) }
        return TextClean.of(body)
    }

    /// 转发聊天记录：body 是 `[[OC_FWD_V1]]{"title":"…","items":[…]}`（官方 APK 的打包格式）
    var forward: ForwardBundle? { ForwardBundle.parse(body) }
    var isForward: Bool { forward != nil }

    var previewText: String {
        if deleted { return "[消息已撤回]" }
        if let f = forward { return f.previewLine }
        switch type {
        case 2: return isGif ? "[动图]" : "[图片]"
        case 3: return voiceText.isEmpty ? "[语音]" : "[语音] \(voiceText)"
        case 4: return isVideo ? "[视频]" : "[文件] \(body)"
        case 5: return "[红包]"
        case 6: return displayText
        case 7: return card.map { "[名片] \($0.name)" } ?? "[名片]"
        case 9: return "[视频]"
        default:
            if let q = quoted { return "引用 \(q.name)：\(q.text)" }
            return displayText
        }
    }

    static func from(_ raw: [String: Any], chatID: Int, myUID: Int, type chatType: String) -> Message? {
        var seq = raw.firstInt("seq", "message_id", "id")
        // 有的接口把主键给成 `src`/`id` 字符串："1:4352"（chat_id:seq）
        if seq == 0 {
            for key in ["src", "id", "msg_id"] {
                let text = jsonString(raw[key])
                if let tail = text.split(separator: ":").last, let n = Int(tail) { seq = n; break }
            }
        }
        guard seq > 0 else { return nil }
        let cid = raw.firstInt("chat_id") == 0 ? chatID : raw.firstInt("chat_id")
        let senderObj = raw.o("sender") ?? [:]
        let senderText = jsonString(raw["sender"])
        var senderID = raw.firstInt("sender_id", "from_uid")
        if senderID == 0 { senderID = senderObj.firstInt("uid", "user_id", "id") }
        var senderName = senderObj.firstString("nickname", "display_name", "username", "name")
        if senderName.isEmpty { senderName = senderText }
        if senderName.isEmpty { senderName = raw.firstString("sender_name", "from_name") }
        var senderAvatar = senderObj.firstString("avatar_url", "avatar")
        if senderAvatar.isEmpty { senderAvatar = raw.firstString("avatar", "from_avatar", "sender_avatar") }
        let created = jsonDouble(raw["created_at"]) ?? jsonDouble(raw["time"])
            ?? jsonDouble(raw["ts"]) ?? jsonDouble(raw["timestamp"]) ?? 0
        let ext = raw.o("ext") ?? [:]
        let extra = ext.o("extra") ?? [:]
        // type 有时是数字（1/2/3…），有时是字符串（text/image/voice…）
        var kind = raw.i("type")
        if kind == 0 {
            switch raw.firstString("msg_type", "message_type").lowercased() {
            case "text": kind = 1
            case "image", "photo": kind = 2
            case "voice", "audio": kind = 3
            case "resource", "file": kind = 4
            case "red_packet", "redpacket": kind = 5
            case "system": kind = 6
            case "card": kind = 7
            case "video": kind = 9
            case "forward", "forward_v2": kind = 1
            default: kind = 1
            }
        }
        let bodyText = raw.firstString("body", "text")
        // 官方视频消息（type=9）的 media_id / 时长 / 尺寸只写在 body 的 video 对象里，
        // 顶层可能只有 media_id。这里先把 video 对象拆出来，缺什么补什么。
        let videoInfo: [String: Any] = {
            guard kind == 9, bodyText.hasPrefix("{"), let data = bodyText.data(using: .utf8),
                  let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                  let video = obj["video"] as? [String: Any] else { return [:] }
            return video
        }()
        var media = raw.firstInt("media_id", "media")
        if media == 0 { media = videoInfo.firstInt("media_id") }
        var duration = extra.firstInt("duration_ms", "duration")
        if duration == 0 { duration = videoInfo.firstInt("duration_ms") }
        return Message(chatID: cid,
                       seq: seq,
                       senderID: senderID,
                       senderName: senderName,
                       senderAvatar: senderAvatar,
                       type: kind,
                       body: bodyText,
                       mediaID: media,
                       deleted: raw.b("deleted") || raw.firstString("msg_type") == "recall",
                       mine: senderID == myUID && myUID > 0,
                       createdAt: Date(timeIntervalSince1970: created > 0 ? (created > 1_000_000_000_000 ? created / 1000 : created) : Date().timeIntervalSince1970),
                       durationMS: duration)
    }
}

/// 名片消息（type=7）。官方 `ChatModels.extractCard()` 的字段集合。
struct CardInfo: Equatable, Identifiable {
    /// user / group
    var kind: String
    var id: Int
    var ncuid: String
    var name: String
    var avatar: String
    var title: String
    var subtitle: String
    var memberCount: Int

    var isGroup: Bool { kind == "group" }
    var display: String { name.isEmpty ? (isGroup ? "群聊" : "用户") : name }
}

struct QuoteInfo: Equatable {
    var name: String
    var text: String
    var uid: Int
    /// 被引用消息的 id（`chat_id:seq`），官方客户端会带上，服务端按它做跳转
    var id: String = ""
    /// 被引用消息的类型：text / image / voice / resource / red_packet / system
    var type: String = "text"

    /// 被引用消息在本会话里的 seq（`chat:seq` 的尾段，也兼容纯数字）
    var seq: Int? {
        if let n = Int(id.trimmingCharacters(in: .whitespaces)) { return n }
        if let tail = id.split(separator: ":").last, let n = Int(tail) { return n }
        return nil
    }

    var symbol: String {
        switch type {
        case "image": return "photo"
        case "voice": return "waveform"
        case "resource": return "doc"
        case "red_packet": return "gift"
        case "card": return "person.crop.square"
        case "video": return "video"
        case "system": return "info.circle"
        default: return "text.quote"
        }
    }

    /// 引用里没有文字时按类型补的说明。图片、语音、红包这些本来就没有正文，
    /// 空着会被渲染成「原消息内容已不可用」，看着像消息丢了。
    static func placeholder(type: String, raw: [String: Any] = [:]) -> String {
        switch type {
        case "image":
            return raw.firstInt("gif") == 1 ? "[动图]" : "[图片]"
        case "voice":
            return "[语音]"
        case "red_packet":
            return "[红包]"
        case "card":
            return "[名片]"
        case "video":
            return "[视频]"
        case "system":
            return "[系统消息]"
        case "resource":
            let name = raw.firstString("filename", "file_name", "name")
            let lower = name.lowercased()
            if lower.hasSuffix(".mp4") || lower.hasSuffix(".mov")
                || lower.hasSuffix(".m4v") || lower.hasSuffix(".qt") { return "[视频]" }
            return name.isEmpty ? "[文件]" : "[文件] \(name)"
        default:
            return ""
        }
    }
}

/// 有些输入法（尤其三方中文键盘）会把还没上屏的组合文本写成 U+FFFC，
/// 显示出来就是一个 ￼ 空框；零宽空格/零宽不换行空格同理。
/// 发送前和渲染前都清一遍，别让每条消息尾巴挂个小方块。
enum TextClean {
    static func of(_ text: String) -> String {
        guard text.contains("\u{FFFC}") || text.contains("\u{200B}") || text.contains("\u{FEFF}") else {
            return text
        }
        return text
            .replacingOccurrences(of: "\u{FFFC}", with: "")
            .replacingOccurrences(of: "\u{200B}", with: "")
            .replacingOccurrences(of: "\u{FEFF}", with: "")
    }
}

/// 引用消息的信封，严格对齐官方安卓端的构造（ChatPage 发送前的 mQuoteDraft 分支）：
/// `{"v":2,"text":"正文","quote":{"id":"chat:seq","from_uid":"uid","from_name":"名字","type":"text","text":"被引用的内容"}}`
/// 少了 `v` / `id` / `type`，或在 `from_uid` 里塞数字，服务端都会当成非法结构丢掉。
enum Rich {
    static func encode(text: String, quote: QuoteInfo?) -> String {
        guard let q = quote, !(q.name.isEmpty && q.text.isEmpty) else { return text }
        var quoteObj: [String: Any] = [:]
        if !q.id.isEmpty { quoteObj["id"] = q.id }
        if q.uid > 0 { quoteObj["from_uid"] = String(q.uid) }
        quoteObj["from_name"] = q.name
        quoteObj["type"] = q.type
        // 图片这类没有正文的，别发空串：服务端认不出来，接收端只能显示“不可用”
        let quoteText = q.text.isEmpty ? QuoteInfo.placeholder(type: q.type) : q.text
        quoteObj["text"] = quoteText.isEmpty ? q.text : quoteText
        let obj: [String: Any] = ["v": 2, "text": text, "quote": quoteObj]
        guard let data = try? JSONSerialization.data(withJSONObject: obj), 
              let out = String(data: data, encoding: .utf8) else { return text }
        return out
    }
}

// MARK: - 正文清洗 / 转发包

/// 会话列表的 last_preview 可能是纯文本、引用 JSON，也可能是转发包，
/// 直接显示会把一整段 JSON 摊在列表里。
enum TextPreview {
    static func of(_ raw: String) -> String {
        let text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return "" }
        if text.hasPrefix("[[OC_FWD_V1]]") {
            if let f = ForwardBundle.parse(text) { return f.previewLine }
            return "[聊天记录]"
        }
        guard text.hasPrefix("{"), let data = text.data(using: .utf8),
              let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            return oneLine(text)
        }
        if obj["forward_v2"] != nil || obj["forward"] != nil { return "[聊天记录]" }
        if let quote = obj["quote"] as? [String: Any] {
            let inner = jsonString(quote["text"]).trimmingCharacters(in: .whitespacesAndNewlines)
            let body = jsonString(obj["text"]).isEmpty ? jsonString(obj["body"]) : jsonString(obj["text"])
            if inner.isEmpty { return oneLine(body).isEmpty ? "[引用消息]" : oneLine(body) }
            return oneLine("[引用] " + inner)
        }
        let body = jsonString(obj["text"]).isEmpty ? jsonString(obj["body"]) : jsonString(obj["text"])
        if !body.isEmpty { return oneLine(body) }
        return "[消息]"
    }

    static func oneLine(_ text: String) -> String {
        text.replacingOccurrences(of: "\r", with: " ")
            .replacingOccurrences(of: "\n", with: " ")
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }
}

struct ForwardItem: Identifiable, Equatable {
    var id: String = UUID().uuidString
    var src: String = ""
    var sender: String = ""
    var avatar: String = ""
    var time: Date = Date()
    var type: String = "text"
    var body: String = ""
    var mediaID: Int = 0
    var mediaURL: String = ""
    var durationMS: Int = 0

    /// 条目正文本身也可能是引用 JSON
    var displayText: String {
        let clean = body.trimmingCharacters(in: .whitespacesAndNewlines)
        guard clean.hasPrefix("{"), let data = clean.data(using: .utf8),
              let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return clean }
        if let t = obj["text"] as? String, !t.isEmpty { return t }
        if let b = obj["body"] as? String, !b.isEmpty { return b }
        return clean
    }

    var summary: String {
        switch type.lowercased() {
        case "image", "photo": return "[图片]"
        case "voice", "audio": return "[语音]"
        case "video": return "[视频]"
        case "resource", "file": return "[文件] " + displayText
        default:
            let t = displayText
            return t.isEmpty ? "[消息]" : t
        }
    }

    static func from(_ raw: [String: Any]) -> ForwardItem? {
        var item = ForwardItem()
        item.id = UUID().uuidString
        item.src = raw.firstString("src", "id")
        item.sender = raw.firstString("sender", "sender_name", "name")
        item.avatar = raw.firstString("avatar", "avatar_url")
        let ms = jsonDouble(raw["time"]) ?? jsonDouble(raw["created_at"]) ?? 0
        item.time = Date(timeIntervalSince1970: ms > 1_000_000_000_000 ? ms / 1000 : ms)
        item.type = raw.firstString("type", "msg_type").isEmpty ? "text" : raw.firstString("type", "msg_type")
        item.body = raw.firstString("body", "text")
        item.mediaID = raw.firstInt("media_id", "media")
        item.mediaURL = raw.firstString("media_url", "url")
        item.durationMS = raw.firstInt("duration_ms", "duration")
        return item
    }

    /// 序列化回服务端认识的格式
    func toJSON() -> [String: Any] {
        var out: [String: Any] = [
            "src": src,
            "sender": sender,
            "avatar": avatar,
            "time": Int(time.timeIntervalSince1970 * 1000),
            "type": type,
            "body": body,
        ]
        if mediaID > 0 { out["media_id"] = mediaID }
        if !mediaURL.isEmpty { out["media_url"] = mediaURL }
        if durationMS > 0 { out["duration_ms"] = durationMS }
        return out
    }
}

struct ForwardBundle: Equatable {
    static let prefix = "[[OC_FWD_V1]]"

    var title: String = "聊天记录"
    var verified: Bool = false
    var items: [ForwardItem] = []

    var previewLine: String { "[聊天记录] \(title)" }

    private static func jsonObject(_ text: String) -> [String: Any]? {
        guard let data = text.data(using: .utf8),
              let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return nil }
        return obj
    }

    static func parse(_ raw: String) -> ForwardBundle? {
        let text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        var payload: [String: Any]?

        if text.hasPrefix(prefix) {
            payload = jsonObject(String(text.dropFirst(prefix.count)))
        } else if text.hasPrefix("{"), let root = jsonObject(text) {
            // 兼容三种信封：forward_v2 / forward / 裸的 {title, items}
            if let inner = root["forward_v2"] as? [String: Any] {
                payload = inner
            } else if let inner = root["forward"] as? [String: Any] {
                payload = inner
            } else if let innerText = root["forward_v2"] as? String {
                payload = jsonObject(innerText)
            } else if root["items"] is [[String: Any]] {
                payload = root
            }
        }

        guard let obj = payload else { return nil }
        let list = (obj["items"] as? [[String: Any]]) ?? (obj["messages"] as? [[String: Any]]) ?? []
        // 没有 items 的 JSON 不算转发包，避免把普通富文本误判
        guard !list.isEmpty else { return nil }

        var bundle = ForwardBundle()
        let title = jsonString(obj["title"]).trimmingCharacters(in: .whitespacesAndNewlines)
        if !title.isEmpty { bundle.title = title }
        bundle.verified = jsonBool(obj["verified"]) ?? false
        bundle.items = list.compactMap { ForwardItem.from($0) }
        return bundle
    }

    func encoded() -> String {
        let obj: [String: Any] = [
            "title": title,
            "verified": verified,
            "items": items.map { $0.toJSON() },
        ]
        guard let data = try? JSONSerialization.data(withJSONObject: obj, options: []),
              let text = String(data: data, encoding: .utf8) else {
            return ForwardBundle.prefix + "{\"title\":\"聊天记录\",\"items\":[]}"
        }
        return ForwardBundle.prefix + text
    }

    static func make(title: String, from messages: [Message], me: UserProfile) -> ForwardBundle {
        var bundle = ForwardBundle()
        bundle.title = title.isEmpty ? "聊天记录" : title
        bundle.verified = false
        bundle.items = messages.map { m in
            var item = ForwardItem()
            item.src = "\(m.chatID):\(m.seq)"
            item.sender = m.mine ? (me.display.isEmpty ? "我" : me.display) : (m.senderName.isEmpty ? "成员" : m.senderName)
            item.avatar = m.mine ? me.avatar : m.senderAvatar
            item.time = m.createdAt
            item.type = m.isImage ? "image" : (m.isVoice ? "voice" : (m.isVideo ? "video" : (m.type == 4 ? "resource" : "text")))
            item.body = m.isImage ? "" : m.displayText
            item.mediaID = m.mediaID
            return item
        }
        return bundle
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
