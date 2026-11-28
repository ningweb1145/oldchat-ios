import Foundation

/// RPC 错误：分成「服务端业务错误」与「通道错误」两类，界面按需展示。
enum RpcError: LocalizedError {
    case api(String, String)
    case http(Int, String)
    case flood(Int)
    case unauthorized
    case malformed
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
        case .malformed:
            return "服务端返回格式异常"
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
        case "USERNAME_TAKEN": return "用户名已被占用"
        case "PERMISSION_DENIED": return "没有权限"
        case "NOT_MEMBER": return "你不在这个群里"
        case "FLOOD_WAIT": return "操作太频繁"
        case "INVALID_CODE": return "验证码不正确"
        case "SESSION_REQUIRED", "REPLAY_DETECTED": return "加密会话已过期，正在重连"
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
              token: String? = nil, attempt: Int = 0) async throws -> [String: Any] {
        var s = try await ensure()

        var payload: [String: Any] = [
            "calls": [["id": 1, "m": method, "p": params]]
        ]
        if let token, !token.isEmpty { payload["token"] = token }

        let json: Data
        do {
            json = try JSONSerialization.data(withJSONObject: payload)
        } catch {
            throw RpcError.malformed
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
                if text.contains("UNAUTHORIZED") { throw RpcError.unauthorized }
                throw RpcError.http(code, text)
            }
            throw RpcError.http(code, text)
        } catch {
            throw RpcError.http(0, error.localizedDescription)
        }

        let plain = try Noise.openServerFrame(resp, session: s)
        guard let obj = try? JSONSerialization.jsonObject(with: plain) as? [String: Any],
              let results = obj["results"] as? [[String: Any]],
              let first = results.first else {
            throw RpcError.malformed
        }

        if (first["ok"] as? Bool) == true {
            return first["r"] as? [String: Any] ?? [:]
        }

        let code = first["err"] as? String ?? "UNKNOWN"
        // 会话票据过期 / 被判重放：清掉会话重来，最多两次
        if (code == "SESSION_REQUIRED" || code == "REPLAY_DETECTED") && attempt < 2 {
            session = nil
            return try await call(method, params, token: token, attempt: attempt + 1)
        }
        if code == "UNAUTHORIZED" {
            throw RpcError.unauthorized
        }
        throw RpcError.api(code, first["msg"] as? String ?? "")
    }

    /// 一次带多条，返回与 calls 顺序一致的 (ok, result/error)
    func batch(_ calls: [(String, [String: Any])], token: String?) async throws -> [[String: Any]] {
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
            throw RpcError.malformed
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
            throw RpcError.malformed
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
