import Foundation

// MARK: - 群聊管理

extension Api {

    static func chatInfo(chatID: Int, withMembers: Bool = true) async throws -> ChatInfo {
        let r = try await Rpc.shared.call("chats.getInfo", ["chat_id": chatID], token: Prefs.token)
        var info = ChatInfo.from(r)
        if info.chatID == 0 { info.chatID = chatID }
        // getInfo 只回 member_count，成员要单独走 chat.members.diff
        if withMembers && info.isGroup && info.members.count < max(info.memberCount, 1) {
            if let full = try? await fullMembers(chatID: chatID) {
                if !full.isEmpty { info.members = full }
            }
        }
        return info
    }

    /// 拉全量群成员：diff 分页，最多 5 页（1000 人）
    static func fullMembers(chatID: Int) async throws -> [ChatMember] {
        var collected: [ChatMember] = []
        var version = 0
        for _ in 0..<5 {
            let page = try await memberDiff(chatID: chatID, sinceVersion: version)
            let merged = page.full.isEmpty ? (page.added + page.updated) : page.full
            for m in merged {
                if let idx = collected.firstIndex(where: { $0.uid == m.uid }) {
                    collected[idx] = m
                } else {
                    collected.append(m)
                }
            }
            if !page.hasMore { break }
            if page.nextVersion <= version { break }
            version = page.nextVersion
        }
        return collected
    }

    @discardableResult
    static func createGroup(title: String, memberIDs: [Int]) async throws -> ChatInfo? {
        let r = try await Rpc.shared.call("chats.createGroup",
                                          ["title": title, "member_ids": memberIDs], token: Prefs.token)
        if let chat = r.o("chat") ?? (r.firstInt("chat_id") > 0 ? r : nil) {
            let info = ChatInfo.from(chat)
            return info.chatID > 0 ? info : nil
        }
        return nil
    }

    enum JoinResult {
        case joined
        /// 群开了入群审批，申请已提交，等管理员处理
        case pending(String)
        case already
    }

    /// 1.0.40 起 `chats.join` 可能返回 `{"joined":false,"status":"pending"}`，
    /// 以前一律当成功提示「已加入」，用户进群却是空的。
    @discardableResult
    static func joinGroup(chatID: Int, reason: String = "") async throws -> JoinResult {
        var params: [String: Any] = ["chat_id": chatID]
        if !reason.isEmpty { params["reason"] = reason }
        let r = try await Rpc.shared.call("chats.join", params, token: Prefs.token)
        if r.b("joined") { return .joined }
        if r.b("is_member") { return .already }
        let status = r.firstString("status")
        if status == "pending" { return .pending(r.firstString("reason", "msg")) }
        return .joined
    }

    /// 陌生人看群：只回 name / member_count / join_approval / is_member / join_pending，
    /// 拿不到成员列表，别和 `chats.getInfo` 混用。
    struct GroupPreview {
        var chatID: Int = 0
        var name: String = ""
        var avatar: String = ""
        var memberCount: Int = 0
        var joinApproval: Bool = false
        var dissolved: Bool = false
        var isMember: Bool = false
        var joinPending: Bool = false
    }

    static func groupPreview(chatID: Int) async throws -> GroupPreview {
        let r = try await Rpc.shared.call("chats.preview", ["chat_id": chatID], token: Prefs.token)
        var p = GroupPreview()
        p.chatID = r.firstInt("chat_id")
        if p.chatID == 0 { p.chatID = chatID }
        p.name = r.firstString("name", "title")
        p.avatar = r.firstString("avatar_url", "avatar")
        p.memberCount = r.firstInt("member_count")
        p.joinApproval = r.b("join_approval")
        p.dissolved = r.b("dissolved")
        p.isMember = r.b("is_member")
        p.joinPending = r.b("join_pending")
        return p
    }

    /// 群主/管理员处理入群申请
    static func reviewJoinRequest(requestID: Int, accept: Bool) async throws {
        _ = try await Rpc.shared.call("chats.reviewJoinRequest",
                                      ["request_id": requestID, "accept": accept], token: Prefs.token)
    }

    struct JoinRequest: Identifiable {
        var id: Int          // request_id
        var uid: Int
        var name: String
        var avatar: String
        var reason: String
        var createdAt: Date
    }

    static func joinRequests(chatID: Int) async throws -> [JoinRequest] {
        let r = try await Rpc.shared.call("chats.joinRequests", ["chat_id": chatID], token: Prefs.token)
        return r.arr("requests").compactMap { item in
            let rid = item.firstInt("request_id", "id")
            guard rid > 0 else { return nil }
            let sec = jsonDouble(item["created_at"]) ?? 0
            return JoinRequest(id: rid,
                               uid: item.firstInt("user_id", "uid"),
                               name: item.firstString("display_name", "nickname", "username"),
                               avatar: item.firstString("avatar_url"),
                               reason: item.firstString("reason"),
                               createdAt: Date(timeIntervalSince1970: sec > 1_000_000_000_000 ? sec / 1000 : sec))
        }
    }

