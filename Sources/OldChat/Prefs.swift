import Foundation

/// 本地持久化 + 服务器地址 + 分发配置。
enum Prefs {

    private static let d = UserDefaults.standard

    // MARK: - 服务器

    static let fallbackBase = URL(string: "http://39.106.204.155")!
    static var bootstrapURL: URL { URL(string: "http://oc.mcl0.cn/bootstrap.json")! }

    /// 用户可以在设置里改，改过之后不再被 bootstrap 覆盖
    static var baseHost: String {
        get { d.string(forKey: "oc.base") ?? fallbackBase.absoluteString }
        set { d.set(newValue, forKey: "oc.base") }
    }

    static var manualBase: Bool {
        get { d.bool(forKey: "oc.base.manual") }
        set { d.set(newValue, forKey: "oc.base.manual") }
    }

    static var baseURL: URL { URL(string: baseHost) ?? fallbackBase }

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

    static var pts: Int {
        get { d.integer(forKey: "oc.pts") }
        set { d.set(newValue, forKey: "oc.pts") }
    }

    static var loggedIn: Bool { !token.isEmpty && uid > 0 }

    static func clearAccount() {
        ["oc.token", "oc.refresh", "oc.uid", "oc.username", "oc.nickname",
         "oc.avatar", "oc.signature", "oc.pts"].forEach { d.removeObject(forKey: $0) }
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
    }

    /// 拉一次 bootstrap.json。失败不抛错，界面继续用本地缓存的主机地址。
    static func load() async -> Result {
        var out = Result()
        guard let data = try? await HTTP.get(Prefs.bootstrapURL, timeout: 8),
              let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            return out
        }

        if let raw = obj["base_url"] as? String, let url = URL(string: raw), url.host != nil {
            out.base = url
            if !Prefs.manualBase, url.absoluteString != Prefs.baseHost {
                Prefs.baseHost = url.absoluteString
                // 主机变了，旧会话作废
                NotificationCenter.default.post(name: .oldchatHostChanged, object: nil)
            }
        }

        if let list = obj["server_keys"] as? [[String: Any]],
           let active = list.first(where: { ($0["active"] as? Bool) ?? false }),
           let hex = active["public_hex"] as? String,
           let id = (active["key_id"] as? NSNumber)?.intValue {
            Prefs.cacheKeys(keyID: id, hex: hex)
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
}

extension Notification.Name {
    static let oldchatHostChanged = Notification.Name("oc.host.changed")
    static let oldchatAuthExpired = Notification.Name("oc.auth.expired")
}
