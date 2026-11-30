import Foundation

/// 消息本地缓存。
///
/// 之前每冷启动都只剩服务端给的最近 40 条，翻两下就到底了。这里把看过/拉到的消息
/// 落到 Application Support，进会话先把上次的记录画出来，再拉网络增量，
/// 滚动到顶部时继续往更早翻。
enum MessageCache {
    private static let folder = "oc_messages"
    /// 每个会话最多留这么多条，避免无限长
    private static let keep = 400

    /// 每个账号一个子目录：uid 不同，记录互不干扰，切账号回来还能看到原来的
    private static func scope(_ uid: Int) -> String { uid > 0 ? "u\(uid)" : "guest" }

    private static var dir: URL? {
        guard let base = FileManager.default.urls(for: .applicationSupportDirectory,
                                                  in: .userDomainMask).first else { return nil }
        let root = base.appendingPathComponent(folder, isDirectory: true)
        let url = root.appendingPathComponent(scope(Prefs.uid), isDirectory: true)
        try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        migrateLegacy(root: root, to: url)
        return url
    }

    /// 老版本把 <chatID>.json 直接摊在 oc_messages 下，第一次分目录时挪进当前账号
    private static func migrateLegacy(root: URL, to url: URL) {
        guard Prefs.uid > 0 else { return }
        let key = "oc.messages.scoped"
        guard !UserDefaults.standard.bool(forKey: key) else { return }
        defer { UserDefaults.standard.set(true, forKey: key) }
        let fm = FileManager.default
        guard let items = try? fm.contentsOfDirectory(at: root, includingPropertiesForKeys: nil) else { return }
        for item in items where item.pathExtension == "json" {
            let target = url.appendingPathComponent(item.lastPathComponent)
            if !fm.fileExists(atPath: target.path) {
                try? fm.moveItem(at: item, to: target)
            }
        }
    }

    private static func file(_ chatID: Int) -> URL? {
        dir?.appendingPathComponent("\(chatID).json")
    }

    static func load(chatID: Int) -> [Message] {
        guard let url = file(chatID),
              let data = try? Data(contentsOf: url),
              let list = try? JSONSerialization.jsonObject(with: data) as? [[String: Any]] else { return [] }
        var out: [Message] = []
        for raw in list {
            let seq = raw.firstInt("seq")
            guard seq > 0 else { continue }
            let ts = jsonDouble(raw["ts"]) ?? 0
            out.append(Message(chatID: chatID,
                               seq: seq,
                               senderID: raw.firstInt("sid"),
                               senderName: raw.firstString("sname"),
                               senderAvatar: raw.firstString("savatar"),
                               type: raw.firstInt("t") == 0 ? 1 : raw.firstInt("t"),
                               body: raw.firstString("body"),
                               mediaID: raw.firstInt("media"),
                               deleted: raw.b("deleted"),
                               mine: raw.firstInt("sid") == Prefs.uid,
                               createdAt: Date(timeIntervalSince1970: ts > 1_000_000_000_000 ? ts / 1000 : ts),
                               durationMS: raw.firstInt("dur")))
        }
        return out.sorted { $0.seq < $1.seq }
    }

    static func save(_ list: [Message], chatID: Int) {
        guard let url = file(chatID), !list.isEmpty else { return }
        let rows: [[String: Any]] = list.suffix(keep).map { m in
            ["seq": m.seq, "sid": m.senderID, "sname": m.senderName, "savatar": m.senderAvatar,
             "t": m.type, "body": m.body, "media": m.mediaID, "deleted": m.deleted,
             "ts": m.createdAt.timeIntervalSince1970, "dur": m.durationMS]
        }
        guard let data = try? JSONSerialization.data(withJSONObject: rows) else { return }
        try? data.write(to: url, options: .atomic)
    }

    static func clearAll() {
        guard let dir else { return }
        let items = (try? FileManager.default.contentsOfDirectory(at: dir,
                                                                  includingPropertiesForKeys: nil)) ?? []
        for url in items { try? FileManager.default.removeItem(at: url) }
    }
}
