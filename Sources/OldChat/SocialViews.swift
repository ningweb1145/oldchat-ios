//
//  SocialViews.swift
//  1.1.x 新增页面：群邀请、先锋榜、我的举报、注销账号、举报某个用户。
//

import SwiftUI

// MARK: - 通用小件

private func shortDate(_ d: Date) -> String {
    let f = DateFormatter()
    f.locale = Locale(identifier: "zh_CN")
    f.dateFormat = "MM-dd HH:mm"
    return f.string(from: d)
}

// MARK: - 群邀请

struct InviteListView: View {
    @Environment(\.presentationMode) private var presentation
    @Environment(\.m3) private var m
    @EnvironmentObject private var store: Store

    @State private var items: [ApiSocial.GroupInvite] = []
    @State private var loading = true
    @State private var error = ""
    @State private var busyID = 0

    var body: some View {
        NavigationView {
            ScrollView {
                VStack(spacing: 10) {
                    if loading {
                        ProgressView().padding(.top, 40)
                    } else {
                        if !error.isEmpty {
                            Text(error).font(.system(size: 12)).foregroundColor(m.error)
                        }
                        ForEach(items) { item in
                            HStack(spacing: 12) {
                                Avatar(title: item.groupName, tint: Palette.forID(item.chatID),
                                       size: 44, url: item.groupAvatar)
                                VStack(alignment: .leading, spacing: 3) {
                                    Text(item.groupName.isEmpty ? "群聊 \(item.chatID)" : item.groupName)
                                        .font(.system(size: 15, weight: .semibold))
                                        .foregroundColor(m.onSurface)
                                        .lineLimit(1)
                                    Text("\(item.inviterName.isEmpty ? "有人" : item.inviterName) 邀请你加入"
                                         + (item.memberCount > 0 ? " · \(item.memberCount) 人" : ""))
                                        .font(.system(size: 11.5))
                                        .foregroundColor(m.onSurfaceVariant)
                                        .lineLimit(1)
                                }
                                Spacer(minLength: 6)
                                if item.status.isEmpty || item.status == "pending" {
                                    Button {
                                        respond(item, accept: true)
                                    } label: {
                                        Text(busyID == item.id ? "…" : "接受")
                                            .font(.system(size: 12, weight: .semibold))
                                            .foregroundColor(m.onPrimary)
                                            .padding(.horizontal, 12).frame(height: 30)
                                            .background(m.primary).clipShape(Capsule())
                                    }
                                    .disabled(busyID != 0)

                                    Button {
                                        respond(item, accept: false)
                                    } label: {
                                        Text("拒绝")
                                            .font(.system(size: 12))
                                            .foregroundColor(m.onSurfaceVariant)
                                            .padding(.horizontal, 10).frame(height: 30)
                                            .overlay(Capsule().stroke(m.outlineVariant, lineWidth: 1))
                                    }
                                    .disabled(busyID != 0)
                                } else {
                                    Text(item.status == "accepted" ? "已加入" : "已处理")
                                        .font(.system(size: 11.5))
                                        .foregroundColor(m.onSurfaceVariant)
                                }
                            }
                            .padding(12)
                            .m3Card(m)
                        }
                        if items.isEmpty && error.isEmpty {
                            EmptyHint(icon: "envelope", text: "没有待处理的群邀请")
                        }
                    }
                }
                .padding(16)
            }
            .background(m.surface.ignoresSafeArea())
            .navigationBarTitle("群邀请", displayMode: .inline)
            .navigationBarItems(trailing: Button("关闭") { presentation.wrappedValue.dismiss() })
            .onAppear(perform: load)
        }
    }

    private func load() {
        loading = true
        Task {
            do {
                let list = try await ApiSocial.invites()
                await MainActor.run { items = list; loading = false }
            } catch {
                await MainActor.run { loading = false; self.error = error.localizedDescription }
            }
        }
    }

    private func respond(_ item: ApiSocial.GroupInvite, accept: Bool) {
        busyID = item.id
        Task {
            do {
                let chatID = try await ApiSocial.respondInvite(inviteID: item.id, accept: accept)
                await MainActor.run {
                    busyID = 0
                    items.removeAll { $0.id == item.id }
                }
                if accept, chatID > 0 {
                    await MainActor.run {
                        presentation.wrappedValue.dismiss()
                        store.enter(chatID: chatID)
                    }
                }
            } catch {
                await MainActor.run { busyID = 0; self.error = error.localizedDescription }
            }
        }
    }
}

// MARK: - 先锋榜

struct PioneerView: View {
    @Environment(\.presentationMode) private var presentation
    @Environment(\.m3) private var m

    @State private var items: [ApiSocial.Pioneer] = []
    @State private var loading = true
    @State private var error = ""

