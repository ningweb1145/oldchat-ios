import Foundation

/// 地址模型：
/// - `entryHost` 是用户看到的「服务器地址」，也是 bootstrap.json 的固定入口（默认 http://oc.mcl0.cn）
/// - `apiHost` 是真正跑 /v3/rpc 的接口地址，由分发节点下发
/// 两者不能混用：分发节点只认 /bootstrap.json，直接打 /v3 会回 404。
enum Prefs {

    private static let d = UserDefaults.standard

    static let entryDefault = "http://oc.mcl0.cn"
    /// 分发节点和缓存都拿不到时的最后兜底
    static let fallbackBase = URL(string: "http://39.106.204.155")!

    // MARK: - 地址

    /// 旧版本直接把接口地址存在 oc.base，升级后挪到 entry 并让新逻辑重新解析
    static func migrate() {
        guard !d.bool(forKey: "oc.addr.v2") else { return }
        if let old = d.string(forKey: "oc.base"), !old.isEmpty {
            d.set(old, forKey: "oc.entry")
        }
        d.removeObject(forKey: "oc.base")
        d.set(true, forKey: "oc.addr.v2")
    }

    /// 分发入口，界面里显示的就是它
    static var entryHost: String {
        get { d.string(forKey: "oc.entry") ?? entryDefault }
        set { d.set(newValue, forKey: "oc.entry") }
    }

    /// bootstrap 解析出的接口地址
    static var apiHost: String {
        get { d.string(forKey: "oc.api") ?? "" }
        set { d.set(newValue, forKey: "oc.api") }
    }

    /// 用户手动指定接口地址时，不再被 bootstrap 覆盖
    static var manualBase: Bool {
        get { d.bool(forKey: "oc.base.manual") }
        set { d.set(newValue, forKey: "oc.base.manual") }
    }

    static var entryURL: URL { URL(string: entryHost) ?? URL(string: entryDefault)! }

    static var baseURL: URL {
        if let raw = URL(string: apiHost), raw.host != nil { return raw }
        if let raw = URL(string: entryHost), raw.host != nil { return raw }
        return fallbackBase
    }

    /// 当前展示用：入口 → 接口
    static var addressSummary: String {
        let entry = short(entryHost)
        guard !apiHost.isEmpty else { return entry }
        let api = short(apiHost)
        return api == entry ? entry : "\(entry) → \(api)"
    }

    static func short(_ raw: String) -> String {
        raw.replacingOccurrences(of: "https://", with: "")
            .replacingOccurrences(of: "http://", with: "")
            .trimmingCharacters(in: CharacterSet(charactersIn: "/"))
    }

    // MARK: - 账号

    static var token: String {
        get { d.string(forKey: "oc.token") ?? "" }
        set { d.set(newValue, forKey: "oc.token") }
    }

    static var refreshToken: String {
        get { d.string(forKey: "oc.refresh") ?? "" }
        set { d.set(newValue, forKey: "oc.refresh") }
    }

    static var uid: Int {
        get { d.integer(forKey: "oc.uid") }
        set { d.set(newValue, forKey: "oc.uid") }
    }

    static var username: String {
        get { d.string(forKey: "oc.username") ?? "" }
        set { d.set(newValue, forKey: "oc.username") }
    }

    /// 上次登录用的用户名，退出登录时**不清**，用来预填登录框
    static var lastUsername: String {
        get { d.string(forKey: "oc.lastUser") ?? "" }
        set { d.set(newValue, forKey: "oc.lastUser") }
    }

    static var nickname: String {
        get { d.string(forKey: "oc.nickname") ?? "" }
        set { d.set(newValue, forKey: "oc.nickname") }
    }

    static var avatar: String {
        get { d.string(forKey: "oc.avatar") ?? "" }
        set { d.set(newValue, forKey: "oc.avatar") }
    }

    static var signature: String {
        get { d.string(forKey: "oc.signature") ?? "" }
        set { d.set(newValue, forKey: "oc.signature") }
    }

    /// 注册时绑定的邮箱，服务端从 1.0.28 起强制要求
    static var email: String {
        get { d.string(forKey: "oc.email") ?? "" }
        set { d.set(newValue, forKey: "oc.email") }
    }

    static var pts: Int {
        get { d.integer(forKey: "oc.pts") }
        set { d.set(newValue, forKey: "oc.pts") }
    }

    /// 旧币余额，红包领取/发送后服务端会回新的值
    static var coins: Int {
        get { d.integer(forKey: "oc.coins") }
        set { d.set(newValue, forKey: "oc.coins") }
    }

    /// 称号：登录响应里的 user_title，佩戴后服务端会回写
    static var userTitle: String {
        get { d.string(forKey: "oc.title") ?? "" }
        set { d.set(newValue, forKey: "oc.title") }
    }

    /// 信誉分
    static var reputation: Int {
        get { d.integer(forKey: "oc.reputation") }
        set { d.set(newValue, forKey: "oc.reputation") }
    }

    // MARK: - 外观

    /// 主题种子色（十六进制），默认蓝
    static var themeSeed: String {
        get { d.string(forKey: "oc.theme.seed") ?? M3.defaultSeed }
        set { d.set(newValue, forKey: "oc.theme.seed") }
    }

    /// 0 跟随系统 / 1 浅色 / 2 深色
    static var themeMode: Int {
        get { d.integer(forKey: "oc.theme.mode") }
        set { d.set(newValue, forKey: "oc.theme.mode") }
    }

    static var loggedIn: Bool { !token.isEmpty && uid > 0 }

    static func clearAccount() {
        ["oc.token", "oc.refresh", "oc.uid", "oc.username", "oc.nickname",
         "oc.avatar", "oc.signature", "oc.email", "oc.pts", "oc.coins",
         "oc.title", "oc.reputation"].forEach { d.removeObject(forKey: $0) }
    }

