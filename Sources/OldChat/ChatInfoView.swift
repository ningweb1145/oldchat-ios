import SwiftUI

struct ChatInfoView: View {
    let chatID: Int
    var fallbackTitle: String
    var isGroup: Bool

    @EnvironmentObject private var store: Store
    @Environment(\.presentationMode) private var presentation
    @Environment(\.m3) private var m

    @State private var info = ChatInfo()
    @State private var loading = true
    @State private var error = ""
    @State private var showInvite = false
    @State private var showEdit = false
    @State private var showLeave = false
    @State private var showDissolve = false
    @State private var showMemberActions = false
    @State private var member: ChatMember?
    @State private var showNick = false
    @State private var showMemberProfile = false

    private var canManage: Bool { info.isAdmin }
    private var isOwner: Bool { info.isOwner }

    var body: some View {
        NavigationView {
            ScrollView {
                VStack(spacing: 14) {
                    if loading {
                        ProgressView().padding(.top, 50)
                    } else if !error.isEmpty && info.chatID == 0 {
                        EmptyHint(icon: "exclamationmark.triangle", text: error)
                    } else {
                        profileCard
                        if isGroup {
                            announcementCard
                            muteCard
                            memberSection
                        } else {
                            directActions
                        }
                        actionSection
                    }
                }
                .padding(16)
                .padding(.bottom, 30)
            }
            .background(m.surface.ignoresSafeArea())
            .navigationBarTitle(isGroup ? "群资料" : "聊天信息", displayMode: .inline)
            .navigationBarItems(trailing: Button("关闭") { presentation.wrappedValue.dismiss() })
            .sheet(isPresented: $showInvite) {
                InviteMembersView(chatID: chatID, existing: info.members.map { $0.uid })
                    .environmentObject(store)
            }
            .sheet(isPresented: $showEdit) {
                EditGroupView(info: info) { await reload() }
                    .environmentObject(store)
            }
            .sheet(isPresented: $showNick) {
                if let member {
                    MemberNickSheet(chatID: chatID, member: member) { await reload() }
                }
            }
            .sheet(isPresented: $showMemberProfile) {
                if let member {
                    MemberProfileSheet(uid: member.uid)
                }
            }
            .actionSheet(isPresented: $showMemberActions) {
                memberActions()
            }
            .alert(isPresented: $showLeave) {
                Alert(title: Text("退出群聊？"),
                      message: Text("退出后不再接收这个群的消息。"),
                      primaryButton: .destructive(Text("退出")) { leaveGroup() },
                      secondaryButton: .cancel(Text("取消")))
            }
            .alert(isPresented: $showDissolve) {
                Alert(title: Text("解散群聊？"),
                      message: Text("所有成员都会被移出，且不可恢复。"),
                      primaryButton: .destructive(Text("解散")) { dissolveGroup() },
                      secondaryButton: .cancel(Text("取消")))
            }
        }
        .onAppear(perform: load)
    }

    /// 详情页标题：详情拿不到时用传入的会话名，但别把「会话 1」当人名
    private var displayTitle: String {
        if !info.title.isEmpty { return info.title }
        if !fallbackTitle.isEmpty, !fallbackTitle.hasPrefix("会话 ") { return fallbackTitle }
        return isGroup ? "群聊" : "私聊"
    }

    // MARK: 卡片

    private var profileCard: some View {
        VStack(spacing: 10) {
            Avatar(title: displayTitle.isEmpty ? "?" : String(displayTitle.prefix(1)),
                   tint: Palette.forID(chatID), size: 78, url: info.avatar)
            Text(displayTitle)
                .font(.system(size: 20, weight: .bold))
                .foregroundColor(m.onSurface)
                .multilineTextAlignment(.center)
            HStack(spacing: 10) {
                if isGroup {
                    Text("群号 \(chatID)")
                } else {
                    Text("UID \(info.peerID > 0 ? info.peerID : chatID)")
                }
                if isGroup {
                    Circle().fill(m.outlineVariant).frame(width: 3, height: 3)
                    Text("\(info.memberCount) 位成员")
                }
            }
            .font(.system(size: 12))
            .foregroundColor(m.onSurfaceVariant)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 20)
        .m3Card(m, radius: M3Shape.xlarge)
    }