    var body: some View {
        NavigationView {
            ScrollView {
                VStack(spacing: 10) {
                    if loading {
                        ProgressView().padding(.top, 40)
                    } else {
                        if !error.isEmpty {
                            Text(error).font(.system(size: 12)).foregroundColor(m.error)
                        }
                        ForEach(Array(items.enumerated()), id: \.element.id) { index, item in
                            HStack(spacing: 12) {
                                Text("\(index + 1)")
                                    .font(.system(size: 13, weight: .bold))
                                    .foregroundColor(index < 3 ? m.primary : m.onSurfaceVariant)
                                    .frame(width: 24)
                                Avatar(title: item.name, tint: Palette.forID(item.id),
                                       size: 38, url: item.avatar)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(item.name.isEmpty ? "用户 \(item.id)" : item.name)
                                        .font(.system(size: 14, weight: .semibold))
                                        .foregroundColor(m.onSurface)
                                    if !item.tag.isEmpty {
                                        Text(item.tag)
                                            .font(.system(size: 10.5))
                                            .foregroundColor(Color(hex: item.color.isEmpty ? "#2F6BFF" : item.color))
                                    }
                                }
                                Spacer(minLength: 4)
                                Text("UID \(item.id)")
                                    .font(.system(size: 10.5))
                                    .foregroundColor(m.onSurfaceVariant)
                            }
                            .padding(12)
                            .m3Card(m)
                        }
                        if items.isEmpty && error.isEmpty {
                            EmptyHint(icon: "star", text: "名单还是空的")
                        }
                    }
                }
                .padding(16)
            }
            .background(m.surface.ignoresSafeArea())
            .navigationBarTitle("先锋榜", displayMode: .inline)
            .navigationBarItems(trailing: Button("关闭") { presentation.wrappedValue.dismiss() })
            .onAppear(perform: load)
        }
    }

    private func load() {
        loading = true
        Task {
            do {
                let list = try await ApiSocial.pioneers()
                await MainActor.run { items = list; loading = false }
            } catch {
                await MainActor.run { loading = false; self.error = error.localizedDescription }
            }
        }
    }
}

// MARK: - 我的举报

struct MyReportsView: View {
    @Environment(\.presentationMode) private var presentation
    @Environment(\.m3) private var m

    @State private var items: [ApiSocial.ReportItem] = []
    @State private var loading = true
    @State private var error = ""

    var body: some View {
        NavigationView {
            ScrollView {
                VStack(spacing: 10) {
                    if loading {
                        ProgressView().padding(.top, 40)
                    } else {
                        if !error.isEmpty {
                            Text(error).font(.system(size: 12)).foregroundColor(m.error)
                        }
                        ForEach(items) { item in
                            VStack(alignment: .leading, spacing: 6) {
                                HStack {
                                    Text(item.category.isEmpty ? "举报" : item.category)
                                        .font(.system(size: 13, weight: .semibold))
                                        .foregroundColor(m.onSurface)
                                    Spacer()
                                    Text(statusText(item.status))
                                        .font(.system(size: 11))
                                        .foregroundColor(statusColor(item.status))
                                }
                                if !item.reason.isEmpty {
                                    Text(item.reason)
                                        .font(.system(size: 12))
                                        .foregroundColor(m.onSurfaceVariant)
                                        .lineLimit(3)
                                }
                                HStack {
                                    Text(shortDate(item.createdAt))
                                    Spacer()
                                    Text("编号 \(item.id)")
                                }
                                .font(.system(size: 10.5))
                                .foregroundColor(m.onSurfaceVariant)
                            }
                            .padding(12)
                            .m3Card(m)
                        }
                        if items.isEmpty && error.isEmpty {
                            EmptyHint(icon: "flag", text: "没有提交过举报")
                        }
                    }
                }
                .padding(16)
            }
            .background(m.surface.ignoresSafeArea())
            .navigationBarTitle("我的举报", displayMode: .inline)
            .navigationBarItems(trailing: Button("关闭") { presentation.wrappedValue.dismiss() })
            .onAppear(perform: load)
        }
    }

    private func statusText(_ s: String) -> String {
        switch s {
        case "pending": return "待处理"
        case "accepted", "approved": return "已受理"
        case "rejected": return "未通过"
        case "done": return "已处理"
        default: return s.isEmpty ? "已提交" : s
        }
    }

    private func statusColor(_ s: String) -> Color {
        switch s {
        case "accepted", "approved", "done": return m.primary
        case "rejected": return m.error
        default: return m.onSurfaceVariant
        }
    }

    private func load() {
        loading = true
        Task {
            do {
                let list = try await ApiSocial.myReports()
                await MainActor.run { items = list; loading = false }
            } catch {
                await MainActor.run { loading = false; self.error = error.localizedDescription }
            }
        }
    }
}

// MARK: - 举报某个用户

struct ReportUserSheet: View {
    let userID: Int
    let chatID: Int
    let name: String

    @Environment(\.presentationMode) private var presentation
    @Environment(\.m3) private var m

