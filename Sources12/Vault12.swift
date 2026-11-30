import Foundation
#if canImport(Security)
import Security
#endif

/// 登录凭据（用户名 + 密码）存 Keychain。
///
/// 为什么要存密码：服务端没有独立的 refresh 接口——`refresh_token` 只是被保存下来，
/// `access_token` 一过期就只能重新 `auth.login`。想做到「无感续期」，只有把密码留着。
enum Vault {

    private static let service = "cn.mcl0.oldchat.vault"
    private static let account = "primary"

    struct Credential {
        var username: String
        var password: String
    }

    #if canImport(Security)
    private static var baseQuery: [String: Any] {
        [kSecClass as String: kSecClassGenericPassword,
         kSecAttrService as String: service,
         kSecAttrAccount as String: account]
    }
    #endif

    static func save(username: String, password: String) {
        guard !username.isEmpty, !password.isEmpty else { return }
        Prefs.lastUsername = username
        let payload: [String: Any] = ["u": username, "p": password]
        guard let data = try? JSONSerialization.data(withJSONObject: payload) else { return }

        #if canImport(Security)
        var query = baseQuery
        query[kSecValueData as String] = data
        query[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly

        SecItemDelete(baseQuery as CFDictionary)
        let status = SecItemAdd(query as CFDictionary, nil)
        #else
        let status: Int32 = -1
        #endif
        if status != 0 {
            // Keychain 不可用（越狱/描述文件问题）时退到 UserDefaults，
            // 至少比每次都要重输密码强；同时保证功能不因此断掉
            UserDefaults.standard.set(data, forKey: "oc.vault.fallback")
        }

        // 顺手写进账号簿，多账号切换时直接用
        AccountBook.captureCurrent(username: username, password: password)
    }

    static func load() -> Credential? {
        var data: Data?
        #if canImport(Security)
        var query = baseQuery
        query[kSecReturnData as String] = true
        query[kSecMatchLimit as String] = kSecMatchLimitOne

        var item: CFTypeRef?
        if SecItemCopyMatching(query as CFDictionary, &item) == errSecSuccess {
            data = item as? Data
        }
        #endif
        if data == nil { data = UserDefaults.standard.data(forKey: "oc.vault.fallback") }
        guard let data,
              let obj = try? JSONSerialization.jsonObject(with: data) as? [String: String],
              let u = obj["u"], let p = obj["p"], !u.isEmpty, !p.isEmpty else { return nil }
        return Credential(username: u, password: p)
    }

    static func forget() {
        #if canImport(Security)
        SecItemDelete(baseQuery as CFDictionary)
        #endif
        UserDefaults.standard.removeObject(forKey: "oc.vault.fallback")
    }

    static var hasCredential: Bool { load() != nil }

    // MARK: - JWT

    /// 1.0.40 的 access_token 是 JWT，过期时间在第二段的 `exp` 里（绝对秒）。
    static func jwtExpiry(_ token: String) -> Date? {
        let parts = token.split(separator: ".")
        guard parts.count >= 2 else { return nil }
        var b64 = String(parts[1])
            .replacingOccurrences(of: "-", with: "+")
            .replacingOccurrences(of: "_", with: "/")
        while b64.count % 4 != 0 { b64 += "=" }
        guard let data = Data(base64Encoded: b64),
              let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return nil }
        let exp: Double
        if let n = obj["exp"] as? NSNumber { exp = n.doubleValue }
        else if let s = obj["exp"] as? String, let n = Double(s) { exp = n }
        else { return nil }
        guard exp > 0 else { return nil }
        return Date(timeIntervalSince1970: exp)
    }
}
