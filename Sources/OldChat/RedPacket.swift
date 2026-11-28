import SwiftUI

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
        d.title = raw["title"] as? String ?? ""
        d.creatorUID = (raw["creator_uid"] as? NSNumber)?.intValue ?? 0
        d.creatorName = raw["creator_name"] as? String ?? ""
        d.totalAmount = (raw["total_amount"] as? NSNumber)?.intValue ?? 0
        d.totalCount = (raw["total_count"] as? NSNumber)?.intValue ?? 0
        d.remainingCount = (raw["remaining_count"] as? NSNumber)?.intValue ?? 0
        d.myClaimAmount = (raw["my_claim_amount"] as? NSNumber)?.intValue ?? 0
        d.status = raw["status"] as? String ?? ""
        d.canClaim = raw["can_claim"] as? Bool ?? false
        if let list = raw["claims"] as? [[String: Any]] {
            d.claims = list.compactMap { item in
                let uid = Int((item["uid"] as? String) ?? "") ?? (item["uid"] as? NSNumber)?.intValue ?? 0
                return Claim(uid: uid,
                             name: item["display_name"] as? String ?? "用户\(uid)",
                             amount: (item["amount"] as? NSNumber)?.intValue ?? 0)
            }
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
        if let balance = (r["coin_balance"] as? NSNumber)?.intValue {
            Prefs.coins = balance
        }
        let raw = (r["message"] as? [String: Any]) ?? r
        return Message.from(raw, chatID: chatID, myUID: Prefs.uid, type: "group")
    }

    static func redPacketDetail(packetID: String) async throws -> RedPacketDetail {
        let r = try await Rpc.shared.call("redpacket.detail", ["packet_id": packetID], token: Prefs.token)
        return RedPacketDetail.from((r["packet"] as? [String: Any]) ?? r)
    }

    /// 返回领到的金额
    static func claimRedPacket(packetID: String) async throws -> Int {
        let r = try await Rpc.shared.call("redpacket.claim", ["packet_id": packetID], token: Prefs.token)
        if let balance = (r["balance"] as? NSNumber)?.intValue { Prefs.coins = balance }
        return (r["amount"] as? NSNumber)?.intValue ?? 0
    }

    /// 签到：返回 (是否已签过, 文案)
    static func checkin() async throws -> (already: Bool, text: String) {
        let r = try await Rpc.shared.call("me.checkin", [:], token: Prefs.token)
        if let balance = (r["coin_balance"] as? NSNumber)?.intValue { Prefs.coins = balance }
        let already = r["already_checked"] as? Bool ?? false
        let coin = (r["coin_reward"] as? NSNumber)?.intValue ?? 0
        let rep = (r["reputation_reward"] as? NSNumber)?.intValue ?? 0
        var text = already ? "今日已签到" : "签到成功"
        if !already && coin > 0 { text += " +\(coin) 旧币" }
        if !already && rep > 0 { text += (coin > 0 ? " · +" : " +") + "\(rep) 信誉分" }
        return (already, text)
    }
}

// MARK: - 红包卡片（聊天里那种）

struct RedPacketCard: View {
    let title: String
    let mine: Bool
    var claimed: Bool = false

    var body: some View {
        HStack(spacing: 11) {
            ZStack {
                Circle().fill(Color.white.opacity(0.18)).frame(width: 38, height: 38)
                Image(systemName: "envelope.fill")
                    .font(.system(size: 17))
                    .foregroundColor(Color(red: 1, green: 0.86, blue: 0.6))
            }
            VStack(alignment: .leading, spacing: 3) {
                Text(title)
                    .font(.system(size: 14.5, weight: .medium))
                    .foregroundColor(.white)
                    .lineLimit(2)
                Text(claimed ? "已领取" : "点击拆开")
                    .font(.system(size: 11))
                    .foregroundColor(Color.white.opacity(0.72))
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 11)
        .frame(width: 218, alignment: .leading)
        .background(
            LinearGradient(colors: [Color(red: 0.85, green: 0.29, blue: 0.22),
                                    Color(red: 0.72, green: 0.18, blue: 0.16)],
                           startPoint: .topLeading, endPoint: .bottomTrailing)
        )
        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
    }
}

/// 红包详情 / 领取
struct RedPacketSheet: View {
    let packetID: String
    var onChanged: (() -> Void)?