    @State private var category = "骚扰"
    @State private var reason = ""
    @State private var busy = false
    @State private var error = ""

    private let categories = ["骚扰", "广告", "诈骗", "色情", "违法违规", "其他"]

    var body: some View {
        NavigationView {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    Text("举报 \(name.isEmpty ? "该用户" : name)")
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundColor(m.onSurface)

                    VStack(alignment: .leading, spacing: 8) {
                        Text("类型").font(.system(size: 12)).foregroundColor(m.onSurfaceVariant)
                        LazyVGrid(columns: [GridItem(.adaptive(minimum: 76), spacing: 8)], spacing: 8) {
                            ForEach(categories, id: \.self) { c in
                                Button { category = c } label: {
                                    Text(c)
                                        .font(.system(size: 12.5, weight: category == c ? .semibold : .regular))
                                        .foregroundColor(category == c ? m.onPrimary : m.onSurface)
                                        .padding(.horizontal, 12).frame(height: 32)
                                        .background(category == c ? m.primary : m.surfaceHigh)
                                        .clipShape(Capsule())
                                }
                                .buttonStyle(PressStyle())
                            }
                        }
                    }

                    VStack(alignment: .leading, spacing: 8) {
                        Text("说明（可选）").font(.system(size: 12)).foregroundColor(m.onSurfaceVariant)
                        TextEditor(text: $reason)
                            .font(.system(size: 13))
                            .frame(height: 110)
                            .padding(8)
                            .background(m.surfaceHigh)
                            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                    }

                    if !error.isEmpty {
                        Text(error).font(.system(size: 12)).foregroundColor(m.error)
                    }

                    M3Button(title: busy ? "提交中…" : "提交举报", kind: .filled, fullWidth: true, enabled: !busy) {
                        submit()
                    }
                }
                .padding(16)
            }
            .background(m.surface.ignoresSafeArea())
            .navigationBarTitle("举报", displayMode: .inline)
            .navigationBarItems(trailing: Button("取消") { presentation.wrappedValue.dismiss() })
        }
    }

    private func submit() {
        busy = true
        error = ""
        Task {
            do {
                try await ApiSocial.submitReport(targetType: "user", targetID: userID,
                                                 chatID: chatID, category: category, reason: reason)
                await MainActor.run { busy = false; presentation.wrappedValue.dismiss() }
            } catch {
                await MainActor.run { busy = false; self.error = error.localizedDescription }
            }
        }
    }
}

// MARK: - 注销账号

struct DeleteAccountSheet: View {
    @Environment(\.presentationMode) private var presentation
    @Environment(\.m3) private var m
    @EnvironmentObject private var store: Store

    @State private var password = ""
    @State private var confirmText = ""
    @State private var busy = false
    @State private var error = ""

    var body: some View {
        NavigationView {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    Text("注销后账号无法恢复，聊天记录、好友、动态都会被删除。")
                        .font(.system(size: 13))
                        .foregroundColor(m.error)

                    VStack(alignment: .leading, spacing: 6) {
                        Text("登录密码").font(.system(size: 12)).foregroundColor(m.onSurfaceVariant)
                        SecureField("输入密码确认", text: $password)
                            .textFieldStyle(.plain)
                            .font(.system(size: 14))
                            .padding(11)
                            .background(m.surfaceHigh)
                            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                    }

                    VStack(alignment: .leading, spacing: 6) {
                        Text("输入「注销」两个字").font(.system(size: 12)).foregroundColor(m.onSurfaceVariant)
                        TextField("注销", text: $confirmText)
                            .textFieldStyle(.plain)
                            .font(.system(size: 14))
                            .padding(11)
                            .background(m.surfaceHigh)
                            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                    }

                    if !error.isEmpty {
                        Text(error).font(.system(size: 12)).foregroundColor(m.error)
                    }

                    M3Button(title: busy ? "处理中…" : "永久注销", kind: .danger, fullWidth: true,
                             enabled: !busy && !password.isEmpty && confirmText == "注销") {
                        submit()
                    }
                }
                .padding(16)
            }
            .background(m.surface.ignoresSafeArea())
            .navigationBarTitle("注销账号", displayMode: .inline)
            .navigationBarItems(trailing: Button("取消") { presentation.wrappedValue.dismiss() })
        }
    }

    private func submit() {
        busy = true
        error = ""
        Task {
            do {
                try await ApiSocial.deleteAccount(password: password)
                await MainActor.run {
                    busy = false
                    presentation.wrappedValue.dismiss()
                    AccountBook.remove(uid: Prefs.uid)
                    // 先清掉当前账号再退出，否则 logout 里的 captureCurrent 会把它又写回账号簿
                    Prefs.clearAccount()
                    AccountBook.setCurrent(0)
                    store.logout()
                }
            } catch {
                await MainActor.run { busy = false; self.error = error.localizedDescription }
            }
        }
    }
}
