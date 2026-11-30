//
//  Rpc12.swift
//  同步版 RPC：负责加密会话、批量调用、错误分类、401 静默重登后重放。
//  所有方法都是阻塞的，必须在后台队列调用（UI 层统一走 OC12.async）。
//

import Foundation

enum RpcError: LocalizedError {
    case api(String, String)
    case http(Int, String)
    case flood(Int)
    case unauthorized
    case malformed(String)

    var errorDescription: String? {
        switch self {
        case .api(let code, let msg):
            if !msg.isEmpty { return msg }
            return Self.readable(code)
        case .http(let code, let text):
            if text.contains("404 page not found") || text.contains("404 Not Found") {
                return "这个地址只是分发节点，已自动重新解析接口地址，请再试一次"
            }
            return text.isEmpty ? "网络错误（HTTP \(code)）" : text
        case .flood(let sec):
            return "操作太频繁，请 \(sec) 秒后再试"
        case .unauthorized:
            return "登录已失效，请重新登录"
        case .malformed(let detail):
            return detail.isEmpty ? "服务端返回格式异常" : "服务端返回格式异常：\(detail)"
        }
    }

    var code: String {
        if case .api(let c, _) = self { return c }
        if case .unauthorized = self { return "UNAUTHORIZED" }
        return ""
    }

    private static func readable(_ code: String) -> String {
        switch code {
        case "UNAUTHORIZED": return "登录已失效，请重新登录"
        case "INVALID_CREDENTIALS": return "用户名或密码不正确"
        case "USER_NOT_FOUND": return "用户不存在"
        case "PERMISSION_DENIED": return "没有权限"
        case "UNKNOWN_METHOD": return "这个功能在当前服务端版本上没有开启"
        case "INVALID_ARGUMENT", "INVALID_PARAMS": return "参数不对，检查一下填的内容"
        case "NOT_MEMBER": return "你不在这个群里"
        case "FLOOD_WAIT": return "操作太频繁"
        case "SESSION_REQUIRED", "REPLAY_DETECTED": return "加密会话已过期，正在重连"
        case "EMAIL_REQUIRED", "INVALID_EMAIL", "EMAIL_NOT_FOUND": return "请填一个能收信的邮箱"
        case "EMAIL_DOMAIN_NOT_ALLOWED": return "仅支持 QQ / 163 / 126 / Outlook / Hotmail / Gmail 邮箱"
        case "INVALID_EMAIL_CODE", "INVALID_CODE": return "邮箱验证码不对，或已经过期"
        case "EMAIL_EXISTS": return "这个邮箱已经绑过账号了"
        case "EMAIL_NOT_BOUND": return "这个账号还没绑定邮箱"
        case "CODE_TOO_FREQUENT": return "验证码发得太频繁，等一会儿"
        case "INVALID_PASSWORD", "INVALID_OLD_PASSWORD": return "密码不正确"
        case "INVALID_USERNAME": return "用户名只能是字母、数字和下划线"
        case "USERNAME_TAKEN": return "用户名已被占用"
        case "CHAT_NOT_FOUND": return "会话不存在，可能已被解散"
        case "NOT_FRIEND": return "你们还不是好友"
        case "CANNOT_CHAT_SELF": return "不能和自己聊天"
        case "OWNER_CANNOT_LEAVE": return "群主不能直接退群，先转让群主"
        case "MEDIA_NOT_UPLOADED": return "文件还没传完"
        case "RED_PACKET_CANNOT_RECALL": return "红包消息不能撤回"
        default: return code.isEmpty ? "请求失败" : code
        }
    }
}

final class Rpc12 {

    static let shared = Rpc12()

    private let lock = NSRecursiveLock()
    private var session: Noise12.Session?
    private var base = Prefs.baseURL
    private var reloginDepth = 0

    private init() {}

    func setBase(_ url: URL) {
        lock.lock(); defer { lock.unlock() }
        base = url
        session = nil
    }

    /// 切账号：旧会话、base、重登深度全部作废，下一次调用按新 Prefs 重新握手
    func resetForSwitch() {
        lock.lock(); defer { lock.unlock() }
        base = Prefs.baseURL
        session = nil
        reloginDepth = 0
    }

    var currentBase: URL {
        lock.lock(); defer { lock.unlock() }
        return base
    }

    // MARK: - 会话

