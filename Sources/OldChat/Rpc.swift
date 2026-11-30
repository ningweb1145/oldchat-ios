import Foundation

/// RPC 错误：分成「服务端业务错误」与「通道错误」两类，界面按需展示。
enum RpcError: LocalizedError {
    case api(String, String)
    case http(Int, String)
    case flood(Int)
    case unauthorized
    case malformed(String)
    case notReady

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
        case .notReady:
            return "连接尚未就绪"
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
        case "EMAIL_SEND_FAILED", "EMAIL_NOT_CONFIGURED": return "服务端发信失败，稍后再试"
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

/// 全部业务请求都从这里出去：串行化会话状态、批量 RPC、失败重握手。
actor Rpc {

    static let shared = Rpc()

    private var base: URL
    private var session: Noise.Session?
    private var inflight: Task<Noise.Session, Error>?

    init() {
        base = Prefs.baseURL
    }

    /// 换服务器：旧会话必须丢掉，否则 session id 对不上。
    /// 做成 nonisolated，界面可以直接在同步上下文里调用。
    nonisolated func setBase(_ url: URL) {
        Task { await self.applyBase(url) }
    }

    private func applyBase(_ url: URL) {
        base = url
        session = nil
        inflight?.cancel()
        inflight = nil
    }

    /// 切账号：旧账号的会话、base、在途握手全部作废，
    /// 下一次调用会按新的 Prefs 重新握手。
    func resetForSwitch() {
        base = Prefs.baseURL
        session = nil
        inflight?.cancel()
        inflight = nil
    }

    var currentBase: URL { base }

    private func ensure() async throws -> Noise.Session {
        if let s = session, Date() < s.rekeyAt.addingTimeInterval(-30) {
            return s
        }
        if let task = inflight {
            return try await task.value
        }
        let task = Task<Noise.Session, Error> { try await self.openSession() }
        inflight = task
        do {
            let fresh = try await task.value
            session = fresh
            inflight = nil
            return fresh
        } catch {
            inflight = nil
            throw error
        }
    }

    /// 握手前先确认打的是接口节点。分发节点只认 /bootstrap.json，
    /// 直接打 /v3 会回 Go 的 `404 page not found`，这里自动改解析一次。
    private func openSession() async throws -> Noise.Session {
        if let cached = URL(string: Prefs.apiHost), cached.host != nil {
            base = cached          // 后续 post 用的是这个地址，必须先对齐
            do {
                return try await Noise.handshake(base: cached)
            } catch {
                guard Self.missingRoute(error) else { throw error }
            }
        }

        guard let resolved = await Server.resolve(force: true) else {
            throw RpcError.http(404, "解析不到可用的接口地址，检查网络或换服务器")
        }
        base = resolved
        return try await Noise.handshake(base: resolved)
    }

    private static func missingRoute(_ error: Error) -> Bool {
        if case HTTP.Failure.status(let code, _) = error { return code == 404 || code == 405 }
        if case RpcError.http(let code, _) = error { return code == 404 || code == 405 }
        return false
    }

    // MARK: - 调用

    func call(_ method: String, _ params: [String: Any] = [:],
              token: String? = nil, attempt: Int = 0,
              relogin: Bool = true) async throws -> [String: Any] {
        var s = try await ensure()

        var payload: [String: Any] = [
            "calls": [["id": 1, "m": method, "p": params]]
        ]
        if let token, !token.isEmpty { payload["token"] = token }

        let json: Data
        do {
            json = try JSONSerialization.data(withJSONObject: payload)
        } catch {
            throw RpcError.malformed("本地请求序列化失败")
        }

        let frame = try Noise.sealJSON(json, session: &s, resume: false)
        session = s

        let resp: Data
        do {
            resp = try await HTTP.post(base.appendingPathComponent("v3/rpc"),
                                       body: frame, contentType: "application/octet-stream")
        } catch HTTP.Failure.status(let code, let text) {
            if code == 429 {
                throw RpcError.flood(Self.floodSeconds(text))
            }
            if code == 401 || code == 403 {
                if text.contains("UNAUTHORIZED") || code == 401 {
                    return try await recover(method, params, attempt: attempt, allow: relogin)
                }
                throw RpcError.http(code, text)
            }
            throw RpcError.http(code, text)
        } catch {
            throw RpcError.http(0, error.localizedDescription)
        }

        let plain: Data
        do {
            plain = try Noise.openServerFrame(resp, session: s)
        } catch {
            // 会话密钥对不上（服务端重启 / 换了 key）时，重握手一次比直接报错有用
            if attempt < 1, let nf = error as? Noise.Failure, case .crypto = nf {
                session = nil
                return try await call(method, params, token: token, attempt: attempt + 1)
            }
            throw error
        }
        guard let obj = try? JSONSerialization.jsonObject(with: plain) as? [String: Any] else {
            WireLog.shared.add("\(method) · \(resp.count)B · 明文不是 JSON：\(previewText(plain, limit: 100))")
            throw RpcError.malformed("返回不是 JSON 对象（\(resp.count) 字节）\(previewText(plain, limit: 120))")
        }
        guard let results = obj["results"] as? [[String: Any]], let first = results.first else {
            // 顶层直接是错误对象时，把服务端原话带出来，别只丢一句「格式异常」
            if let err = obj["err"] as? String {
                WireLog.shared.add("\(method) · \(resp.count)B · 顶层 \(err)")
                throw RpcError.api(err, obj["msg"] as? String ?? previewText(plain, limit: 100))
            }
            WireLog.shared.add("\(method) · \(resp.count)B · 缺 results：\(previewText(plain, limit: 100))")
            throw RpcError.malformed("缺少 results 字段\(previewText(plain, limit: 120))")
        }
        WireLog.shared.add("\(method) · \(resp.count)B · ok=\((first["ok"] as? Bool) == true)")

        if (first["ok"] as? Bool) == true {
            if let r = first["r"] as? [String: Any] { return r }
            if let list = first["r"] as? [Any] { return ["items": list] }
            return [:]
        }

        let code = first["err"] as? String ?? "UNKNOWN"
        // 会话票据过期 / 被判重放：清掉会话重来，最多两次
        if (code == "SESSION_REQUIRED" || code == "REPLAY_DETECTED") && attempt < 2 {
            session = nil
            return try await call(method, params, token: token, attempt: attempt + 1)
        }
        if code == "UNAUTHORIZED" {
            return try await recover(method, params, attempt: attempt, allow: relogin)
        }
        throw RpcError.api(code, first["msg"] as? String ?? "")
    }

    /// 令牌失效的统一出口：先试静默重登，成功就重放原请求；失败才真正登出。
    /// `allow == false` 时说明这条请求本身是 auth.login，不能再触发重登（否则递归）。
    private func recover(_ method: String, _ params: [String: Any],
                         attempt: Int, allow: Bool) async throws -> [String: Any] {
        guard allow else {
            NotificationCenter.default.post(name: .oldchatAuthExpired, object: nil)
            throw RpcError.unauthorized
        }
        let outcome = await AuthKeeper.shared.relogin()
        switch outcome {
        case .refreshed(let token):
            WireLog.shared.add("\(method) · 令牌过期，已静默重登")
            return try await call(method, params, token: token, attempt: attempt, relogin: false)

        case .rejected:
            NotificationCenter.default.post(name: .oldchatAuthExpired, object: nil)
            throw RpcError.unauthorized

        case .failed(let error):
            // 网络抖动不是登录失效，别把用户踢回登录页
            throw error
        }
    }

    /// 一次带多条，返回与 calls 顺序一致的 (ok, result/error)
    func batch(_ calls: [(String, [String: Any])], token: String?,
               relogin: Bool = true) async throws -> [[String: Any]] {
        var s = try await ensure()
        let list: [[String: Any]] = calls.enumerated().map { idx, item in
            ["id": idx + 1, "m": item.0, "p": item.1]
        }
        var payload: [String: Any] = ["calls": list]
        if let token, !token.isEmpty { payload["token"] = token }

        let json = try JSONSerialization.data(withJSONObject: payload)
        let frame = try Noise.sealJSON(json, session: &s, resume: false)
        session = s

        let resp = try await HTTP.post(base.appendingPathComponent("v3/rpc"),
                                       body: frame, contentType: "application/octet-stream")
        let plain = try Noise.openServerFrame(resp, session: s)
        guard let obj = try? JSONSerialization.jsonObject(with: plain) as? [String: Any],
              let results = obj["results"] as? [[String: Any]] else {
            WireLog.shared.add("batch(\(calls.count)) · \(resp.count)B · 解析失败：\(previewText(plain, limit: 100))")
            throw RpcError.malformed("批量返回结构不对（\(resp.count) 字节）\(previewText(plain, limit: 120))")
        }
        WireLog.shared.add("batch(\(calls.count)) · \(resp.count)B · \(results.count) 条")

        // 批里任意一条是 UNAUTHORIZED，说明整批令牌都过期了，重登后重放
        let expired = results.contains { ($0["err"] as? String) == "UNAUTHORIZED" }
        if expired {
            guard relogin else {
                NotificationCenter.default.post(name: .oldchatAuthExpired, object: nil)
                throw RpcError.unauthorized
            }
            let outcome = await AuthKeeper.shared.relogin()
            switch outcome {
            case .refreshed(let fresh):
                WireLog.shared.add("batch(\(calls.count)) · 令牌过期，已静默重登")
                return try await batch(calls, token: fresh, relogin: false)
            case .rejected:
                NotificationCenter.default.post(name: .oldchatAuthExpired, object: nil)
                throw RpcError.unauthorized
            case .failed(let error):
                throw error
            }
        }
        return results
    }

    // MARK: - WebSocket 用

    func sealWS(_ json: Data, resume: Bool = false) async throws -> Data {
        var s = try await ensure()
        let frame = try Noise.sealJSON(json, session: &s, resume: resume)
        session = s
        return frame
    }

    func openWS(_ frame: Data) async throws -> [String: Any] {
        guard let s = session else { throw RpcError.notReady }
        let plain = try Noise.openServerFrame(frame, session: s)
        guard let obj = try? JSONSerialization.jsonObject(with: plain) as? [String: Any] else {
            throw RpcError.malformed("WS 帧不是 JSON：\(previewText(plain, limit: 80))")
        }
        return obj
    }

    private static func floodSeconds(_ text: String) -> Int {
        // 429 的响应体是纯文本 FLOOD_WAIT_12
        if let range = text.range(of: "FLOOD_WAIT_") {
            let tail = text[range.upperBound...].prefix { $0.isNumber }
            if let n = Int(tail) { return max(1, n) }
        }
        return 3
    }
}