    // MARK: - 公钥缓存（bootstrap 拿不到 keys 时的兜底）

    static func cacheKeys(keyID: Int, hex: String) {
        d.set(keyID, forKey: "oc.key.id")
        d.set(hex, forKey: "oc.key.hex")
    }

    static func cachedKeys() -> Noise.Keys? {
        let id = d.integer(forKey: "oc.key.id")
        guard id > 0, let hex = d.string(forKey: "oc.key.hex"), let pub = Data(hexString: hex) else { return nil }
        return Noise.Keys(keyID: id, serverPub: pub)
    }
}

/// 分发配置：主服务器、公告、更新、公钥。
enum Bootstrap {

    struct Announcement {
        let id: String
        let title: String
        let body: String
        let force: Bool
    }

    struct Update {
        let versionCode: Int
        let versionName: String
        let changelog: String
        let apkURL: String
    }

    struct Result {
        var base: URL?
        var announcement: Announcement?
        var update: Update?
        var keysOK = false
    }

    /// 拉一次 bootstrap.json。失败不抛错，界面继续用本地缓存的接口地址。
    static func load(timeout: TimeInterval = 8) async -> Result {
        var out = Result()
        guard let data = try? await HTTP.get(entryURL().appendingPathComponent("bootstrap.json"), timeout: timeout),
              let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            return out
        }
        return apply(obj, to: &out)
    }

    private static func entryURL() -> URL {
        // 用户可能把 api 地址填进了入口，这里优先用入口，不行再退回默认分发节点
        let raw = Prefs.entryHost.isEmpty ? Prefs.entryDefault : Prefs.entryHost
        return URL(string: raw) ?? URL(string: Prefs.entryDefault)!
    }

    private static func apply(_ obj: [String: Any], to out: inout Result) -> Result {
        if let raw = obj["base_url"] as? String, let url = URL(string: raw), url.host != nil {
            out.base = url
            if !Prefs.manualBase, url.absoluteString != Prefs.apiHost {
                Prefs.apiHost = url.absoluteString
                postHostChanged()
            }
        }

        if let list = obj["server_keys"] as? [[String: Any]],
           let active = list.first(where: { ($0["active"] as? Bool) ?? false }),
           let hex = active["public_hex"] as? String,
           let id = (active["key_id"] as? NSNumber)?.intValue {
            Prefs.cacheKeys(keyID: id, hex: hex)
            out.keysOK = true
        }

        if let a = obj["announcement"] as? [String: Any] {
            let id = a["id"] as? String ?? ""
            let body = a["body"] as? String ?? ""
            if !id.isEmpty, !body.isEmpty {
                out.announcement = Announcement(id: id,
                                                title: a["title"] as? String ?? "系统公告",
                                                body: body,
                                                force: a["force"] as? Bool ?? false)
            }
        }

        if let u = obj["update"] as? [String: Any], let code = (u["version_code"] as? NSNumber)?.intValue {
            out.update = Update(versionCode: code,
                                versionName: u["version_name"] as? String ?? "\(code)",
                                changelog: u["changelog"] as? String ?? "",
                                apkURL: u["apk_url"] as? String ?? "")
        }
        return out
    }

    /// 只取 base_url：给「入口地址不是接口地址」的情况用
    static func resolveBase(from entry: URL, timeout: TimeInterval = 6) async -> URL? {
        guard let data = try? await HTTP.get(entry.appendingPathComponent("bootstrap.json"), timeout: timeout),
              let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let raw = obj["base_url"] as? String,
              let url = URL(string: raw), url.host != nil else { return nil }
        return url
    }

    private static func postHostChanged() {
        NotificationCenter.default.post(name: .oldchatHostChanged, object: nil)
    }
}

/// 地址探测：分清「接口节点」和「分发节点」
enum Server {

    /// 能不能直接当接口用：/v3/keys 回 200 且带 key
    static func probe(_ base: URL, timeout: TimeInterval = 5) async -> Bool {
        guard let data = try? await HTTP.get(base.appendingPathComponent("v3/keys"), timeout: timeout),
              let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let keys = obj["keys"] as? [[String: Any]], !keys.isEmpty else { return false }
        return true
    }

    /// 把任意用户输入解析成可用接口地址；同时写回 Prefs.apiHost
    @discardableResult
    static func resolve(force: Bool = false) async -> URL? {
        if !force, Prefs.manualBase, let url = URL(string: Prefs.apiHost), url.host != nil, await probe(url) {
            return url
        }

        let entry = Prefs.entryURL

        // 1. 入口本身就能当接口（用户直接填了 IP / 接口域名）
        if await probe(entry) {
            return remember(entry)
        }

        // 2. 入口是分发节点：读它的 bootstrap.json
        if let base = await Bootstrap.resolveBase(from: entry), await probe(base) {
            return remember(base)
        }

        // 3. 上次解析出来的地址还能用
        if let cached = URL(string: Prefs.apiHost), cached.host != nil, await probe(cached) {
            return cached
        }

        // 4. 最后兜底
        return nil
    }

    private static func remember(_ url: URL) -> URL {
        // 解析结果就是要用的接口地址，即使是手动模式也覆盖，否则会一直打 404
        if url.absoluteString != Prefs.apiHost {
            Prefs.apiHost = url.absoluteString
            NotificationCenter.default.post(name: .oldchatHostChanged, object: nil)
        }
        return url
    }
}

extension Notification.Name {
    static let oldchatHostChanged = Notification.Name("oc.host.changed")
    static let oldchatAuthExpired = Notification.Name("oc.auth.expired")
}