    @Environment(\.presentationMode) private var presentation
    @Environment(\.colorScheme) private var scheme

    @State private var detail: RedPacketDetail?
    @State private var loading = true
    @State private var claiming = false
    @State private var message = ""

    var body: some View {
        NavigationView {
            ZStack {
                Theme.bg(scheme).ignoresSafeArea()
                ScrollView {
                    VStack(spacing: 16) {
                        header

                        if let d = detail {
                            meta(d)

                            if d.myClaimAmount > 0 {
                                Text("你领到了 \(d.myClaimAmount) 旧币")
                                    .font(.system(size: 13, weight: .medium))
                                    .foregroundColor(Color(red: 0.78, green: 0.32, blue: 0.24))
                            }

                            if d.canClaim {
                                Button {
                                    claim()
                                } label: {
                                    HStack(spacing: 6) {
                                        if claiming { ProgressView().foregroundColor(.white) }
                                        Text(claiming ? "拆开中…" : "拆红包")
                                            .font(.system(size: 15, weight: .semibold))
                                    }
                                    .foregroundColor(.white)
                                    .frame(maxWidth: .infinity)
                                    .padding(.vertical, 12)
                                    .background(Color(red: 0.78, green: 0.26, blue: 0.20))
                                    .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                                }
                                .disabled(claiming)
                                .buttonStyle(PressStyle())
                            }

                            if !d.claims.isEmpty {
                                VStack(spacing: 0) {
                                    ForEach(Array(d.claims.enumerated()), id: \.offset) { idx, c in
                                        if idx > 0 {
                                            Rectangle().fill(Theme.line(scheme)).frame(height: 1).padding(.leading, 48)
                                        }
                                        HStack(spacing: 10) {
                                            Avatar(title: String(c.name.prefix(1)), tint: Palette.forID(c.uid), size: 32)
                                            Text(c.name)
                                                .font(.system(size: 14))
                                                .foregroundColor(Theme.text(scheme))
                                            Spacer()
                                            Text("\(c.amount) 旧币")
                                                .font(.system(size: 13))
                                                .foregroundColor(Theme.sub(scheme))
                                        }
                                        .padding(.horizontal, 12)
                                        .padding(.vertical, 10)
                                    }
                                }
                                .cardStyle(scheme)
                            }
                        } else if loading {
                            ProgressView().padding(.top, 30)
                        } else {
                            EmptyHint(icon: "envelope", text: message.isEmpty ? "红包加载失败" : message)
                        }

                        if !message.isEmpty && detail != nil {
                            Text(message)
                                .font(.system(size: 12))
                                .foregroundColor(Theme.sub(scheme))
                        }
                    }
                    .padding(.horizontal, 16)
                    .padding(.vertical, 18)
                }
            }
            .navigationBarTitle("红包", displayMode: .inline)
            .navigationBarItems(trailing: Button("关闭") { presentation.wrappedValue.dismiss() })
        }
        .onAppear(perform: load)
    }

    private var header: some View {
        VStack(spacing: 8) {
            ZStack {
                Circle().fill(Color(red: 0.78, green: 0.26, blue: 0.20).opacity(0.12)).frame(width: 64, height: 64)
                Image(systemName: "envelope.fill")
                    .font(.system(size: 26))
                    .foregroundColor(Color(red: 0.78, green: 0.26, blue: 0.20))
            }
            Text(detail?.creatorName.isEmpty == false ? "\(detail!.creatorName) 发出的旧聊红包" : "旧聊红包")
                .font(.system(size: 12.5))
                .foregroundColor(Theme.sub(scheme))
            Text(detail?.title.isEmpty == false ? detail!.title : "恭喜发财，大吉大利")
                .font(.system(size: 18, weight: .semibold))
                .foregroundColor(Theme.text(scheme))
                .multilineTextAlignment(.center)
        }
        .padding(.top, 4)
    }