    private func ensure() throws -> Noise12.Session {
        lock.lock(); defer { lock.unlock() }
        if let s = session, Date() < s.rekeyAt.addingTimeInterval(-30) {
            return s
        }
        // 先试上次解析出来的接口地址，404 说明打到了分发节点，重新解析一次
        var lastError: Error?
        if let cached = URL(string: Prefs.apiHost), cached.host != nil {
            do {
                let fresh = try Noise12.handshake(base: cached)
                base = cached
                session = fresh
                return fresh
            } catch {
                lastError = error
                guard Self.missingRoute(error) else { throw error }
            }
        }
        if let resolved = Server.resolve(force: true) {
            let fresh = try Noise12.handshake(base: resolved)
            base = resolved
            session = fresh
            return fresh
        }
        if let error = lastError { throw error }
        throw RpcError.http(404, "解析不到可用的接口地址，检查网络或换服务器")
    }

    private static func missingRoute(_ error: Error) -> Bool {
        if case HTTP12.Failure.status(let code, _) = error { return code == 404 || code == 405 }
        if case RpcError.http(let code, _) = error { return code == 404 || code == 405 }
        return false
    }

    // MARK: - 调用

    func call(_ method: String, _ params: [String: Any] = [:],
              token: String? = nil, attempt: Int = 0,
              allowRelogin: Bool = true) throws -> [String: Any] {
        var s = try ensure()
        var payload: [String: Any] = ["calls": [["id": 1, "m": method, "p": params]]]
        if let token = token, !token.isEmpty { payload["token"] = token }

        let json: Data
        do {
            json = try JSONSerialization.data(withJSONObject: payload)
        } catch {
            throw RpcError.malformed("本地请求序列化失败")
        }

        let frame = Noise12.sealJSON(json, session: &s, resume: false)
        session = s
        let endpoint = s.base.appendingPathComponent("v3/rpc")

        let resp: Data
        do {
            resp = try HTTP12.post(endpoint, body: frame, contentType: "application/octet-stream")
        } catch HTTP12.Failure.status(let code, let text) {
            if code == 429 { throw RpcError.flood(Self.floodSeconds(text)) }
            if code == 401 || (code == 403 && text.contains("UNAUTHORIZED")) {
                return try recover(method, params, attempt: attempt, allow: allowRelogin)
            }
            throw RpcError.http(code, text)
        } catch {
            throw RpcError.http(0, error.localizedDescription)
        }

        let plain: Data
        do {
            plain = try Noise12.openServerFrame(resp, session: s)
        } catch {
            if attempt < 1, let nf = error as? Noise12.Failure, case .crypto = nf {
                self.session = nil
                return try call(method, params, token: token, attempt: attempt + 1, allowRelogin: allowRelogin)
            }
            throw error
        }

        guard let obj = try? JSONSerialization.jsonObject(with: plain) as? [String: Any] else {
            throw RpcError.malformed("返回不是 JSON 对象（\(resp.count) 字节）\(previewText(plain, limit: 120))")
        }
        guard let results = obj["results"] as? [[String: Any]], let first = results.first else {
            if let err = obj["err"] as? String {
                throw RpcError.api(err, obj["msg"] as? String ?? previewText(plain, limit: 100))
            }
            throw RpcError.malformed("缺少 results 字段\(previewText(plain, limit: 120))")
        }

        if (first["ok"] as? Bool) == true || jsonBool(first["ok"]) == true {
            if let r = first["r"] as? [String: Any] { return r }
            if let list = first["r"] as? [Any] { return ["items": list] }
            return [:]
        }

        let code = first["err"] as? String ?? "UNKNOWN"
        if (code == "SESSION_REQUIRED" || code == "REPLAY_DETECTED") && attempt < 2 {
            self.session = nil
            return try call(method, params, token: token, attempt: attempt + 1, allowRelogin: allowRelogin)
        }
        if code == "UNAUTHORIZED" {
            return try recover(method, params, attempt: attempt, allow: allowRelogin)
        }
        throw RpcError.api(code, first["msg"] as? String ?? "")
    }

    /// 令牌失效的统一出口：先静默重登，成功就重放；失败才真正登出
    private func recover(_ method: String, _ params: [String: Any],
                         attempt: Int, allow: Bool) throws -> [String: Any] {
        guard allow else {
            NotificationCenter.default.post(name: .oc12AuthExpired, object: nil)
            throw RpcError.unauthorized
        }
        let outcome = AuthKeeper12.shared.relogin()
        switch outcome {
        case .refreshed(let token):
            return try call(method, params, token: token, attempt: attempt, allowRelogin: false)
        case .rejected:
            NotificationCenter.default.post(name: .oc12AuthExpired, object: nil)
            throw RpcError.unauthorized
        case .failed(let error):
            throw error
        }
    }

