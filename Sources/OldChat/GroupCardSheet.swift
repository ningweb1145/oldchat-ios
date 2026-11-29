import SwiftUI

/// 群名片详情。
///
/// 名片 body 里只带 `kind/id/name/avatar/member_count`，够画出卡片，
/// 但不够判断"我能不能进"。剩下的靠 `chats.preview` 补——这是陌生人也能调的接口，
/// 不需要先入群，正好补上名片缺的 `is_member / join_approval / dissipated`。
struct GroupCardSheet: View {
    let card: CardInfo
    /// 点「进入群聊」时把 (群号, 群名) 回传给聊天页，由它 push 新会话
    var onEnter: (Int, String) -> Void

    @EnvironmentObject private var store: Store
    @Environment(\.presentationMode) private var presentation
    @Environment(\.m3) private var m

    @State private var preview: Api.GroupPreview?
    @State private var loading = true
    @State private var busy = false
    @State private var tip = ""
    @State private var started = false

    private var chatID: Int { card.id > 0 ? card.id : (preview?.chatID ?? 0) }

    private var name: String {
        if let n = preview?.name, !n.isEmpty { return n }
        return card.display
    }

    private var memberCount: Int { preview?.memberCount ?? card.memberCount }

    private var isMember: Bool {
        if let p = preview { return p.isMember }
        // 预览还没回来时先看本地会话列表，避免已经在群却显示「加入」
        return store.dialogs.contains { $0.chatID == chatID }
    }

    private var pending: Bool { preview?.joinPending ?? false }
    private var dissolved: Bool { preview?.dissolved ?? false }
    private var needApproval: Bool { preview?.joinApproval ?? false }

    var body: some View {
        NavigationView {
            ScrollView {
                VStack(spacing: 18) {
                    header
                    infoCard
                    if !tip.isEmpty { tipCard }
                    actions
                }
                .padding(20)
                .padding(.bottom, 20)
            }
            .background(m.surface.ignoresSafeArea())
            .navigationBarTitle("群名片", displayMode: .inline)
            .navigationBarItems(trailing: Button("关闭") { presentation.wrappedValue.dismiss() })
        }
        .navigationViewStyle(StackNavigationViewStyle())
        .onAppear {
            // 部署目标是 iOS 14，不能用只在 iOS 15 存在的 .task
            guard !started else { return }
            started = true
            Task { await load() }
        }
    }

    // MARK: 头部

    private var header: some View {
        VStack(spacing: 10) {
            Avatar(title: String(name.prefix(1)),
                   tint: Palette.forID(chatID),
                   size: 72,
                   url: card.avatar.isEmpty ? (preview?.avatar ?? "") : card.avatar)

            Text(name)
                .font(.system(size: 19, weight: .semibold))
                .foregroundColor(m.onSurface)
                .multilineTextAlignment(.center)

            HStack(spacing: 6) {
                Text("群聊")
                    .font(.system(size: 11, weight: .medium))
                    .foregroundColor(m.primary)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 3)
                    .background(m.primary.opacity(0.12))
                    .clipShape(Capsule())

                if loading {
                    Text("读取群资料…")
                        .font(.system(size: 11))
                        .foregroundColor(m.onSurfaceVariant)
                } else if dissolved {
                    Text("已解散")
                        .font(.system(size: 11))
                        .foregroundColor(m.error)
                } else if isMember {
                    Text("你已在群内")
                        .font(.system(size: 11))
                        .foregroundColor(m.onSurfaceVariant)
                } else if pending {
                    Text("申请审核中")
                        .font(.system(size: 11))
                        .foregroundColor(m.onSurfaceVariant)
                }
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.top, 6)
    }

    // MARK: 信息

