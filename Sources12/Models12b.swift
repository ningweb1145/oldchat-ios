import Foundation

// MARK: - 群资料 / 成员

struct ChatMember: Identifiable, Equatable {
    var uid: Int = 0
    var username: String = ""
    var nickname: String = ""
    var groupNick: String = ""
    var avatar: String = ""
    var role: Int = 0          // 0 成员 / 1 管理员 / 2 群主
    var online: Bool = false
    var title: String = ""

    var id: Int { uid }
    var display: String { groupNick.isEmpty ? (nickname.isEmpty ? (username.isEmpty ? "用户\(uid)" : username) : nickname) : groupNick }
    var isOwner: Bool { role >= 2 }
    var isAdmin: Bool { role >= 1 }
    var roleName: String { role >= 2 ? "群主" : (role >= 1 ? "管理员" : "") }

    static func from(_ raw: [String: Any]) -> ChatMember? {
        let uid = raw.firstInt("uid", "user_id", "id")
        guard uid > 0 else { return nil }
        return ChatMember(uid: uid,
                          username: raw.firstString("username"),
                          nickname: raw.firstString("nickname", "display_name", "name"),
                          groupNick: raw.firstString("group_nick", "nick_in_group", "alias"),
                          avatar: raw.firstString("avatar_url", "avatar"),
                          role: raw.firstInt("role", "member_role"),
                          online: raw.b("online"),
                          title: raw.firstString("user_title", "title"))
    }
}

struct ChatInfo: Equatable {
    var chatID: Int = 0
    var type: Int = 1
    var title: String = ""
    var avatar: String = ""
    var announcement: String = ""
    var announcementMode: Int = 0
    var globalMute: Bool = false
    var role: Int = 0
    var memberCount: Int = 0
    var ownerID: Int = 0
    var peerID: Int = 0
    var createdAt: Date = Date()
    var version: Int = 0
    var isOfficial: Bool = false
    var members: [ChatMember] = []
    var myGroupNick: String = ""

    var isGroup: Bool { type == 2 }
    var isOwner: Bool { role >= 2 || (ownerID > 0 && ownerID == Prefs.uid) }
    var isAdmin: Bool { role >= 1 || isOwner }

    var me: ChatMember? { members.first(where: { $0.uid == Prefs.uid }) }

    static func from(_ raw: [String: Any]) -> ChatInfo {
        var info = ChatInfo()
        // chats.getInfo 的真实结构：
        // {"chat":{"chat_id":1,"member_count":60,"top_seq":…,
        //          "ext":{"title":"旧聊官方群","avatar_media_id":7,"avatar_url":"…",
        //                 "announcement":"…","global_mute":false,"is_official":true}},
        //  "my_member":{"uid":…,"ext":{"group_nick":"…"}}, "my_role":0}
        // 之前直接读 chat.title，取不到就填成「会话 1」，群资料页因此名字是错的。
        let body = raw.o("chat") ?? raw
        let ext = body.o("ext") ?? [:]
        let my = raw.o("my_member") ?? [:]
        let myExt = my.o("ext") ?? [:]

        info.chatID = body.firstInt("chat_id", "id")
        var kind = body.firstInt("type", "chat_type")
        if kind == 0, let text = body["type"] as? String { kind = text == "group" ? 2 : 1 }
        if kind == 0 { kind = raw.firstInt("type") }
        info.type = kind == 0 ? 1 : kind

        let title = ext.firstString("title", "name")
        info.title = title.isEmpty ? body.firstString("title", "name") : title

        // 头像优先用 media_id 现拼引用，避免拿到过期直链
        let avatarID = ext.firstInt("avatar_media_id")
        let avatarURL = ext.firstString("avatar_url", "avatar")
        if avatarID > 0 {
            info.avatar = MediaRef.build(scope: info.chatID, mediaID: avatarID)
        } else {
            info.avatar = avatarURL
        }

        info.announcement = ext.firstString("announcement", "notice")
        info.announcementMode = ext.firstInt("announcement_mode")
        info.globalMute = ext.b("global_mute")
        info.isOfficial = ext.b("is_official")
        info.ownerID = ext.firstInt("owner_id", "creator_id") == 0 ? body.firstInt("owner_id", "creator_id") : ext.firstInt("owner_id", "creator_id")
        info.memberCount = body.firstInt("member_count", "members")
        info.peerID = body.firstInt("peer_user_id", "peer_uid", "peer_id") == 0
            ? ext.firstInt("peer_user_id", "peer_uid", "peer_id")
            : body.firstInt("peer_user_id", "peer_uid", "peer_id")
        info.role = raw.firstInt("my_role", "role")
        info.myGroupNick = myExt.firstString("group_nick").isEmpty ? my.firstString("group_nick") : myExt.firstString("group_nick")

        let ms = jsonDouble(body["created_at"]) ?? 0
        info.createdAt = Date(timeIntervalSince1970: ms > 1_000_000_000_000 ? ms / 1000 : ms)
        info.version = body.firstInt("members_version", "version")

        var list = body.arr("members")
        if list.isEmpty { list = raw.arr("members") }
        var members = list.compactMap { ChatMember.from($0) }
        if let mine = ChatMember.from(my), mine.uid > 0 {
            if let idx = members.firstIndex(where: { $0.uid == mine.uid }) {
                if members[idx].groupNick.isEmpty { members[idx].groupNick = mine.groupNick }
                if members[idx].role == 0 { members[idx].role = mine.role }
            } else {
                members.append(mine)
            }
        }
        info.members = members
        if info.memberCount == 0 { info.memberCount = members.count }
        return info
    }
}

