import Foundation

// MARK: - 群聊管理

extension Api {

    static func chatInfo(chatID: Int) async throws -> ChatInfo {
        let r = try await Rpc.shared.call("chats.getInfo", ["chat_id": chatID], token: Prefs.token)
        var info = ChatInfo.from(r)
        if info.chatID == 0 { info.chatID = chatID }
        // 成员列表可能单独在 members / users 里
        if info.members.isEmpty {
            var list = r.arr("members")
            if list.isEmpty { list = r.arr("users") }
            info.members = list.compactMap { ChatMember.from($0) }
        }
        return info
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

    static func joinGroup(chatID: Int) async throws {
        _ = try await Rpc.shared.call("chats.join", ["chat_id": chatID], token: Prefs.token)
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
        var added: [ChatMember] = []
        var updated: [ChatMember] = []
        var removed: [Int] = []
        var full: [ChatMember] = []
    }

    /// 成员变更增量；since_version 传上次拿到的 version
    static func memberDiff(chatID: Int, sinceVersion: Int) async throws -> MemberDiff {
        let r = try await Rpc.shared.call("chat.members.diff",
                                          ["chat_id": chatID, "since_version": sinceVersion],
                                          token: Prefs.token)
        var d = MemberDiff()
        d.version = r.firstInt("version", "members_version")
        d.added = r.arr("added").compactMap { ChatMember.from($0) }
        d.updated = r.arr("updated").compactMap { ChatMember.from($0) }
        d.full = r.arr("members").compactMap { ChatMember.from($0) }
        for item in r.arr("removed") {
            let uid = jsonInt(item["uid"] ?? item["user_id"] ?? item) ?? 0
            if uid > 0 { d.removed.append(uid) }
        }
        if let list = r["removed"] as? [Int] { d.removed += list }
        return d
    }
}
