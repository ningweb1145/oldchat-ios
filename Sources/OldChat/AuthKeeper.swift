import Foundation
import UIKit

/// 静默重登录。
///
/// 触发点有三处：
/// 1. 任意 RPC 返回 `UNAUTHORIZED` / HTTP 401；
/// 2. WS 推 `{"type":"error","err":"UNAUTHORIZED"}`；
/// 3. 冷启动时发现 JWT 已过期（或剩不到 5 分钟）。
///
/// 并发收敛：同时有 8 个请求失败，只会打一次 `auth.login`。
actor AuthKeeper {

    static let shared = AuthKeeper()

    enum Outcome {
        case refreshed(String)
        /// 服务端明确说账号密码不对，凭证作废
        case rejected
        /// 网络/服务器临时故障，凭证保留，下次再试
        case failed(Error)
    }

    private var inflight: Task<String, Error>?
    private var rejected = false
    private var lastAttempt = Date.distantPast

    // MARK: - 过期判断

    nonisolated static var tokenExpired: Bool {
        let token = Prefs.token
        guard !token.isEmpty else { return true }
        guard let exp = Vault.jwtExpiry(token) else {
            // 不是 JWT（老服务端）就退回「有没有 token」的判断
            return false
        }
        // 提前 5 分钟算过期，避免请求发到一半失效
        return Date().addingTimeInterval(300) >= exp
    }

    func noteLoginSuccess() {
        rejected = false
        lastAttempt = Date()
    }

    /// 切账号：上一个账号留下的「凭证被拒」标记和在途重登都要清掉，
    /// 否则新账号的第一次请求会被直接判成 rejected。
    func reset() {
        inflight?.cancel()
        inflight = nil
        rejected = false
        lastAttempt = .distantPast
    }

    /// 账号密码被拒 / 用户主动退出：作废凭证，别再拿它去撞服务器
    func invalidate(reason: Rejection) {
        switch reason {
        case .credentials:
            rejected = true
            Vault.forget()
        case .manual:
            rejected = true
            Vault.forget()
            inflight?.cancel()
            inflight = nil
        }
    }

    enum Rejection { case credentials, manual }

    // MARK: - 重登

    func relogin() async -> Outcome {
        if let t = inflight {
            do { return .refreshed(try await t.value) }
            catch { return .failed(error) }
        }
        guard !rejected else { return .rejected }
        guard let cred = Vault.load() else { return .rejected }

        // 两秒内重复触发直接放弃，避免 401 风暴把账号打进风控
        if Date().timeIntervalSince(lastAttempt) < 2, Prefs.token.isEmpty {
            return .failed(RpcError.notReady)
        }
        lastAttempt = Date()

        let task = Task<String, Error> { try await AuthKeeper.perform(cred) }
        inflight = task
        do {
            let token = try await task.value
            inflight = nil
            rejected = false
            return .refreshed(token)
        } catch {
            inflight = nil
            if AuthKeeper.isCredentialError(error) {
                rejected = true
                Vault.forget()
                return .rejected
            }
            return .failed(error)
        }
    }

    private static func isCredentialError(_ error: Error) -> Bool {
        guard case RpcError.api(let code, _) = error else {
            if case RpcError.unauthorized = error { return true }
            return false
        }
        return code == "INVALID_CREDENTIALS" || code == "USER_NOT_FOUND"
            || code == "EMAIL_REQUIRED" || code == "ACCOUNT_BANNED"
    }

    private static func perform(_ cred: Vault.Credential) async throws -> String {
        let device = await MainActor.run { () -> (String, String) in
            var model = UIDevice.current.model
            if model.isEmpty { model = "iPhone" }
            return (model, "iOS \(UIDevice.current.systemVersion)")
        }
        let params: [String: Any] = [
            "username": cred.username,
            "password": cred.password,
            "model": device.0,
            "os_version": device.1,
            "client_version": "1.0.0-ocnext",
        ]
        // relogin: false —— 这条请求自己绝不能再触发重登，否则递归
        let r = try await Rpc.shared.call("auth.login", params, token: nil, relogin: false)

        let body = r.o("user") ?? r
        var token = r.firstString("access_token", "token")
        if token.isEmpty { token = body.firstString("access_token", "token") }
        guard !token.isEmpty else {
            throw RpcError.malformed("登录响应里没有令牌")
        }

        // 换上的新令牌要立刻落盘，后面的重试请求才能带上
        Prefs.token = token
        let refresh = r.firstString("refresh_token")
        if !refresh.isEmpty { Prefs.refreshToken = refresh }
        let uid = body.firstInt("user_id", "uid", "id")
        if uid > 0 { Prefs.uid = uid }
        let name = body.firstString("username")
        if !name.isEmpty { Prefs.username = name }
        let nick = body.firstString("nickname", "display_name")
        if !nick.isEmpty { Prefs.nickname = nick }
        let avatar = body.firstString("avatar_url", "avatar")
        if !avatar.isEmpty { Prefs.avatar = avatar }
        let title = r.firstString("user_title")
        if !title.isEmpty { Prefs.userTitle = title }

        return token
    }
}