    private var infoCard: some View {
        VStack(spacing: 0) {
            infoRow("群号", chatID > 0 ? "\(chatID)" : "未知")
            divider
            infoRow("群成员", memberCount > 0 ? "\(memberCount) 人" : "未知")
            divider
            infoRow("加群方式", loading ? "读取中…" : (needApproval ? "需要管理员审核" : "可直接加入"))
        }
        .background(m.surfaceHigh)
        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .stroke(m.outlineVariant.opacity(0.5), lineWidth: 0.6)
        )
    }

    private var divider: some View {
        Rectangle()
            .fill(m.outlineVariant.opacity(0.4))
            .frame(height: 0.5)
            .padding(.leading, 16)
    }

    private func infoRow(_ key: String, _ value: String) -> some View {
        HStack {
            Text(key)
                .font(.system(size: 13.5))
                .foregroundColor(m.onSurfaceVariant)
            Spacer(minLength: 12)
            Text(value)
                .font(.system(size: 13.5))
                .foregroundColor(m.onSurface)
                .lineLimit(1)
                .truncationMode(.middle)
        }
        .padding(.horizontal, 16)
        .frame(height: 46)
    }

    private var tipCard: some View {
        HStack(alignment: .top, spacing: 8) {
            Image(systemName: "info.circle")
                .font(.system(size: 12))
                .foregroundColor(m.onSurfaceVariant)
                .padding(.top, 1)
            Text(tip)
                .font(.system(size: 12))
                .foregroundColor(m.onSurfaceVariant)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
        }
        .padding(12)
        .background(m.surfaceHigh.opacity(0.7))
        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
    }

    // MARK: 操作

    @ViewBuilder
    private var actions: some View {
        VStack(spacing: 10) {
            if dissolved {
                M3Button(title: "该群已解散", kind: .tonal, fullWidth: true, enabled: false) {}
            } else if isMember {
                M3Button(title: "进入群聊",
                         icon: "bubble.left.and.bubble.right.fill",
                         fullWidth: true) { enter() }
            } else if pending {
                M3Button(title: "已提交申请，等待审核",
                         icon: "clock",
                         kind: .tonal,
                         fullWidth: true,
                         enabled: false) {}
            } else {
                M3Button(title: busy ? "处理中…" : (needApproval ? "申请加入" : "加入群聊"),
                         icon: "person.badge.plus",
                         fullWidth: true,
                         enabled: !busy && chatID > 0 && !loading) { join() }
            }

            if !isMember && !pending && !dissolved && !loading {
                Text(needApproval
                     ? "该群开启了入群审批，提交后需要管理员同意"
                     : "加入后即可查看群成员和聊天记录")
                    .font(.system(size: 11))
                    .foregroundColor(m.onSurfaceVariant)
                    .multilineTextAlignment(.center)
            }
        }
    }

    // MARK: 行为

    private func load() async {
        guard card.id > 0 else {
            loading = false
            tip = "这张名片没有带群号，打不开群资料"
            return
        }
        do {
            let p = try await Api.groupPreview(chatID: card.id)
            await MainActor.run {
                preview = p
                loading = false
                if p.dissolved { tip = "该群已解散，无法加入" }
            }
        } catch {
            await MainActor.run {
                loading = false
                // 预览挂了不影响看名片本身的信息，只是判断不了能否加入
                tip = "群资料读取失败，可能该群已解散或你没有查看权限"
            }
        }
    }

    private func join() {
        guard !busy, chatID > 0 else { return }
        busy = true
        Task {
            do {
                let result = try await Api.joinGroup(chatID: chatID)
                await MainActor.run {
                    busy = false
                    switch result {
                    case .joined, .already:
                        store.show("已加入群聊")
                        enter()
                    case .pending(let reason):
                        preview?.joinPending = true
                        tip = reason.isEmpty ? "申请已提交，等待管理员审核" : reason
                    }
                }
            } catch {
                await MainActor.run {
                    busy = false
                    store.show(error.localizedDescription)
                }
            }
        }
    }

    private func enter() {
        let id = chatID
        guard id > 0 else { return }
        let title = name
        presentation.wrappedValue.dismiss()
        // 等 sheet 完全收起再 push，否则新会话会被一起带走
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.32) {
            onEnter(id, title)
        }
    }
}

/// push 新会话时用的轻量标识
struct ChatRef: Identifiable {
    let id: Int
    var title: String
}