    private var announcementCard: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Label("群公告", systemImage: "megaphone")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundColor(m.onSurface)
                Spacer()
                if canManage {
                    Button("编辑") { showEdit = true }
                        .font(.system(size: 12, weight: .medium))
                        .foregroundColor(m.primary)
                }
            }
            Text(info.announcement.isEmpty ? "还没有公告" : info.announcement)
                .font(.system(size: 13.5))
                .foregroundColor(info.announcement.isEmpty ? m.onSurfaceVariant : m.onSurface)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(14)
        .m3Card(m)
    }

    private var muteCard: some View {
        HStack {
            Label("全局禁言", systemImage: "speaker.slash")
                .font(.system(size: 14, weight: .medium))
                .foregroundColor(m.onSurface)
            Spacer()
            Toggle("", isOn: Binding(get: { info.globalMute },
                                     set: { value in
                                         info.globalMute = value
                                         Task {
                                             do {
                                                 try await Api.updateGroup(chatID: chatID, globalMute: value)
                                                 store.show(value ? "已开启全员禁言" : "已关闭全员禁言")
                                             } catch {
                                                 await MainActor.run { info.globalMute = !value; store.show(error.localizedDescription) }
                                             }
                                         }
                                     }))
                .labelsHidden()
                .toggleStyle(SwitchToggleStyle(tint: m.primary))
                .disabled(!canManage)
        }
        .padding(14)
        .m3Card(m)
    }

    private var memberSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("群成员").font(.system(size: 13, weight: .semibold)).foregroundColor(m.onSurface)
                Spacer()
                if canManage {
                    Button {
                        showInvite = true
                    } label: {
                        Label("邀请", systemImage: "person.badge.plus")
                            .font(.system(size: 12, weight: .medium))
                            .foregroundColor(m.primary)
                    }
                }
            }
            if info.members.isEmpty {
                Text("成员列表加载中或服务端未返回")
                    .font(.system(size: 12))
                    .foregroundColor(m.onSurfaceVariant)
            } else {
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: 5), spacing: 12) {
                    ForEach(info.members) { member in
                        Button {
                            self.member = member
                            if member.uid == Prefs.uid {
                                showMemberProfile = true
                            } else {
                                showMemberActions = true
                            }
                        } label: {
                            VStack(spacing: 4) {
                                Avatar(title: member.display.isEmpty ? "?" : String(member.display.prefix(1)),
                                       tint: Palette.forID(member.uid), size: 44, url: member.avatar)
                                Text(member.display)
                                    .font(.system(size: 10))
                                    .foregroundColor(m.onSurfaceVariant)
                                    .lineLimit(1)
                                    .frame(width: 56)
                                if !member.roleName.isEmpty {
                                    Text(member.roleName)
                                        .font(.system(size: 8.5, weight: .semibold))
                                        .foregroundColor(m.onPrimaryContainer)
                                        .padding(.horizontal, 5)
                                        .padding(.vertical, 1)
                                        .background(m.primaryContainer)
                                        .clipShape(Capsule())
                                }
                            }
                        }
                        .buttonStyle(PressStyle())
                    }
                }
            }
        }
        .padding(14)
        .m3Card(m, radius: M3Shape.large)
    }

    private var directActions: some View {
        VStack(spacing: 0) {
            M3Row(icon: "person.crop.circle", title: "查看对方资料", subtitle: "备注、朋友圈、加好友") {
                member = ChatMember(uid: info.peerID > 0 ? info.peerID : chatID,
                                    username: "", nickname: info.title, groupNick: "",
                                    avatar: info.avatar, role: 0, online: false, title: "")
                showMemberProfile = true
            }
        }
        .m3Card(m)
    }

    private var actionSection: some View {
        VStack(spacing: 0) {
            if isGroup && canManage {
                M3Row(icon: "square.and.pencil", title: "编辑群资料",
                      subtitle: "群名、头像、公告、禁言") { showEdit = true }
                divider
                M3Row(icon: "person.3", title: "邀请成员", subtitle: "从好友里选") { showInvite = true }
                divider
            }
            M3Row(icon: "rectangle.portrait.and.arrow.right", title: "退出群聊",
                  subtitle: isOwner ? "群主需先转让群主" : "", iconTint: m.error) {
                if isOwner {
                    store.show("群主不能直接退群，先转让群主")
                } else {
                    showLeave = true
                }
            }
            if isGroup && isOwner {
                divider
                M3Row(icon: "trash", title: "解散群聊", subtitle: "谨慎操作", iconTint: m.error) {
                    showDissolve = true
                }
            }
        }
        .m3Card(m)
    }

    private var divider: some View {
        Rectangle().fill(m.outlineVariant.opacity(0.6)).frame(height: 1).padding(.leading, 66)
    }

    private func memberActions() -> ActionSheet {
        guard let member else {
            return ActionSheet(title: Text("成员"), buttons: [.cancel()])
        }
        var buttons: [ActionSheet.Button] = []
        if canManage && member.uid != Prefs.uid {
            buttons.append(.default(Text(member.isAdmin ? "取消管理员" : "设为管理员")) {
                Task {
                    do {
                        try await Api.updateMember(chatID: chatID, userID: member.uid,
                                                   role: member.isAdmin ? 0 : 1)
                        await reload()
                    } catch { await MainActor.run { store.show(error.localizedDescription) } }
                }
            })
            buttons.append(.default(Text("修改群昵称")) {
                showNick = true
            })
            buttons.append(.destructive(Text("移出群聊")) {
                Task {
                    do {
                        try await Api.kick(chatID: chatID, userID: member.uid)
                        await reload()
                        await MainActor.run { store.show("已移出") }
                    } catch { await MainActor.run { store.show(error.localizedDescription) } }
                }
            })
        }
        if isOwner && member.uid != Prefs.uid {
            buttons.append(.destructive(Text("转让群主")) {
                Task {
                    do {
                        try await Api.transferOwner(chatID: chatID, newOwnerID: member.uid)
                        await reload()
                        await MainActor.run { store.show("已转让群主") }
                    } catch { await MainActor.run { store.show(error.localizedDescription) } }
                }
            })
        }
        buttons.append(.default(Text("查看资料")) { showMemberProfile = true })
        buttons.append(.cancel())
        return ActionSheet(title: Text(member.display), buttons: buttons)
    }

    // MARK: 数据

    private func load() {
        loading = true
        Task {
            do {
                var value = try await Api.chatInfo(chatID: chatID)
                // 私聊的 chat.ext 里往往没有 title，用对端资料补上，
                // 否则页面标题只剩「会话 1」这种占位名
                if !isGroup {
                    let peer = value.peerID > 0 ? value.peerID
                        : (store.dialogs.first(where: { $0.chatID == chatID })?.peerID ?? 0)
                    if peer > 0 {
                        value.peerID = peer
                        if let u = try? await Api.user(uid: peer) {
                            if !u.display.isEmpty { value.title = u.display }
                            if value.avatar.isEmpty { value.avatar = u.avatar }
                            await MainActor.run {
                                store.chatTitles[chatID] = u.display
                            }
                        }
                    }
                }
                await MainActor.run {
                    info = value
                    loading = false
                    if !value.title.isEmpty { store.chatTitles[chatID] = value.title }
                }
                // 成员补一次资料，避免只有 uid
                if value.isGroup, value.members.contains(where: { $0.nickname.isEmpty }) {
                    let missing = value.members.filter { $0.nickname.isEmpty }.map { $0.uid }
                    if let profiles = try? await Api.users(ids: Array(missing.prefix(100))) {
                        await MainActor.run {
                            var map: [Int: UserProfile] = [:]
                            for p in profiles { map[p.uid] = p }
                            info.members = info.members.map { mm in
                                guard let p = map[mm.uid] else { return mm }
                                var m2 = mm
                                if m2.nickname.isEmpty { m2.nickname = p.nickname }
                                if m2.avatar.isEmpty { m2.avatar = p.avatar }
                                if m2.username.isEmpty { m2.username = p.username }
                                return m2
                            }
                        }
                    }
                }
            } catch {
                await MainActor.run {
                    loading = false
                    self.error = error.localizedDescription
                    info.chatID = chatID
                    info.title = fallbackTitle
                    info.type = isGroup ? 2 : 1
                }
            }
        }
    }

    private func reload() async {
        if let value = try? await Api.chatInfo(chatID: chatID) {
            await MainActor.run { info = value }
        }
    }

    private func leaveGroup() {
        Task {
            do {
                try await Api.leaveGroup(chatID: chatID)
                await MainActor.run {
                    store.dialogs.removeAll { $0.chatID == chatID }
                    store.show("已退出群聊")
                    presentation.wrappedValue.dismiss()
                }
            } catch {
                await MainActor.run { store.show(error.localizedDescription) }
            }
        }
    }

    private func dissolveGroup() {
        Task {
            do {
                try await Api.dissolve(chatID: chatID)
                await MainActor.run {
                    store.dialogs.removeAll { $0.chatID == chatID }
                    store.show("群已解散")
                    presentation.wrappedValue.dismiss()
                }
            } catch {
                await MainActor.run { store.show(error.localizedDescription) }
            }
        }
    }
}

