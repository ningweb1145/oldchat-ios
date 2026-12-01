//
//  ApiSocial.swift
//  1.1.x 新增接口：群邀请、群禁言、举报、账号注销、先锋榜、主题更新检查。
//  参数键来自新版客户端反编译（miniapp/oauth/pay 那几套 iOS 端没有容器，不在这里）。
//

import Foundation

enum ApiSocial {

    // MARK: - 群邀请（1.1.x）

    struct GroupInvite: Identifiable {
        var id: Int              // invite_id
        var chatID: Int
        var groupName: String
        var groupAvatar: String
        var memberCount: Int
        var inviterName: String
        var inviterAvatar: String
        var status: String
        var createdAt: Date
    }

    static func invites() async throws -> [GroupInvite] {
        let r = try await Rpc.shared.call("chats.invites.list", [:], token: Prefs.token)
        return r.arr("invites").compactMap { item in
            let iid = item.firstInt("id", "invite_id")
            guard iid > 0 else { return nil }
            let sec = jsonDouble(item["created_at"]) ?? 0
            return GroupInvite(id: iid,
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

    /// 接受 / 拒绝入群邀请，返回进入的会话 id（接受时才有）
    @discardableResult
    static func respondInvite(inviteID: Int, accept: Bool) async throws -> Int {
        let r = try await Rpc.shared.call("chats.invites.respond",
                                          ["invite_id": inviteID, "accept": accept],
                                          token: Prefs.token)
        return r.firstInt("chat_id")
    }

    // MARK: - 群成员禁言

    /// minutes = 0 表示解除禁言
    static func banMember(chatID: Int, userID: Int, minutes: Int) async throws {
        _ = try await Rpc.shared.call("chats.banMember",
                                      ["chat_id": chatID, "user_id": userID, "minutes": minutes],
                                      token: Prefs.token)
    }

    // MARK: - 举报

    struct ReportItem: Identifiable {
        var id: Int
        var targetType: String
        var category: String
        var reason: String
        var status: String
        var result: String
        var createdAt: Date
    }

    static func submitReport(targetType: String, targetID: Int, chatID: Int,
                             category: String, reason: String) async throws {
        var p: [String: Any] = [
            "target_type": targetType,
            "target_id": targetID,
            "category": category,
            "reason": reason,
        ]
        if chatID > 0 { p["chat_id"] = chatID }
        _ = try await Rpc.shared.call("report.submit", p, token: Prefs.token)
    }

    static func myReports(limit: Int = 50) async throws -> [ReportItem] {
        let r = try await Rpc.shared.call("report.mine", ["limit": limit], token: Prefs.token)
        let list = r.arr("items").isEmpty ? r.arr("reports") : r.arr("items")
        return list.compactMap { item in
            let rid = item.firstInt("id", "report_id")
            guard rid > 0 else { return nil }
            let sec = jsonDouble(item["created_at"]) ?? 0
            return ReportItem(id: rid,
                              targetType: item.firstString("target_type"),
                              category: item.firstString("category"),
                              reason: item.firstString("reason"),
                              status: item.firstString("status"),
                              result: item.firstString("result", "action", "note"),
                              createdAt: Date(timeIntervalSince1970: sec > 1_000_000_000_000 ? sec / 1000 : sec))
        }
    }

    // MARK: - 账号注销

    /// 服务端要求带密码确认，成功后本地登录态也要清掉
    static func deleteAccount(password: String) async throws {
        _ = try await Rpc.shared.call("users.deleteAccount", ["password": password], token: Prefs.token)
    }

    // MARK: - 先锋榜

    struct Pioneer: Identifiable {
        var id: Int
        var name: String
        var avatar: String
        var tag: String
        var color: String
    }

    static func pioneers(limit: Int = 50) async throws -> [Pioneer] {
        let r = try await Rpc.shared.call("users.pioneers", ["limit": limit], token: Prefs.token)
        return r.arr("users").compactMap { item in
            let uid = item.firstInt("user_id", "uid", "id")
            guard uid > 0 else { return nil }
            return Pioneer(id: uid,
                           name: item.firstString("display_name", "nickname", "username"),
                           avatar: item.firstString("avatar_url"),
                           tag: item.firstString("uid_code", "title"),
                           color: item.firstString("title_color"))
        }
    }

    // MARK: - 主题更新检查

    struct ThemeUpdate: Identifiable {
        var id: Int
        var name: String
        var version: String
    }

    static func themeUpdates() async throws -> [ThemeUpdate] {
        let r = try await Rpc.shared.call("theme.check_updates", [:], token: Prefs.token)
        return r.arr("items").compactMap { item in
            let tid = item.firstInt("theme_id", "id")
            guard tid > 0 else { return nil }
            return ThemeUpdate(id: tid,
                               name: item.firstString("name", "title"),
                               version: item.firstString("version"))
        }
    }
}
