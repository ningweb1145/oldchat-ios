import Foundation

/// 红包（1.0.28 新增）：消息体里只有 packet_id，金额、领取记录都靠 redpacket.detail 拉。
struct RedPacketDetail {
    var title = ""
    var creatorUID = 0
    var creatorName = ""
    var totalAmount = 0
    var totalCount = 0
    var remainingCount = 0
    var myClaimAmount = 0
    var status = ""
    var canClaim = false
    var claims: [Claim] = []

    struct Claim: Identifiable {
        var uid: Int
        var name: String
        var amount: Int
        var id: Int { uid }
    }

    var finished: Bool { status.lowercased() == "done" || remainingCount <= 0 }

    static func from(_ raw: [String: Any]) -> RedPacketDetail {
        var d = RedPacketDetail()
        d.title = raw.firstString("title")
        d.creatorUID = raw.firstInt("creator_uid")
        d.creatorName = raw.firstString("creator_name")
        d.totalAmount = raw.firstInt("total_amount")
        d.totalCount = raw.firstInt("total_count")
        d.remainingCount = raw.firstInt("remaining_count")
        d.myClaimAmount = raw.firstInt("my_claim_amount")
        d.status = raw.firstString("status")
        d.canClaim = raw.b("can_claim")
        d.claims = raw.arr("claims").compactMap { item in
            let uid = item.firstInt("uid", "user_id")
            guard uid > 0 else { return nil }
            return Claim(uid: uid,
                         name: item.firstString("display_name", "nickname") == ""
                            ? "用户\(uid)" : item.firstString("display_name", "nickname"),
                         amount: item.firstInt("amount"))
        }
        return d
    }
}

extension Api {

    /// 发红包：total_amount / total_count 都以「旧币」为单位，私聊固定 1 个
    static func sendRedPacket(chatID: Int, title: String, amount: Int, count: Int) async throws -> Message? {
        let params: [String: Any] = [
            "chat_id": chatID,
            "title": title,
            "total_amount": amount,
            "total_count": max(1, count),
        ]
        let r = try await Rpc.shared.call("redpacket.send", params, token: Prefs.token)
        let balance = r.firstInt("coin_balance", "balance")
        if balance > 0 { Prefs.coins = balance }
        let raw = r.o("message") ?? r
        return Message.from(raw, chatID: chatID, myUID: Prefs.uid, type: "group")
    }

    static func redPacketDetail(packetID: String) async throws -> RedPacketDetail {
        let r = try await Rpc.shared.call("redpacket.detail", ["packet_id": packetID], token: Prefs.token)
        return RedPacketDetail.from(r.o("packet") ?? r)
    }

    /// 返回领到的金额
    static func claimRedPacket(packetID: String) async throws -> Int {
        let r = try await Rpc.shared.call("redpacket.claim", ["packet_id": packetID], token: Prefs.token)
        let balance = r.firstInt("balance", "coin_balance")
        if balance > 0 { Prefs.coins = balance }
        return r.firstInt("amount")
    }

    /// 签到：返回 (是否已签过, 文案)
    static func checkin() async throws -> (already: Bool, text: String) {
        let r = try await Rpc.shared.call("me.checkin", [:], token: Prefs.token)
        let balance = r.firstInt("coin_balance", "balance")
        if balance > 0 { Prefs.coins = balance }
        Prefs.reputation = r.firstInt("reputation_score") > 0 ? r.firstInt("reputation_score") : Prefs.reputation
        let already = r.b("already_checked")
        let coin = r.firstInt("coin_reward")
        let rep = r.firstInt("reputation_reward")
        var text = already ? "今日已签到" : "签到成功"
        if !already && coin > 0 { text += " +\(coin) 旧币" }
        if !already && rep > 0 { text += (coin > 0 ? " · +" : " +") + "\(rep) 信誉分" }
        return (already, text)
    }
}