// MARK: - 邀请成员

struct InviteMembersView: View {
    let chatID: Int
    let existing: [Int]

    @EnvironmentObject private var store: Store
    @Environment(\.presentationMode) private var presentation
    @Environment(\.m3) private var m

    @State private var selected: Set<Int> = []
    @State private var busy = false

    private var candidates: [Friend] {
        store.friends.filter { !existing.contains($0.uid) }
    }

    var body: some View {
        NavigationView {
            VStack(spacing: 0) {
                ScrollView {
                    LazyVStack(spacing: 4) {
                        if candidates.isEmpty {
                            EmptyHint(icon: "person.2", text: "没有可邀请的好友")
                        }
                        ForEach(candidates) { friend in
                            Button {
                                if selected.contains(friend.uid) { selected.remove(friend.uid) }
                                else { selected.insert(friend.uid) }
                            } label: {
                                HStack(spacing: 12) {
                                    Avatar(title: friend.initials, tint: friend.tint, size: 42, url: friend.avatar)
                                    Text(friend.display)
                                        .font(.system(size: 14.5, weight: .medium))
                                        .foregroundColor(m.onSurface)
                                    Spacer()
                                    Image(systemName: selected.contains(friend.uid) ? "checkmark.circle.fill" : "circle")
                                        .foregroundColor(selected.contains(friend.uid) ? m.primary : m.outline)
                                }
                                .padding(.horizontal, 14)
                                .padding(.vertical, 8)
                                .background(selected.contains(friend.uid) ? m.primaryContainer.opacity(0.45) : Color.clear)
                                .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                            }
                            .buttonStyle(PressStyle())
                        }
                    }
                    .padding(14)
                }
                M3Button(title: busy ? "邀请中…" : "邀请 \(selected.count) 人",
                         icon: "person.badge.plus", fullWidth: true,
                         enabled: !selected.isEmpty && !busy) { invite() }
                    .padding(16)
            }
            .background(m.surface.ignoresSafeArea())
            .navigationBarTitle("邀请成员", displayMode: .inline)
            .navigationBarItems(leading: Button("关闭") { presentation.wrappedValue.dismiss() })
        }
    }