    private func meta(_ d: RedPacketDetail) -> some View {
        HStack(spacing: 0) {
            stat(d.finished ? "已领完" : "进行中", "\(d.remainingCount)/\(d.totalCount) 个")
            Rectangle().fill(Theme.line(scheme)).frame(width: 1, height: 26)
            stat("\(d.totalAmount)", "共 \(d.totalCount) 个 · 旧币")
        }
        .padding(.vertical, 10)
        .cardStyle(scheme)
    }

    private func stat(_ top: String, _ bottom: String) -> some View {
        VStack(spacing: 4) {
            Text(top)
                .font(.system(size: 15, weight: .semibold))
                .foregroundColor(Theme.text(scheme))
            Text(bottom)
                .font(.system(size: 11))
                .foregroundColor(Theme.sub(scheme))
        }
        .frame(maxWidth: .infinity)
    }

    private func load() {
        guard !packetID.isEmpty else {
            loading = false
            message = "这条消息里没有红包编号"
            return
        }
        loading = true
        Task {
            do {
                let d = try await Api.redPacketDetail(packetID: packetID)
                await MainActor.run {
                    self.detail = d
                    self.loading = false
                }
            } catch {
                await MainActor.run {
                    self.loading = false
                    self.message = error.localizedDescription
                }
            }
        }
    }

    private func claim() {
        claiming = true
        Task {
            do {
                let amount = try await Api.claimRedPacket(packetID: packetID)
                await MainActor.run {
                    claiming = false
                    message = "领到 \(amount) 旧币"
                    onChanged?()
                }
                let d = try await Api.redPacketDetail(packetID: packetID)
                await MainActor.run { self.detail = d }
            } catch {
                await MainActor.run {
                    claiming = false
                    message = error.localizedDescription
                }
            }
        }
    }
}

/// 发红包
struct SendRedPacketSheet: View {
    let chatID: Int
    var isGroup: Bool
    var onSent: () -> Void

    @Environment(\.presentationMode) private var presentation
    @Environment(\.colorScheme) private var scheme

    @State private var title = "恭喜发财，大吉大利"
    @State private var amount = ""
    @State private var count = "1"
    @State private var sending = false
    @State private var error = ""

    var body: some View {
        NavigationView {
            Form {
                Section(header: Text("祝福语")) {
                    TextField("恭喜发财，大吉大利", text: $title)
                }
                Section(header: Text("金额（旧币）")) {
                    TextField("总金额", text: $amount).keyboardType(.numberPad)
                    if isGroup {
                        TextField("红包个数", text: $count).keyboardType(.numberPad)
                    } else {
                        HStack {
                            Text("红包个数")
                            Spacer()
                            Text("1").foregroundColor(.secondary)
                        }
                    }
                }
                Section(footer: Text(error.isEmpty ? "余额 \(Prefs.coins) 旧币" : error)) {
                    Button {
                        send()
                    } label: {
                        HStack {
                            if sending { ProgressView() }
                            Text(sending ? "发送中…" : "塞钱进红包")
                        }
                    }
                    .disabled(sending || !valid)
                }
            }
            .navigationBarTitle("发红包", displayMode: .inline)
            .navigationBarItems(leading: Button("取消") { presentation.wrappedValue.dismiss() })
        }
    }

    private var total: Int { Int(amount.trimmingCharacters(in: .whitespaces)) ?? 0 }
    private var number: Int { isGroup ? max(1, Int(count) ?? 1) : 1 }
    private var valid: Bool { total > 0 && number > 0 && total >= number }

    private func send() {
        sending = true
        error = ""
        Task {
            do {
                _ = try await Api.sendRedPacket(chatID: chatID,
                                                title: title.trimmingCharacters(in: .whitespacesAndNewlines),
                                                amount: total,
                                                count: number)
                await MainActor.run {
                    sending = false
                    onSent()
                    presentation.wrappedValue.dismiss()
                }
            } catch {
                await MainActor.run {
                    sending = false
                    self.error = error.localizedDescription
                }
            }
        }
    }
}