    /// 会话免打扰 / 折叠
    static func setDialogSettings(chatID: Int, muted: Bool? = nil, muteUntil: Int? = nil,
                                  folded: Bool? = nil) async throws {
        var params: [String: Any] = ["chat_id": chatID]
        if let muted { params["muted"] = muted }
        if let muteUntil { params["mute_until"] = muteUntil }
        if let folded { params["folded"] = folded }
        _ = try await Rpc.shared.call("dialogs.setSettings", params, token: Prefs.token)
    }

    static func leaveGroup(chatID: Int) async throws {
        _ = try await Rpc.shared.call("chats.leave", ["chat_id": chatID], token: Prefs.token)
    }

    static func kick(chatID: Int, userID: Int) async throws {
        _ = try await Rpc.shared.call("chats.kick",
                                      ["chat_id": chatID, "user_id": userID], token: Prefs.token)
    }

    static func invite(chatID: Int, userIDs: [Int]) async throws {
        _ = try await Rpc.shared.call("chats.invite",
                                      ["chat_id": chatID, "user_ids": userIDs], token: Prefs.token)
    }

    static func dissolve(chatID: Int) async throws {
        _ = try await Rpc.shared.call("chats.dissolve", ["chat_id": chatID], token: Prefs.token)
    }

    static func transferOwner(chatID: Int, newOwnerID: Int) async throws {
        _ = try await Rpc.shared.call("chats.transferOwner",
                                      ["chat_id": chatID, "new_owner_id": newOwnerID], token: Prefs.token)
    }

    /// 只传有变化的项：标题、头像、公告、全局禁言
    static func updateGroup(chatID: Int, title: String? = nil, avatarMediaID: Int? = nil,
                            avatarURL: String? = nil, announcement: String? = nil,
                            announcementMode: Int? = nil, globalMute: Bool? = nil) async throws {
        var params: [String: Any] = ["chat_id": chatID]
        if let title { params["title"] = title }
        if let avatarMediaID, avatarMediaID > 0 { params["avatar_media_id"] = avatarMediaID }
        if let avatarURL { params["avatar_url"] = avatarURL }
        if let announcement { params["announcement"] = announcement }
        if let announcementMode { params["announcement_mode"] = announcementMode }
        if let globalMute { params["global_mute"] = globalMute }
        _ = try await Rpc.shared.call("chats.updateGroup", params, token: Prefs.token)
    }

    /// role: 0 成员 / 1 管理员 / 2 群主
    static func updateMember(chatID: Int, userID: Int, role: Int? = nil,
                             groupNick: String? = nil) async throws {
        var params: [String: Any] = ["chat_id": chatID, "user_id": userID]
        if let role { params["role"] = role }
        if let groupNick { params["group_nick"] = groupNick }
        _ = try await Rpc.shared.call("chats.updateMember", params, token: Prefs.token)
    }

    struct MemberDiff {
        var version: Int = 0
        var nextVersion: Int = 0
        var hasMore: Bool = false
        var added: [ChatMember] = []
        var updated: [ChatMember] = []
        var removed: [Int] = []
        var full: [ChatMember] = []
    }

    /// 成员增量。官方参数是 `since_ver` + `limit`，返回 `next_ver` / `has_more`
    static func memberDiff(chatID: Int, sinceVersion: Int, limit: Int = 200) async throws -> MemberDiff {
        let r = try await Rpc.shared.call("chat.members.diff",
                                          ["chat_id": chatID, "since_ver": sinceVersion, "limit": limit],
                                          token: Prefs.token)
        var d = MemberDiff()
        d.version = r.firstInt("version", "members_version")
        d.nextVersion = r.firstInt("next_ver", "next_version", "version", "members_version")
        d.hasMore = r.b("has_more")
        // users 里是完整资料，members 里只有 user_id + role，先建索引再补
        var profiles: [Int: [String: Any]] = [:]
        for u in r.arr("users") {
            let uid = u.firstInt("user_id", "uid")
            if uid > 0 { profiles[uid] = u }
        }
        func merge(_ raw: [String: Any]) -> ChatMember? {
            var item = raw
            let uid = item.firstInt("user_id", "uid")
            if uid > 0, let p = profiles[uid] {
                for (k, v) in p where item[k] == nil { item[k] = v }
                if item["nickname"] == nil { item["nickname"] = p["nickname"] }
            }
            return ChatMember.from(item)
        }
        d.added = r.arr("added").compactMap { merge($0) }
        d.updated = r.arr("updated").compactMap { merge($0) }
        d.full = r.arr("members").compactMap { merge($0) }
        for item in r.arr("removed") {
            let uid = jsonInt(item["uid"] ?? item["user_id"]) ?? 0
            if uid > 0 { d.removed.append(uid) }
        }
        if let list = r["removed"] as? [Int] { d.removed += list }
        return d
    }
}
