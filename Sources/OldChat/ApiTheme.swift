import Foundation

// MARK: - 主题市场

extension Api {

    static func themeMarket(q: String = "", sort: String = "new",
                            mine: Bool = false, limit: Int = 50) async throws -> [ThemeItem] {
        var params: [String: Any] = ["sort": sort, "mine": mine ? 1 : 0, "limit": limit]
        if !q.isEmpty { params["q"] = q }
        let r = try await Rpc.shared.call("theme.market", params, token: Prefs.token)
        var list = r.arr("items")
        if list.isEmpty { list = r.arr("themes") }
        return list.compactMap { ThemeItem.from($0) }
    }

    static func themeDownload(themeID: Int) async throws -> ThemeItem? {
        let r = try await Rpc.shared.call("theme.download", ["theme_id": themeID], token: Prefs.token)
        return ThemeItem.from(r.o("item") ?? r)
    }

    /// 把主题包下到本地 Documents/Themes，返回文件地址
    static func saveThemeZip(_ item: ThemeItem) async throws -> URL {
        guard let url = URL(string: item.zipRef) else {
            throw RpcError.malformed("这个主题没有可下载的包地址")
        }
        let data = try await HTTP.get(url, timeout: 60)
        let dir = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Themes", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let file = dir.appendingPathComponent("theme_\(item.id).zip")
        try data.write(to: file, options: .atomic)
        return file
    }

    static func publishTheme(zipMediaID: Int, name: String, description: String) async throws {
        _ = try await Rpc.shared.call("theme.publish",
                                      ["zip_media_id": zipMediaID, "name": name,
                                       "description": description], token: Prefs.token)
    }

    static func deleteTheme(themeID: Int) async throws {
        _ = try await Rpc.shared.call("theme.delete", ["theme_id": themeID], token: Prefs.token)
    }
}
