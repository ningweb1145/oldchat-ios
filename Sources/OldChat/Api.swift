import Foundation
import UIKit

/// 业务层：把 RPC 包成有类型的方法。token 由这里统一带上。
enum Api {

    private static func token() -> String? {
        let t = Prefs.token
        return t.isEmpty ? nil : t
    }

    // MARK: - 认证

    /// 服务端从 1.0.28 起按客户端上报的机型、系统版本记录登录设备
    private static func deviceInfo() async -> (String, String) {
        await MainActor.run { () -> (String, String) in
            var model = UIDevice.current.model
            if model.isEmpty { model = "iPhone" }
            return (model, "iOS \(UIDevice.current.systemVersion)")
        }
    }

    @discardableResult
    static func login(username: String, password: String) async throws -> UserProfile {
        let device = await deviceInfo()
        let params: [String: Any] = [
            "username": username,
            "password": password,
            "model": device.0,
            "os_version": device.1,
            "client_version": "1.0.0-ocnext",
        ]
        let r = try await Rpc.shared.call("auth.login", params)
        let profile = try save(r)
        // 服务端没有 refresh 接口，想无感续期只能把密码留在 Keychain
        Vault.save(username: username, password: password)
        await AuthKeeper.shared.noteLoginSuccess()
        return profile
    }

    /// 1.0.28 起注册强制校验邮箱，`EMAIL_REQUIRED` / `EMAIL_DOMAIN_NOT_ALLOWED`
    /// 都是服务端直接拒绝，所以邮箱和验证码必须一起带上
    @discardableResult
    static func register(username: String, password: String, nickname: String,
                         email: String, emailCode: String) async throws -> UserProfile {
        let device = await deviceInfo()
        var params: [String: Any] = [
            "username": username,
            "password": password,
            "model": device.0,
            "os_version": device.1,
            "client_version": "1.0.0-ocnext",
        ]
        if !nickname.isEmpty { params["nickname"] = nickname }
        if !email.isEmpty { params["email"] = email }
        if !emailCode.isEmpty { params["email_code"] = emailCode }

        let r = try await Rpc.shared.call("auth.register", params)
        let profile = try save(r)
        Vault.save(username: username, password: password)
        await AuthKeeper.shared.noteLoginSuccess()
        return profile
    }

    /// 注册 / 找回密码用的邮箱验证码
    static func sendEmailCode(email: String, purpose: String = "register") async throws {
        _ = try await Rpc.shared.call("auth.sendEmailCode", ["email": email, "purpose": purpose])
    }

    private static func save(_ r: [String: Any]) throws -> UserProfile {
        // 服务端把用户对象包在 user 里、令牌叫 token 或 access_token，两种都见过
        let body = r.o("user") ?? r
        var profile = UserProfile.from(body)

        var access = r.firstString("access_token", "token")
        if access.isEmpty { access = body.firstString("access_token", "token") }
        guard !access.isEmpty else {
            let keys = r.keys.sorted().joined(separator: ", ")
            throw RpcError.malformed("响应里没有令牌字段（收到：\(keys.isEmpty ? "空对象" : keys)）")
        }

        Prefs.token = access
        Prefs.refreshToken = r.firstString("refresh_token")
        if Prefs.refreshToken.isEmpty { Prefs.refreshToken = body.firstString("refresh_token") }
        Prefs.uid = profile.uid
        Prefs.username = profile.username
        Prefs.nickname = profile.nickname
        Prefs.avatar = profile.avatar
        Prefs.signature = profile.signature
        Prefs.email = profile.email
        Prefs.userTitle = r.firstString("user_title")
        if Prefs.userTitle.isEmpty { Prefs.userTitle = body.firstString("user_title", "title") }
        let rep = r.firstInt("reputation_score", "reputation")
        if rep > 0 { Prefs.reputation = rep }
        let pts = r.firstInt("pts", "points")
        if pts > 0 { Prefs.pts = pts }
        let coins = r.firstInt("coins", "coin_balance")
        if coins > 0 { Prefs.coins = coins }
        return profile
    }

    static func logout() async {
        _ = try? await Rpc.shared.call("auth.logout", [:], token: token(), relogin: false)
        // 主动退出：连 Keychain 里的凭证一起删，下次必须手动登录
        await AuthKeeper.shared.invalidate(reason: .manual)
        Prefs.clearAccount()
    }

    // MARK: - 用户

    static func me() async throws -> UserProfile {
        let r = try await Rpc.shared.call("users.me", [:], token: token())
        // 有的版本直接返回用户对象，有的包一层 user
        let body = r.o("user") ?? r
        var profile = UserProfile.from(body)
        // 登录响应里 uid 可能是字符串没解析出来，这里补一次，否则「已登录」判断会一直是 false
        if profile.uid > 0, profile.uid != Prefs.uid { Prefs.uid = profile.uid }
        if !profile.username.isEmpty { Prefs.username = profile.username }
        if !profile.nickname.isEmpty { Prefs.nickname = profile.nickname }
        if !profile.avatar.isEmpty { Prefs.avatar = profile.avatar }
        if !profile.signature.isEmpty { Prefs.signature = profile.signature }
        if !profile.email.isEmpty { Prefs.email = profile.email }
        if !profile.title.isEmpty { Prefs.userTitle = profile.title }
        // coins / reputation_score 有时在顶层、有时在 user 内，两边都取
        if profile.coins == 0 { profile.coins = r.firstInt("coins", "coin_balance") }
        if profile.reputation == 0 { profile.reputation = r.firstInt("reputation_score", "reputation") }
        if profile.reputation > 0 { Prefs.reputation = profile.reputation }
        if r["coins"] != nil || profile.coins > 0 { Prefs.coins = profile.coins }
        return profile
    }

    static func user(uid: Int) async throws -> UserProfile {
        let r = try await Rpc.shared.call("users.profile", ["user_id": uid], token: token())
        return UserProfile.from(r.o("user") ?? r)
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
            let id = u.firstInt("user_id", "uid")
            if id > 0 { names[id] = u }
        }
        let list = (r["messages"] as? [[String: Any]]) ?? (r["items"] as? [[String: Any]]) ?? []
        let myUID = Prefs.uid
        var out: [Message] = []
        for raw in list {
            var item = raw
            let senderID = item.firstInt("sender_id")
            if senderID > 0, let profile = names[senderID], item["sender"] == nil {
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
        let raw = r.o("message") ?? r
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
            // ok 可能是 true，也可能是 1 / "true"，只认 Bool 会让整批结果全被丢掉
            guard jsonBool(item["ok"]) == true else { continue }
            let r: [String: Any] = {
                if let obj = item["r"] as? [String: Any] { return obj }
                if let list = item["r"] as? [Any] { return ["items": list] }
                return [:]
            }()
            let id = jsonInt(item["id"]) ?? 0
            switch id {
            case 1:
                profile = UserProfile.from(r.o("user") ?? r)
            case 2:
                let list = (r["dialogs"] as? [[String: Any]]) ?? (r["items"] as? [[String: Any]]) ?? []
                dialogs = list.compactMap { Dialog.from($0) }
            case 3:
                let list = (r["friends"] as? [[String: Any]]) ?? (r["items"] as? [[String: Any]]) ?? []
                friends = list.compactMap { Friend.from($0) }
            case 4:
                let pts = r.firstInt("pts")
                if pts > 0 { Prefs.pts = pts }
            default:
                break
            }
        }
        return (profile, dialogs, friends)
    }
}
