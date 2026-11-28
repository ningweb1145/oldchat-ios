import Foundation

// MARK: - 增量同步

extension Api {

    static func syncState() async throws -> Int {
        let r = try await Rpc.shared.call("sync.getState", [:], token: Prefs.token)
        return r.firstInt("pts", "server_pts")
    }

    static func syncDifference(pts: Int, limit: Int = 200) async throws -> SyncDifference {
        let r = try await Rpc.shared.call("sync.getDifference",
                                          ["pts": pts, "limit": limit], token: Prefs.token)
        return SyncDifference.from(r)
    }
}