// MARK: - 好友申请

struct FriendRequest: Identifiable, Equatable {
    var id: Int = 0
    var fromUID: Int = 0
    var username: String = ""
    var nickname: String = ""
    var avatar: String = ""
    var message: String = ""
    var status: String = ""
    var createdAt: Date = Date()
    var incoming: Bool = true

    var display: String { nickname.isEmpty ? (username.isEmpty ? "用户\(fromUID)" : username) : nickname }
    var pending: Bool { status.isEmpty || status == "pending" }

    static func from(_ raw: [String: Any]) -> FriendRequest? {
        var rid = raw.firstInt("request_id", "id")
        if rid == 0 {
            // 1.0.28 的 id 是字符串
            rid = Int(jsonString(raw["id"])) ?? 0
            if rid == 0, let tail = jsonString(raw["id"]).split(separator: "_").last, let n = Int(tail) { rid = n }
        }
        guard rid > 0 else { return nil }
        let from = raw.o("from_user") ?? raw.o("user") ?? [:]
        // status：数字 0 = 待处理，1/2 = 已同意/已拒绝；字符串同理
        var status = raw.firstString("status")
        if status == "0" { status = "pending" }
        if status.isEmpty, raw["status"] == nil { status = "pending" }
        let ms = jsonDouble(raw["created_at"]) ?? jsonDouble(raw["time"]) ?? 0
        return FriendRequest(id: rid,
                             fromUID: from.firstInt("uid", "user_id", "from_user_id") == 0
                                ? raw.firstInt("from_uid", "from_user_id")
                                : from.firstInt("uid", "user_id", "from_user_id"),
                             username: from.firstString("username").isEmpty ? raw.firstString("from_username") : from.firstString("username"),
                             nickname: from.firstString("nickname", "display_name").isEmpty
                                ? raw.firstString("from_display_name", "from_name")
                                : from.firstString("nickname", "display_name"),
                             avatar: from.firstString("avatar_url", "avatar").isEmpty
                                ? raw.firstString("avatar_url", "from_avatar")
                                : from.firstString("avatar_url", "avatar"),
                             message: raw.firstString("message", "greeting"),
                             status: status,
                             createdAt: Date(timeIntervalSince1970: ms > 1_000_000_000_000 ? ms / 1000 : ms),
                             incoming: raw.b("incoming") || raw.firstInt("direction") == 0)
    }
}

// MARK: - 朋友圈

struct MomentComment: Identifiable, Equatable {
    var id: Int = 0
    var uid: Int = 0
    var name: String = ""
    var avatar: String = ""
    var body: String = ""
    var createdAt: Date = Date()

    static func from(_ raw: [String: Any]) -> MomentComment? {
        let cid = raw.firstInt("comment_id", "id")
        guard cid > 0 else { return nil }
        let user = raw.o("user") ?? raw.o("author") ?? [:]
        let ms = jsonDouble(raw["created_at"]) ?? 0
        return MomentComment(id: cid,
                             uid: user.firstInt("uid", "user_id") == 0 ? raw.firstInt("user_id", "uid") : user.firstInt("uid", "user_id"),
                             name: user.firstString("nickname", "display_name", "username"),
                             avatar: user.firstString("avatar_url", "avatar"),
                             body: raw.firstString("body", "text", "content"),
                             createdAt: Date(timeIntervalSince1970: ms > 1_000_000_000_000 ? ms / 1000 : ms))
    }
}

struct Moment: Identifiable, Equatable {
    var id: Int = 0
    var uid: Int = 0
    var name: String = ""
    var avatar: String = ""
    var body: String = ""
    var mediaIDs: [Int] = []
    var images: [String] = []
    var createdAt: Date = Date()
    var likeCount: Int = 0
    var liked: Bool = false
    var comments: [MomentComment] = []
    var canDelete: Bool = false

