import Foundation
import UIKit

/// 业务层：把 RPC 包成有类型的方法。token 由这里统一带上。
enum Api {

    private static func token() -> String? {
        let t = Prefs.token
        return t.isEmpty ? nil : t
    }

    // MARK: - 认证

    @discardableResult
    static func login(username: String, password: String) async throws -> UserProfile {
        let device = await MainActor.run { () -> (String, String) in
            (UIDevice.current.model, "iOS \(UIDevice.current.systemVersion)")
        }
        let params: [String: Any] = [
            "username": username,
            "password": password,
            "model": device.0,
            "os_version": device.1,
            "client_version": "1.0.0-ocnext",
        ]
        let r = try await Rpc.shared.call("auth.login", params)
        return try save(r)
    }

    @discardableResult
    static func register(username: String, password: String, nickname: String) async throws -> UserProfile {
        var params: [String: Any] = ["username": username, "password": password]
        if !nickname.isEmpty { params["nickname"] = nickname }
        let r = try await Rpc.shared.call("auth.register", params)
        return try save(r)
    }

    private static func save(_ r: [String: Any]) throws -> UserProfile {
        let profile = UserProfile.from(r)
        let access = r["access_token"] as? String ?? ""
        guard !access.isEmpty else { throw RpcError.malformed }
        Prefs.token = access
        Prefs.refreshToken = r["refresh_token"] as? String ?? ""
        Prefs.uid = profile.uid
        Prefs.username = profile.username
        Prefs.nickname = profile.nickname
        Prefs.avatar = profile.avatar
        Prefs.signature = profile.signature
        if let pts = (r["pts"] as? NSNumber)?.intValue { Prefs.pts = pts }
        if let coins = (r["coin_balance"] as? NSNumber)?.intValue { Prefs.coins = coins }
        return profile
    }

    static func logout() async {
        _ = try? await Rpc.shared.call("auth.logout", [:], token: token())
        Prefs.clearAccount()
    }

    // MARK: - 用户

    static func me() async throws -> UserProfile {
        let r = try await Rpc.shared.call("users.me", [:], token: token())
        // 有的版本直接返回用户对象，有的包一层 user
        let body = (r["user"] as? [String: Any]) ?? r
        return UserProfile.from(body)
    }

    static func user(uid: Int) async throws -> UserProfile {
        let r = try await Rpc.shared.call("users.profile", ["user_id": uid], token: token())
        return UserProfile.from((r["user"] as? [String: Any]) ?? r)
    }

    // MARK: - 会话 / 好友

    static func dialogs() async throws -> [Dialog] {
        let r = try await Rpc.shared.call("dialogs.get", ["since_ms": 0, "limit": 200], token: token())
        let list = (r["dialogs"] as? [[String: Any]]) ?? (r["items"] as? [[String: Any]]) ?? []
        return list.compactMap { Dialog.from($0) }
    }

    static func friends() async throws -> [Friend] {
        let r = try await Rpc.shared.call("friends.list", [:], token: token())
        let list = (r["friends"] as? [[String: Any]]) ?? (r["items"] as? [[String: Any]]) ?? []
        return list.compactMap { Friend.from($0) }
    }

    static func openDirect(peer: Int) async throws -> Dialog? {
        let r = try await Rpc.shared.call("chats.openDirect", ["peer_user_id": peer], token: token())
        if let chat = r["chat"] as? [String: Any] { return Dialog.from(chat) }
        return Dialog.from(r)
    }

    // MARK: - 消息

    static func history(chatID: Int, before seq: Int = 0, limit: Int = 40) async throws -> [Message] {
        var params: [String: Any] = ["chat_id": chatID, "dir": "before", "limit": limit]
        if seq > 0 { params["anchor_seq"] = seq }
        let r = try await Rpc.shared.call("messages.getHistory", params, token: token())

        let users = (r["users"] as? [[String: Any]]) ?? []
        var names: [Int: [String: Any]] = [:]
        for u in users {
            if let id = (u["user_id"] as? NSNumber)?.intValue ?? (u["uid"] as? NSNumber)?.intValue { names[id] = u }
        }
        let list = (r["messages"] as? [[String: Any]]) ?? (r["items"] as? [[String: Any]]) ?? []
        let myUID = Prefs.uid
        var out: [Message] = []
        for raw in list {
            var item = raw
            if let senderID = (item["sender_id"] as? NSNumber)?.intValue,
               let profile = names[senderID], item["sender"] == nil {
                item["sender"] = profile
            }
            if let m = Message.from(item, chatID: chatID, myUID: myUID, type: "group") {
                out.append(m)
            }
        }
        return out.sorted { $0.seq < $1.seq }
    }

    /// 发送文本。random_id 必须每次都不同，服务端拿它去重
    static func send(chatID: Int, text: String) async throws -> Message? {
        let random = Int.random(in: 1...Int(Int32.max))
        let params: [String: Any] = [
            "chat_id": chatID,
            "random_id": random,
            "type": 1,
            "body": text,
        ]
        let r = try await Rpc.shared.call("messages.send", params, token: token())
        let raw = (r["message"] as? [String: Any]) ?? r
        return Message.from(raw, chatID: chatID, myUID: Prefs.uid, type: "group")
    }

    static func markRead(chatID: Int) async {
        let params: [String: Any] = ["chat_id": chatID, "max_seq": 4_611_686_018_427_387_903]
        _ = try? await Rpc.shared.call("messages.read", params, token: token())
    }

    static func delete(chatID: Int, seq: Int) async throws {
        _ = try await Rpc.shared.call("messages.delete", ["chat_id": chatID, "seq": seq], token: token())
    }

    // MARK: - 同步

    /// 首屏一次批量：资料 + 会话 + 好友 + 游标
    static func bootstrapSync() async throws -> (UserProfile?, [Dialog], [Friend]) {
        let results = try await Rpc.shared.batch([
            ("users.me", [:]),
            ("dialogs.get", ["since_ms": 0, "limit": 200]),
            ("friends.list", [:]),
            ("sync.getState", [:]),
        ], token: token())

        var profile: UserProfile?
        var dialogs: [Dialog] = []
        var friends: [Friend] = []

        for item in results {
            guard (item["ok"] as? Bool) == true, let r = item["r"] as? [String: Any] else { continue }
            let id = (item["id"] as? NSNumber)?.intValue ?? 0
            switch id {
            case 1:
                profile = UserProfile.from((r["user"] as? [String: Any]) ?? r)
            case 2:
                let list = (r["dialogs"] as? [[String: Any]]) ?? (r["items"] as? [[String: Any]]) ?? []
                dialogs = list.compactMap { Dialog.from($0) }
            case 3:
                let list = (r["friends"] as? [[String: Any]]) ?? (r["items"] as? [[String: Any]]) ?? []
                friends = list.compactMap { Friend.from($0) }
            case 4:
                if let pts = (r["pts"] as? NSNumber)?.intValue { Prefs.pts = pts }
            default:
                break
            }
        }
        return (profile, dialogs, friends)
    }
}
