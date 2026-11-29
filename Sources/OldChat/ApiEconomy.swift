import Foundation

// MARK: - 金币 / 刮刮乐 / 称号

extension Api {

    static func scratchStatus() async throws -> ScratchStatus {
        let r = try await Rpc.shared.call("me.scratch.status", [:], token: Prefs.token)
        return ScratchStatus.from(r.o("status") ?? r)
    }

    struct ScratchResult {
        var reward: Int = 0
        var balance: Int = 0
        var text: String = ""
    }

    static func scratchPlay() async throws -> ScratchResult {
        let r = try await Rpc.shared.call("me.scratch.play", [:], token: Prefs.token)
        var out = ScratchResult()
        out.reward = r.firstInt("total_reward", "reward", "amount", "coin_reward")
        out.balance = r.firstInt("coin_balance", "balance")
        if out.balance > 0 { Prefs.coins = out.balance }
        out.text = r.firstString("text", "message", "tip")
        return out
    }

    static func titles() async throws -> [TitleItem] {
        let r = try await Rpc.shared.call("titles.catalog", [:], token: Prefs.token)
        var list = r.arr("titles")
        if list.isEmpty { list = r.arr("catalog") }
        if list.isEmpty { list = r.arr("items") }
        return list.compactMap { TitleItem.from($0) }
    }

    @discardableResult
    static func unlockTitle(id: Int) async throws -> String {
        let r = try await Rpc.shared.call("titles.unlock", ["title_id": id], token: Prefs.token)
        let balance = r.firstInt("coin_balance", "balance")
        if balance > 0 { Prefs.coins = balance }
        return r.firstString("text", "message", "title")
    }

    @discardableResult
    static func equipTitle(id: Int) async throws -> String {
        let r = try await Rpc.shared.call("titles.equip", ["title_id": id], token: Prefs.token)
        let title = r.firstString("user_title", "text", "title")
        Prefs.userTitle = title
        return title
    }

    @discardableResult
    static func createCustomTitle(text: String, color: String) async throws -> TitleItem? {
        // 1.0.40 把参数名从 text 改成了 name，两个都带，老服务端也吃得下
        let r = try await Rpc.shared.call("titles.createCustom",
                                          ["name": text, "text": text, "color": color], token: Prefs.token)
        return TitleItem.from(r.o("title") ?? r)
    }
}
