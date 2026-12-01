//
//  Api12Social.swift
//  1.1.x 新增接口的同步版：群邀请、群禁言、举报、注销、先锋榜、主题更新。
//  参数键与新版 Android 客户端一致，响应字段做了宽松解析。
//

import Foundation

extension Api {

    // MARK: - 群邀请

    struct GroupInvite12 {
        var id: Int
        var chatID: Int
        var groupName: String
        var groupAvatar: String
        var memberCount: Int
        var inviterName: String
        var inviterAvatar: String
        var status: String
        var createdAt: Date
    }

    static func invites() throws -> [GroupInvite12] {
        let r = try Rpc12.shared.call("chats.invites.list", [:], token: Prefs.token)
        return r.arr("invites").compactMap { item in
            let iid = item.firstInt("id", "invite_id")
            guard iid > 0 else { return nil }
            let sec = jsonDouble(item["created_at"]) ?? 0
            return GroupInvite12(id: iid,
                                 chatID: item.firstInt("chat_id"),
                                 groupName: item.firstString("group_name", "title", "name"),
                                 groupAvatar: item.firstString("group_avatar", "avatar_url"),
                                 memberCount: item.firstInt("member_count"),
                                 inviterName: item.firstString("inviter_name", "display_name", "nickname"),
                                 inviterAvatar: item.firstString("inviter_avatar"),
                                 status: item.firstString("status"),
                                 createdAt: Date(timeIntervalSince1970: sec > 1_000_000_000_000 ? sec / 1000 : sec))
        }
    }

    @discardableResult
    static func respondInvite(inviteID: Int, accept: Bool) throws -> Int {
        let r = try Rpc12.shared.call("chats.invites.respond",
                                      ["invite_id": inviteID, "accept": accept],
                                      token: Prefs.token)
        return r.firstInt("chat_id")
    }

    // MARK: - 群成员禁言（minutes = 0 解除）

    static func banMember(chatID: Int, userID: Int, minutes: Int) throws {
        _ = try Rpc12.shared.call("chats.banMember",
                                  ["chat_id": chatID, "user_id": userID, "minutes": minutes],
                                  token: Prefs.token)
    }

    // MARK: - 举报

    struct ReportItem12 {
        var id: Int
        var targetType: String
        var category: String
        var reason: String
        var status: String
        var createdAt: Date
    }

    static func submitReport(targetType: String, targetID: Int, chatID: Int,
                             category: String, reason: String) throws {
        var p: [String: Any] = [
            "target_type": targetType,
            "target_id": targetID,
            "category": category,
            "reason": reason,
        ]
        if chatID > 0 { p["chat_id"] = chatID }
        _ = try Rpc12.shared.call("report.submit", p, token: Prefs.token)
    }

    static func myReports(limit: Int = 50) throws -> [ReportItem12] {
        let r = try Rpc12.shared.call("report.mine", ["limit": limit], token: Prefs.token)
        let list = r.arr("items").isEmpty ? r.arr("reports") : r.arr("items")
        return list.compactMap { item in
            let rid = item.firstInt("id", "report_id")
            guard rid > 0 else { return nil }
            let sec = jsonDouble(item["created_at"]) ?? 0
            return ReportItem12(id: rid,
                                targetType: item.firstString("target_type"),
                                category: item.firstString("category"),
                                reason: item.firstString("reason"),
                                status: item.firstString("status"),
                                createdAt: Date(timeIntervalSince1970: sec > 1_000_000_000_000 ? sec / 1000 : sec))
        }
    }

    // MARK: - 注销

    static func deleteAccount(password: String) throws {
        _ = try Rpc12.shared.call("users.deleteAccount", ["password": password], token: Prefs.token)
    }

    // MARK: - 先锋榜

    struct Pioneer12 {
        var id: Int
        var name: String
        var avatar: String
        var tag: String
        var color: String
    }

    static func pioneers(limit: Int = 50) throws -> [Pioneer12] {
        let r = try Rpc12.shared.call("users.pioneers", ["limit": limit], token: Prefs.token)
        return r.arr("users").compactMap { item in
            let uid = item.firstInt("user_id", "uid", "id")
            guard uid > 0 else { return nil }
            return Pioneer12(id: uid,
                             name: item.firstString("display_name", "nickname", "username"),
                             avatar: item.firstString("avatar_url"),
                             tag: item.firstString("uid_code", "title"),
                             color: item.firstString("title_color"))
        }
    }

    // MARK: - 主题更新检查

    struct ThemeUpdate12 {
        var id: Int
        var name: String
        var version: String
    }

    static func themeUpdates() throws -> [ThemeUpdate12] {
        let r = try Rpc12.shared.call("theme.check_updates", [:], token: Prefs.token)
        return r.arr("items").compactMap { item in
            let tid = item.firstInt("theme_id", "id")
            guard tid > 0 else { return nil }
            return ThemeUpdate12(id: tid,
                                 name: item.firstString("name", "title"),
                                 version: item.firstString("version"))
        }
    }
}