    private func invite() {
        busy = true
        Task {
            do {
                try await Api.invite(chatID: chatID, userIDs: Array(selected))
                await MainActor.run {
                    busy = false
                    store.show("邀请已发出")
                    presentation.wrappedValue.dismiss()
                }
            } catch {
                await MainActor.run { busy = false; store.show(error.localizedDescription) }
            }
        }
    }
}

// MARK: - 编辑群资料

struct EditGroupView: View {
    let info: ChatInfo
    var onSaved: (() async -> Void)?

    @EnvironmentObject private var store: Store
    @Environment(\.presentationMode) private var presentation
    @Environment(\.m3) private var m

    @State private var title = ""
    @State private var announcement = ""
    @State private var avatarURL = ""
    @State private var mute = false
    @State private var saving = false
    @State private var loaded = false

    var body: some View {
        NavigationView {
            ScrollView {
                VStack(spacing: 14) {
                    M3Field(label: "群名称", text: $title, placeholder: "给群起个名字", icon: "textformat")
                    M3Field(label: "群公告", text: $announcement, placeholder: "选填", icon: "megaphone")
                    M3Field(label: "群头像地址", text: $avatarURL, placeholder: "https://…", keyboard: .URL, icon: "photo")
                    HStack {
                        Text("全员禁言").font(.system(size: 14, weight: .medium)).foregroundColor(m.onSurface)
                        Spacer()
                        Toggle("", isOn: $mute).labelsHidden()
                            .toggleStyle(SwitchToggleStyle(tint: m.primary))
                    }
                    .padding(14)
                    .m3Card(m)

                    M3Button(title: saving ? "保存中…" : "保存", icon: "checkmark", fullWidth: true, enabled: !saving) {
                        save()
                    }
                }
                .padding(18)
            }
            .background(m.surface.ignoresSafeArea())
            .navigationBarTitle("编辑群资料", displayMode: .inline)
            .navigationBarItems(leading: Button("取消") { presentation.wrappedValue.dismiss() })
        }
        .onAppear {
            guard !loaded else { return }
            loaded = true
            title = info.title
            announcement = info.announcement
            avatarURL = info.avatar
            mute = info.globalMute
        }
    }