    var mine: Bool { uid == Prefs.uid && uid > 0 }

    static func from(_ raw: [String: Any]) -> Moment? {
        let mid = raw.firstInt("moment_id", "id")
        guard mid > 0 else { return nil }
        let user = raw.o("user") ?? raw.o("author") ?? [:]
        let uid = user.firstInt("uid", "user_id") == 0 ? raw.firstInt("user_id", "uid") : user.firstInt("uid", "user_id")
        let ms = jsonDouble(raw["created_at"]) ?? jsonDouble(raw["ts"]) ?? 0

        // 图片字段各版本不统一：media_ids 可能是数字或数字字符串，
        // media / attachments 可能是对象数组（media_id + url）。
        // 以前只认 images/media_urls/urls 的纯字符串，接口一换字段整组图就丢了。
        var ids: [Int] = []
        for key in ["media_ids", "image_ids", "medias"] {
            guard let list = raw[key] as? [Any] else { continue }
            for item in list {
                if let n = jsonInt(item), n > 0 {
                    if !ids.contains(n) { ids.append(n) }
                } else if let dict = item as? [String: Any] {
                    let n = dict.firstInt("media_id", "id")
                    if n > 0, !ids.contains(n) { ids.append(n) }
                }
            }
        }

        var urls: [String] = []
        for key in ["images", "media_urls", "urls", "media", "attachments", "files"] {
            if let list = raw[key] as? [String] {
                for item in list where !item.isEmpty && !urls.contains(item) { urls.append(item) }
            }
            if let list = raw[key] as? [[String: Any]] {
                for dict in list {
                    let url = dict.firstString("url", "src", "thumb_url", "original_url")
                    if !url.isEmpty, !urls.contains(url) { urls.append(url) }
                    let n = dict.firstInt("media_id", "id")
                    if n > 0, !ids.contains(n) { ids.append(n) }
                }
            }
        }
        // 有些版本把纯数字的 media_id 当成 url 字符串塞进 images
        var cleaned: [String] = []
        for item in urls {
            if !MediaRef.isRef(item), let n = Int(item), n > 0 {
                if !ids.contains(n) { ids.append(n) }
            } else {
                cleaned.append(item)
            }
        }
        urls = cleaned
        let comments = raw.arr("comments").compactMap { MomentComment.from($0) }
        var m = Moment()
        m.id = mid
        m.uid = uid
        m.name = user.firstString("nickname", "display_name", "username")
        m.avatar = user.firstString("avatar_url", "avatar")
        m.body = raw.firstString("body", "text", "content")
        m.mediaIDs = ids
        m.images = urls
        m.liked = raw.b("liked") || raw.b("is_liked")
        m.likeCount = raw.firstInt("like_count", "likes")
        if m.likeCount == 0, let likes = raw["likes"] as? [Any] { m.likeCount = likes.count }
        m.comments = comments
        m.canDelete = raw.b("can_delete") || (uid == Prefs.uid && uid > 0)
        m.createdAt = Date(timeIntervalSince1970: ms > 1_000_000_000_000 ? ms / 1000 : ms)
        return m
    }
}

// MARK: - 表情

struct EmojiItem: Identifiable, Equatable {
    var id: Int = 0
    var mediaID: Int = 0
    var url: String = ""
    var name: String = ""
    var ownerID: Int = 0
    var ownerName: String = ""

    static func from(_ raw: [String: Any]) -> EmojiItem? {
        let eid = raw.firstInt("emoji_id", "id", "media_id")
        let media = raw.firstInt("media_id", "id")
        let url = raw.firstString("url", "media_url", "image_url")
        guard eid > 0 || media > 0 || !url.isEmpty else { return nil }
        return EmojiItem(id: eid,
                         mediaID: media,
                         url: url,
                         name: raw.firstString("name", "text"),
                         ownerID: raw.firstInt("owner_id", "uploader_id", "uid"),
                         ownerName: raw.firstString("owner_name", "uploader_name"))
    }
}

// MARK: - 主题市场

struct ThemeItem: Identifiable, Equatable {
    var id: Int = 0
    var name: String = ""
    var desc: String = ""
    var style: String = ""
    var ownerName: String = ""
    var uploaderID: Int = 0
    var zipRef: String = ""
    var zipSize: Int = 0
    var assetCount: Int = 0
    var downloads: Int = 0
    var createdAt: Date = Date()

    var mine: Bool { uploaderID == Prefs.uid && uploaderID > 0 }

