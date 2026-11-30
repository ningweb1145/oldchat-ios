//
//  Accounts12.swift
//  多账号：账号簿（Keychain 里一条 JSON 数组）+ 切换逻辑的共享类型。
//

import Foundation
#if canImport(Security)
import Security
#endif

/// 一个已保存的登录账号。
/// 服务端没有 refresh 接口，token 过期只能重新 `auth.login`，所以密码必须留着。
struct Account: Codable, Identifiable, Equatable {
    var uid: Int
    var username: String
    var password: String
    var nickname: String
    var avatar: String
    var entry: String
    var api: String
    var updatedAt: Double

    var id: Int { uid }
    var display: String { nickname.isEmpty ? username : nickname }

    init(uid: Int, username: String, password: String, nickname: String = "",
         avatar: String = "", entry: String = "", api: String = "",
         updatedAt: Double = Date().timeIntervalSince1970) {
        self.uid = uid
        self.username = username
        self.password = password
        self.nickname = nickname
        self.avatar = avatar
        self.entry = entry
        self.api = api
        self.updatedAt = updatedAt
    }

    mutating func refresh(from profile: UserProfile) {
        if !profile.nickname.isEmpty { nickname = profile.nickname }
        if !profile.avatar.isEmpty { avatar = profile.avatar }
    }
}

enum AccountBook {

    private static let service = "cn.mcl0.oldchat.accounts"
    private static let key = "list"
    private static let fallbackKey = "oc.accounts.fallback"
    private static let currentKey = "oc.account.current"
    private static let limit = 8

    private static var d: UserDefaults { .standard }

    #if canImport(Security)
    private static var query: [String: Any] {
        [kSecClass as String: kSecClassGenericPassword,
         kSecAttrService as String: service,
         kSecAttrAccount as String: key]
    }
    #endif

    private static func readData() -> Data? {
        #if canImport(Security)
        var q = query
        q[kSecReturnData as String] = true
        q[kSecMatchLimit as String] = kSecMatchLimitOne
        var item: CFTypeRef?
        if SecItemCopyMatching(q as CFDictionary, &item) == errSecSuccess, let data = item as? Data {
            return data
        }
        #endif
        return d.data(forKey: fallbackKey)
    }

    private static func writeData(_ data: Data) {
        #if canImport(Security)
        var q = query
        q[kSecValueData as String] = data
        q[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        SecItemDelete(query as CFDictionary)
        if SecItemAdd(q as CFDictionary, nil) == errSecSuccess { return }
        #endif
        d.set(data, forKey: fallbackKey)
    }

    static var all: [Account] {
        guard let data = readData(),
              let list = try? JSONDecoder().decode([Account].self, from: data) else { return [] }
        return list.sorted { $0.updatedAt > $1.updatedAt }
    }

    static var count: Int { all.count }

    static var currentUID: Int {
        get { d.integer(forKey: currentKey) }
        set { d.set(newValue, forKey: currentKey) }
    }

    static var current: Account? { all.first { $0.uid == currentUID } }

    static func setCurrent(_ uid: Int) { currentUID = uid }

    static func upsert(_ account: Account) {
        guard account.uid > 0, !account.username.isEmpty else { return }
        var list = all.filter { $0.uid != account.uid }
        list.insert(account, at: 0)
        if list.count > limit { list = Array(list.prefix(limit)) }
        if let data = try? JSONEncoder().encode(list) { writeData(data) }
        if currentUID == 0 { currentUID = account.uid }
    }

    /// 把当前 Prefs 里的登录态写回账号簿
    static func captureCurrent(username: String? = nil, password: String? = nil) {
        guard Prefs.uid > 0 else { return }
        let name = username ?? (Prefs.username.isEmpty ? Prefs.lastUsername : Prefs.username)
        guard !name.isEmpty else { return }
        var account = all.first { $0.uid == Prefs.uid }
            ?? Account(uid: Prefs.uid, username: name, password: password ?? "")
        account.username = name
        if let p = password, !p.isEmpty { account.password = p }
        if account.password.isEmpty {
            if let cred = Vault.load(), cred.username == name { account.password = cred.password }
            guard !account.password.isEmpty else { return }
        }
        if !Prefs.nickname.isEmpty { account.nickname = Prefs.nickname }
        if !Prefs.avatar.isEmpty { account.avatar = Prefs.avatar }
        if !Prefs.entryHost.isEmpty { account.entry = Prefs.entryHost }
        account.api = Prefs.apiHost
        account.updatedAt = Date().timeIntervalSince1970
        currentUID = account.uid
        upsert(account)
    }

    static func remove(uid: Int) {
        var list = all
        list.removeAll { $0.uid == uid }
        if let data = try? JSONEncoder().encode(list) { writeData(data) }
        if currentUID == uid { currentUID = 0 }
    }

    static func touch(uid: Int) {
        var list = all
        guard let idx = list.firstIndex(where: { $0.uid == uid }) else { return }
        list[idx].updatedAt = Date().timeIntervalSince1970
        if let data = try? JSONEncoder().encode(list) { writeData(data) }
    }
}