    private func save() {
        saving = true
        Task {
            do {
                try await Api.updateGroup(chatID: info.chatID,
                                          title: title.trimmingCharacters(in: .whitespacesAndNewlines),
                                          avatarURL: avatarURL.isEmpty ? nil : avatarURL,
                                          announcement: announcement,
                                          globalMute: mute)
                await onSaved?()
                await MainActor.run {
                    saving = false
                    store.show("已保存")
                    presentation.wrappedValue.dismiss()
                }
            } catch {
                await MainActor.run { saving = false; store.show(error.localizedDescription) }
            }
        }
    }
}

// MARK: - 群昵称

struct MemberNickSheet: View {
    let chatID: Int
    let member: ChatMember
    var onSaved: (() async -> Void)?

    @Environment(\.presentationMode) private var presentation
    @Environment(\.m3) private var m

    @State private var text = ""
    @State private var busy = false

    var body: some View {
        NavigationView {
            VStack(spacing: 16) {
                M3Field(label: "群昵称", text: $text, placeholder: "只在这个群显示", icon: "textformat")
                M3Button(title: busy ? "保存中…" : "保存", fullWidth: true, enabled: !busy) { save() }
                Spacer()
            }
            .padding(18)
            .background(m.surface.ignoresSafeArea())
            .navigationBarTitle("修改群昵称", displayMode: .inline)
            .navigationBarItems(leading: Button("取消") { presentation.wrappedValue.dismiss() })
        }
        .onAppear { text = member.groupNick }
    }

    private func save() {
        busy = true
        Task {
            do {
                try await Api.updateMember(chatID: chatID, userID: member.uid, groupNick: text)
                await onSaved?()
                await MainActor.run {
                    busy = false
                    presentation.wrappedValue.dismiss()
                }
            } catch {
                await MainActor.run { busy = false }
            }
        }
    }
}

// MARK: - 成员资料

struct MemberProfileSheet: View {
    let uid: Int

    @Environment(\.presentationMode) private var presentation
    @Environment(\.m3) private var m
    @State private var user: UserProfile?
    @State private var error = ""

    var body: some View {
        NavigationView {
            ScrollView {
                VStack(spacing: 14) {
                    if let user {
                        Avatar(title: user.initials, tint: user.tint, size: 82, url: user.avatar)
                        Text(user.display)
                            .font(.system(size: 21, weight: .bold))
                            .foregroundColor(m.onSurface)
                        Text("@\(user.username) · UID \(user.uid)")
                            .font(.system(size: 12))
                            .foregroundColor(m.onSurfaceVariant)
                        if !user.title.isEmpty {
                            Text(user.title)
                                .font(.system(size: 11.5, weight: .semibold))
                                .foregroundColor(m.onPrimaryContainer)
                                .padding(.horizontal, 9)
                                .padding(.vertical, 3)
                                .background(m.primaryContainer)
                                .clipShape(Capsule())
                        }
                        if !user.signature.isEmpty {
                            Text(user.signature)
                                .font(.system(size: 13.5))
                                .foregroundColor(m.onSurface)
                                .multilineTextAlignment(.center)
                                .padding(.top, 4)
                        }
                    } else if error.isEmpty {
                        ProgressView().padding(.top, 40)
                    } else {
                        EmptyHint(icon: "person.crop.circle.badge.questionmark", text: error)
                    }
                }
                .padding(20)
            }
            .background(m.surface.ignoresSafeArea())
            .navigationBarTitle("资料", displayMode: .inline)
            .navigationBarItems(trailing: Button("关闭") { presentation.wrappedValue.dismiss() })
        }
        .onAppear(perform: load)
    }

    private func load() {
        Task {
            do {
                let u = try await Api.user(uid: uid)
                await MainActor.run { user = u }
            } catch {
                await MainActor.run { self.error = error.localizedDescription }
            }
        }
    }
}