    static func from(_ raw: [String: Any]) -> ThemeItem? {
        let tid = raw.firstInt("theme_id", "id")
        guard tid > 0 else { return nil }
        let ms = jsonDouble(raw["created_at"]) ?? 0
        return ThemeItem(id: tid,
                         name: raw.firstString("name", "title"),
                         desc: raw.firstString("description", "desc"),
                         style: raw.firstString("style"),
                         ownerName: raw.firstString("owner_name", "uploader_name"),
                         uploaderID: raw.firstInt("uploader_id", "owner_id", "user_id"),
                         zipRef: raw.firstString("zip_ref", "zip_url", "download_url"),
                         zipSize: raw.firstInt("zip_size", "size"),
                         assetCount: raw.firstInt("asset_count", "assets"),
                         downloads: raw.firstInt("download_count", "downloads"),
                         createdAt: Date(timeIntervalSince1970: ms > 1_000_000_000_000 ? ms / 1000 : ms))
    }
}

// MARK: - 称号

struct TitleItem: Identifiable, Equatable {
    var id: Int = 0
    var text: String = ""
    var color: String = ""
    var price: Int = 0
    var unlocked: Bool = false
    var equipped: Bool = false
    var custom: Bool = false
    var description: String = ""

    static func from(_ raw: [String: Any]) -> TitleItem? {
        let tid = raw.firstInt("title_id", "id")
        guard tid > 0 else { return nil }
        return TitleItem(id: tid,
                         text: raw.firstString("text", "name", "title"),
                         color: raw.firstString("color", "hex"),
                         price: raw.firstInt("price", "cost", "coin_price"),
                         unlocked: raw.b("unlocked") || raw.b("owned"),
                         equipped: raw.b("equipped") || raw.b("wearing"),
                         custom: raw.b("custom"),
                         description: raw.firstString("description", "desc"))
    }
}

// MARK: - 文件 / 媒体

struct ChatFile: Identifiable, Equatable {
    var seq: Int = 0
    var mediaID: Int = 0
    var name: String = ""
    var size: Int = 0
    var senderName: String = ""
    var createdAt: Date = Date()
    var type: Int = 4

    var id: String { "\(seq):\(mediaID)" }

    static func from(_ raw: [String: Any]) -> ChatFile? {
        let seq = raw.firstInt("seq", "message_id")
        let media = raw.firstInt("media_id")
        let name = raw.firstString("filename", "name", "body")
        guard seq > 0 || media > 0 else { return nil }
        let ms = jsonDouble(raw["created_at"]) ?? 0
        return ChatFile(seq: seq,
                        mediaID: media,
                        name: name.isEmpty ? "文件 \(media)" : name,
                        size: raw.firstInt("size", "file_size"),
                        senderName: (raw.o("sender") ?? [:]).firstString("nickname", "username"),
                        createdAt: Date(timeIntervalSince1970: ms > 1_000_000_000_000 ? ms / 1000 : ms),
                        type: raw.firstInt("type"))
    }
}

struct MediaLink {
    var url: String = ""
    var fallback: String = ""
    var expiresAt: Int = 0
    var name: String = ""
    var size: Int = 0
}

// MARK: - 刮刮乐

struct ScratchStatus {
    var remaining: Int = 0
    var usedToday: Int = 0
    var canPlay: Bool = false
    var maxDaily: Int = 3
    var reward: Int = 0
    var text: String = ""

    static func from(_ raw: [String: Any]) -> ScratchStatus {
        var s = ScratchStatus()
        s.remaining = raw.firstInt("remaining", "remaining_times", "left")
        s.usedToday = raw.firstInt("used_today", "today_used", "used")
        s.maxDaily = raw.firstInt("max_daily", "daily_limit") == 0 ? 3 : raw.firstInt("max_daily", "daily_limit")
        s.canPlay = raw.b("can_play") || s.remaining > 0
        s.reward = raw.firstInt("total_reward", "reward", "coin_reward")
        s.text = raw.firstString("text", "message", "tip")
        return s
    }
}

// MARK: - 同步增量

struct SyncDifference {
    var pts: Int = 0
    var serverPTS: Int = 0
    var tooLong: Bool = false
    var events: [[String: Any]] = []
    var messages: [[String: Any]] = []
    var dialogs: [[String: Any]] = []

    static func from(_ raw: [String: Any]) -> SyncDifference {
        var d = SyncDifference()
        d.pts = raw.firstInt("pts")
        d.serverPTS = raw.firstInt("server_pts")
        d.tooLong = raw.b("too_long")
        d.events = raw.arr("events")
        d.messages = raw.arr("messages")
        d.dialogs = raw.arr("dialogs")
        return d
    }
}
