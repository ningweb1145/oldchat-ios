import Foundation
import Security

/// 一个已保存的登录账号。
///
/// 服务端没有独立的 refresh 接口，access_token 过期后只能重新 `auth.login`，
/// 所以这里必须连密码一起留着（Keychain 里，和 Vault 同一套存储策略）。
struct Account: Codable, Identifiable, Equatable {
    var uid: Int
    var username: String
    var password: String
    var nickname: String
    var avatar: String
    /// 用户填的服务器入口（分发地址）
    var entry: String
    /// 上次解析出的接口地址，切回来时先用它，省一次 bootstrap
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

    /// 服务端换了昵称/头像，账号簿里跟着更新
    mutating func refresh(from profile: UserProfile) {
        if !profile.nickname.isEmpty { nickname = profile.nickname }
        if !profile.avatar.isEmpty { avatar = profile.avatar }
    }
}

/// 账号簿：Keychain 里一条 JSON 数组，最多留 8 个，按最近使用排序。
enum AccountBook {

    private static let service = "cn.mcl0.oldchat.accounts"
    private static let key = "list"
    private static let fallbackKey = "oc.accounts.fallback"
    private static let currentKey = "oc.account.current"
    private static let limit = 8

    private static var d: UserDefaults { .standard }

    // MARK: - 存储

    private static var query: [String: Any] {
        [kSecClass as String: kSecClassGenericPassword,
         kSecAttrService as String: service,
         kSecAttrAccount as String: key]
    }

    private static func readData() -> Data? {
        var q = query
        q[kSecReturnData as String] = true
        q[kSecMatchLimit as String] = kSecMatchLimitOne
        var item: CFTypeRef?
        if SecItemCopyMatching(q as CFDictionary, &item) == errSecSuccess, let data = item as? Data {
            return data
        }
        return d.data(forKey: fallbackKey)
    }

    private static func writeData(_ data: Data) {
        var q = query
        q[kSecValueData as String] = data
        q[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        SecItemDelete(query as CFDictionary)
        if SecItemAdd(q as CFDictionary, nil) != errSecSuccess {
            // Keychain 不可用（越狱 / 描述文件异常）时退到 UserDefaults，至少功能不断
            d.set(data, forKey: fallbackKey)
        }
    }

    static var all: [Account] {
        guard let data = readData(),
              let list = try? JSONDecoder().decode([Account].self, from: data) else { return [] }
        return list.sorted { $0.updatedAt > $1.updatedAt }
    }

    static var count: Int { all.count }

    // MARK: - 当前账号

    static var currentUID: Int {
        get { d.integer(forKey: currentKey) }
        set { d.set(newValue, forKey: currentKey) }
    }

    static var current: Account? { all.first { $0.uid == currentUID } }

    static func setCurrent(_ uid: Int) { currentUID = uid }

    // MARK: - 增删改

    static func upsert(_ account: Account) {
        guard account.uid > 0, !account.username.isEmpty else { return }
        var list = all.filter { $0.uid != account.uid }
        list.insert(account, at: 0)
        if list.count > limit { list = Array(list.prefix(limit)) }
        if let data = try? JSONEncoder().encode(list) { writeData(data) }
        if currentUID == 0 { currentUID = account.uid }
    }

    /// 把当前 Prefs 里的登录态写回账号簿（登录成功、切走账号、退出前都调一次）
    static func captureCurrent(username: String? = nil, password: String? = nil) {
        guard Prefs.uid > 0 else { return }
        let name = username ?? (Prefs.username.isEmpty ? Prefs.lastUsername : Prefs.username)
        guard !name.isEmpty else { return }
        var account = all.first { $0.uid == Prefs.uid }
            ?? Account(uid: Prefs.uid, username: name, password: password ?? "")
        account.username = name
        if let p = password, !p.isEmpty { account.password = p }
        if account.password.isEmpty {
            // 密码只能来自 Keychain，拿不到就不要覆盖已有的那份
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