    /// 一次带多条，返回与 calls 顺序一致的结果数组
    func batch(_ calls: [(String, [String: Any])], token: String?, allowRelogin: Bool = true) throws -> [[String: Any]] {
        var s = try ensure()
        let list: [[String: Any]] = calls.enumerated().map { idx, item in
            ["id": idx + 1, "m": item.0, "p": item.1]
        }
        var payload: [String: Any] = ["calls": list]
        if let token = token, !token.isEmpty { payload["token"] = token }

        let json = try JSONSerialization.data(withJSONObject: payload)
        let frame = Noise12.sealJSON(json, session: &s, resume: false)
        session = s

        let resp: Data
        do {
            resp = try HTTP12.post(s.base.appendingPathComponent("v3/rpc"),
                                   body: frame, contentType: "application/octet-stream")
        } catch HTTP12.Failure.status(let code, let text) {
            if code == 429 { throw RpcError.flood(Self.floodSeconds(text)) }
            throw RpcError.http(code, text)
        }

        let plain = try Noise12.openServerFrame(resp, session: s)
        guard let obj = try? JSONSerialization.jsonObject(with: plain) as? [String: Any],
              let results = obj["results"] as? [[String: Any]] else {
            throw RpcError.malformed("批量返回结构不对（\(resp.count) 字节）")
        }

        let expired = results.contains { ($0["err"] as? String) == "UNAUTHORIZED" }
        if expired {
            guard allowRelogin else {
                NotificationCenter.default.post(name: .oc12AuthExpired, object: nil)
                throw RpcError.unauthorized
            }
            let outcome = AuthKeeper12.shared.relogin()
            switch outcome {
            case .refreshed(let fresh):
                return try batch(calls, token: fresh, allowRelogin: false)
            case .rejected:
                NotificationCenter.default.post(name: .oc12AuthExpired, object: nil)
                throw RpcError.unauthorized
            case .failed(let error):
                throw error
            }
        }
        return results
    }

    private static func floodSeconds(_ text: String) -> Int {
        if let range = text.range(of: "FLOOD_WAIT_") {
            let tail = text[range.upperBound...].prefix { $0.isNumber }
            if let n = Int(tail) { return max(1, n) }
        }
        return 3
    }
}

extension Notification.Name {
    static let oc12AuthExpired = Notification.Name("oc12.auth.expired")
}

// MARK: - 静默重登

enum Relogin12Outcome {
    case refreshed(String)
    case rejected
    case failed(Error)
}

final class AuthKeeper12 {

    static let shared = AuthKeeper12()

    private let lock = NSRecursiveLock()
    private var busy = false

    private init() {}

    func noteLoginSuccess() {
        // 服务端没有 refresh 接口，凭证在登录时已经写进 Keychain，这里不用额外动作
    }

    /// 切账号：清掉上一个账号留下的在途标记
    func reset() {
        lock.lock(); busy = false; lock.unlock()
    }

    func invalidate() {
        Vault.forget()
        Prefs.clearAccount()
    }

    /// 401 时调用：用 Keychain 里的账号密码重新登录一次
    func relogin() -> Relogin12Outcome {
        lock.lock()
        if busy {
            lock.unlock()
            return .failed(RpcError.http(0, "正在重新登录，稍后再试"))
        }
        busy = true
        lock.unlock()

        defer {
            lock.lock(); busy = false; lock.unlock()
        }

        guard let credential = Vault.load(),
              !credential.username.isEmpty, !credential.password.isEmpty else {
            return .rejected
        }
        do {
            let params: [String: Any] = [
                "username": credential.username,
                "password": credential.password,
                "model": oc12DeviceModel(),
                "os_version": oc12OSVersion(),
                "client_version": "1.0.0-ocnext",
            ]
            let r = try Rpc12.shared.call("auth.login", params, allowRelogin: false)
            let body = r.o("user") ?? r
            var access = r.firstString("access_token", "token")
            if access.isEmpty { access = body.firstString("access_token", "token") }
            guard !access.isEmpty else { return .rejected }
            Prefs.token = access
            Prefs.refreshToken = r.firstString("refresh_token")
            let profile = UserProfile.from(body)
            if profile.uid > 0 { Prefs.uid = profile.uid }
            if !profile.nickname.isEmpty { Prefs.nickname = profile.nickname }
            if !profile.avatar.isEmpty { Prefs.avatar = profile.avatar }
            return .refreshed(access)
        } catch let error as RpcError {
            switch error.code {
            case "INVALID_CREDENTIALS", "USER_NOT_FOUND", "ACCOUNT_BANNED":
                return .rejected
            default:
                return .failed(error)
            }
        } catch {
            return .failed(error)
        }
    }
}
