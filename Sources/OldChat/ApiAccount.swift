import Foundation

// MARK: - 账号相关（找回 / 重置 / 改密 / 绑邮箱 / 资料）

extension Api {

    struct RecoveredAccount {
        var uid: Int = 0
        var username: String = ""
        var uidCode: String = ""
        var nickname: String = ""
    }

    /// 只凭邮箱验证码找回账号：返回用户名和旧号，供界面提示
    static func recoverAccount(email: String, code: String) async throws -> RecoveredAccount {
        let r = try await Rpc.shared.call("auth.recoverAccount",
                                          ["email": email, "email_code": code])
        let body = r.o("user") ?? r
        var a = RecoveredAccount()
        a.uid = body.firstInt("uid", "user_id")
        a.username = body.firstString("username")
        a.uidCode = body.firstString("uid_code", "ncuid")
        a.nickname = body.firstString("nickname", "display_name")
        if a.username.isEmpty && a.uidCode.isEmpty {
            throw RpcError.malformed("服务端没有返回账号信息（收到：\(r.keys.sorted().joined(separator: ", "))）")
        }
        return a
    }

    static func resetPassword(email: String, code: String, newPassword: String) async throws {
        _ = try await Rpc.shared.call("auth.resetPassword",
                                      ["email": email, "email_code": code,
                                       "new_password": newPassword])
    }

    /// mode: old_password / email_code
    static func changePassword(mode: String, oldPassword: String = "",
                               emailCode: String = "", newPassword: String) async throws {
        var params: [String: Any] = ["mode": mode, "new_password": newPassword]
        if !oldPassword.isEmpty { params["old_password"] = oldPassword }
        if !emailCode.isEmpty { params["email_code"] = emailCode }
        _ = try await Rpc.shared.call("auth.changePassword", params, token: Prefs.token)
    }

    static func bindEmail(email: String, code: String) async throws -> String {
        let r = try await Rpc.shared.call("users.bindEmail",
                                          ["email": email, "email_code": code], token: Prefs.token)
        let bound = r.firstString("email")
        if !bound.isEmpty { Prefs.email = bound }
        return bound
    }

    /// 只提交有变化的字段，避免把没填的项清空
    @discardableResult
    static func updateProfile(nickname: String?, bio: String?, avatarURL: String?) async throws -> UserProfile {
        var params: [String: Any] = [:]
        if let nickname, !nickname.isEmpty { params["nickname"] = nickname }
        if let bio { params["bio"] = bio }
        if let avatarURL { params["avatar_url"] = avatarURL }
        let r = try await Rpc.shared.call("users.updateProfile", params, token: Prefs.token)
        let profile = UserProfile.from(r.o("user") ?? r)
        if !profile.nickname.isEmpty { Prefs.nickname = profile.nickname }
        if !profile.signature.isEmpty { Prefs.signature = profile.signature }
        if !profile.avatar.isEmpty { Prefs.avatar = profile.avatar }
        return profile
    }

    /// 按用户名 / 旧号 / UID 搜人
    static func findUsers(_ q: String) async throws -> [UserProfile] {
        let r = try await Rpc.shared.call("users.find", ["q": q], token: Prefs.token)
        var list = r.arr("users")
        if list.isEmpty, let one = r.o("user") { list = [one] }
        if list.isEmpty, let one = r.o("profile") { list = [one] }
        return list.compactMap { item in
            let p = UserProfile.from(item)
            return p.uid > 0 ? p : nil
        }
    }

    /// 批量取资料（群成员 / 点赞列表补名字）
    static func users(ids: [Int]) async throws -> [UserProfile] {
        guard !ids.isEmpty else { return [] }
        var out: [UserProfile] = []
        var start = 0
        while start < ids.count {
            let slice = Array(ids[start..<min(start + 100, ids.count)])
            let r = try await Rpc.shared.call("users.get", ["ids": slice], token: Prefs.token)
            out += r.arr("users").compactMap { item in
                let p = UserProfile.from(item)
                return p.uid > 0 ? p : nil
            }
            start += 100
        }
        return out
    }

    /// 服务端当前公钥（诊断页展示 + 校验 key_id）
    static func serverKeys() async throws -> [(id: Int, hex: String)] {
        let r = try await Rpc.shared.call("sys.getServerKeys", [:])
        return r.arr("keys").compactMap { item in
            let id = item.firstInt("key_id", "id")
            let hex = item.firstString("public_hex", "public_key", "hex")
            guard id > 0, !hex.isEmpty else { return nil }
            return (id, hex)
        }
    }
}
