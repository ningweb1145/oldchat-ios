import SwiftUI

struct ContactsView: View {
    @EnvironmentObject private var store: Store
    @Environment(\.m3) private var m

    @State private var query = ""
    @State private var showSearch = false
    @State private var showRequests = false

    private var filtered: [Friend] {
        let list = store.friends.sorted { $0.display.localizedCompare($1.display) == .orderedAscending }
        guard !query.isEmpty else { return list }
        return list.filter {
            $0.display.lowercased().contains(query.lowercased()) ||
            $0.username.lowercased().contains(query.lowercased())
        }
    }

    var body: some View {
        NavigationView {
            VStack(spacing: 0) {
                header
                ScrollView {
                    LazyVStack(spacing: 8) {
                        entryRow(icon: "person.badge.plus", title: "新的朋友",
                                 subtitle: store.pendingRequests > 0 ? "\(store.pendingRequests) 条待处理" : "好友申请",
                                 tint: m.tertiary, badge: store.pendingRequests) {
                            showRequests = true
                        }

                        if filtered.isEmpty {
                            EmptyHint(icon: "person.2",
                                      text: store.friends.isEmpty ? "还没有好友\n点右上角搜索用户名加好友" : "没有匹配的联系人",
                                      actionTitle: store.friends.isEmpty ? "加好友" : nil,
                                      action: store.friends.isEmpty ? { showSearch = true } : nil)
                        } else {
                            ForEach(filtered) { friend in
                                NavigationLink(destination: FriendDetailView(friend: friend)) {
                                    row(friend)
                                }
                                .buttonStyle(PressStyle())
                            }
                        }
                    }
                    .padding(.horizontal, 16)
                    .padding(.top, 4)
                    .padding(.bottom, 110)
                }
            }
            .navigationBarHidden(true)
        .nativeSwipeBack()
            .sheet(isPresented: $showSearch) { UserSearchView().environmentObject(store) }
            .sheet(isPresented: $showRequests) { NewFriendsView().environmentObject(store) }
        }
        .navigationViewStyle(StackNavigationViewStyle())
    }

    private var header: some View {
        VStack(spacing: 12) {
            HStack {
                VStack(alignment: .leading, spacing: 3) {
                    Text("通讯录")
                        .font(.system(size: 32, weight: .bold))
                        .foregroundColor(m.onSurface)
                    Text("\(store.friends.count) 位好友 · 实时在线状态")
                        .font(.system(size: 11.5))
                        .foregroundColor(m.onSurfaceVariant)
                }
                Spacer()
                Button { showSearch = true } label: {
                    ZStack {
                        Circle().fill(m.primaryContainer).frame(width: 44, height: 44)
                        Image(systemName: "person.badge.plus")
                            .font(.system(size: 17, weight: .semibold))
                            .foregroundColor(m.onPrimaryContainer)
                    }
                }
            }

            HStack(spacing: 9) {
                Image(systemName: "magnifyingglass")
                    .font(.system(size: 14))
                    .foregroundColor(m.onSurfaceVariant)
                TextField("搜索联系人", text: $query)
                    .font(.system(size: 14.5))
                if !query.isEmpty {
                    Button { query = "" } label: {
                        Image(systemName: "xmark.circle.fill").foregroundColor(m.onSurfaceVariant)
                    }
                }
            }
            .padding(.horizontal, 14)
            .frame(height: 44)
            .background(m.surfaceHigh)
            .clipShape(Capsule())
        }
        .padding(.horizontal, 20)
        .padding(.top, 8)
        .padding(.bottom, 10)
    }

    private func entryRow(icon: String, title: String, subtitle: String,
                          tint: Color, badge: Int, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 13) {
                ZStack {
                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .fill(tint.opacity(0.16))
                        .frame(width: 46, height: 46)
                    Image(systemName: icon)
                        .font(.system(size: 19, weight: .medium))
                        .foregroundColor(tint)
                }
                VStack(alignment: .leading, spacing: 2) {
                    Text(title).font(.system(size: 15, weight: .semibold)).foregroundColor(m.onSurface)
                    Text(subtitle).font(.system(size: 11.5)).foregroundColor(m.onSurfaceVariant)
                }
                Spacer()
                if badge > 0 { Badge(count: badge) }
                Image(systemName: "chevron.right")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundColor(m.onSurfaceVariant.opacity(0.7))
            }
            .padding(12)
            .m3Card(m)
        }
        .buttonStyle(PressStyle())
    }

    private func row(_ friend: Friend) -> some View {
        HStack(spacing: 13) {
            Avatar(title: friend.initials, tint: friend.tint, size: 46, url: friend.avatar, online: friend.online)
            VStack(alignment: .leading, spacing: 3) {
                Text(friend.display)
                    .font(.system(size: 15, weight: .medium))
                    .foregroundColor(m.onSurface)
                Text(friend.online ? "在线" : "@\(friend.username)")
                    .font(.system(size: 11.5))
                    .foregroundColor(friend.online ? m.success : m.onSurfaceVariant)
            }
            Spacer()
            Image(systemName: "chevron.right")
                .font(.system(size: 12, weight: .semibold))
                .foregroundColor(m.onSurfaceVariant.opacity(0.7))
        }
        .padding(.horizontal, 13)
        .padding(.vertical, 10)
        .m3Card(m)
    }
}

// MARK: - 好友资料

struct FriendDetailView: View {
    let friend: Friend

    @EnvironmentObject private var store: Store
    @Environment(\.m3) private var m
    @Environment(\.presentationMode) private var presentation

    @State private var profile: UserProfile?
    @State private var showRemark = false
    @State private var remark = ""
    @State private var showDelete = false
    @State private var chatTarget: Int?
    @State private var showMoments = false

    var body: some View {
        ScrollView {
            VStack(spacing: 14) {
                VStack(spacing: 10) {
                    Avatar(title: (profile?.initials ?? friend.initials),
                           tint: (profile?.tint ?? friend.tint), size: 84,
                           url: (profile?.avatar ?? friend.avatar), online: friend.online)
                    Text(friend.display)
                        .font(.system(size: 22, weight: .bold))
                        .foregroundColor(m.onSurface)
                    Text("@\(friend.username) · UID \(friend.uid)")
                        .font(.system(size: 12))
                        .foregroundColor(m.onSurfaceVariant)
                    if let title = profile?.title, !title.isEmpty {
                        Text(title)
                            .font(.system(size: 11.5, weight: .semibold))
                            .foregroundColor(m.onPrimaryContainer)
                            .padding(.horizontal, 9).padding(.vertical, 3)
                            .background(m.primaryContainer).clipShape(Capsule())
                    }
                    if let sig = profile?.signature, !sig.isEmpty {
                        Text(sig)
                            .font(.system(size: 13))
                            .foregroundColor(m.onSurface)
                            .multilineTextAlignment(.center)
                            .padding(.top, 2)
                    }
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 20)
                .m3Card(m, radius: M3Shape.xlarge)

                HStack(spacing: 10) {
                    M3Button(title: "发消息", icon: "bubble.left", fullWidth: true) {
                        store.openDirect(peer: friend.uid) { id in
                            chatTarget = id
                        }
                    }
                    M3Button(title: "朋友圈", icon: "photo.on.rectangle", kind: .tonal, fullWidth: true) {
                        showMoments = true
                    }
                }

                VStack(spacing: 0) {
                    M3Row(icon: "tag", title: "设置备注", detail: friend.remark) {
                        remark = friend.remark
                        showRemark = true
                    }
                    Rectangle().fill(m.outlineVariant.opacity(0.6)).frame(height: 1).padding(.leading, 66)
                    M3Row(icon: "person.badge.minus", title: "删除好友", iconTint: m.error) {
                        showDelete = true
                    }
                }
                .m3Card(m)
            }
            .padding(16)
            .padding(.bottom, 30)
        }
        .background(m.surface.ignoresSafeArea())
        .navigationBarTitle("", displayMode: .inline)
        .sheet(isPresented: $showRemark) {
            RemarkSheet(friend: friend, text: remark) { await store.loadFriends() }
        }
        .sheet(isPresented: $showMoments) {
            UserMomentsView(uid: friend.uid, name: friend.display)
        }
        .sheet(item: Binding(get: { chatTarget.map { IntRef(id: $0) } },
                             set: { chatTarget = $0?.id })) { ref in
            ChatView(chatID: ref.id, title: friend.display, isGroup: false)
                .environmentObject(store)
        }
        .alert(isPresented: $showDelete) {
            Alert(title: Text("删除好友？"),
                  message: Text("聊天记录不会删除，但对方会从通讯录消失。"),
                  primaryButton: .destructive(Text("删除")) {
                      Task {
                          try? await Api.deleteFriend(uid: friend.uid)
                          await store.loadFriends()
                          await MainActor.run { presentation.wrappedValue.dismiss() }
                      }
                  },
                  secondaryButton: .cancel(Text("取消")))
        }
        .onAppear {
            Task {
                if let p = try? await Api.user(uid: friend.uid) {
                    await MainActor.run { profile = p }
                }
            }
        }
    }
}

struct IntRef: Identifiable { let id: Int }

extension UserProfile: Identifiable {
    var id: Int { uid }
}

struct RemarkSheet: View {
    let friend: Friend
    @State var text: String
    var onSaved: (() async -> Void)?

    @Environment(\.presentationMode) private var presentation
    @Environment(\.m3) private var m
    @State private var busy = false

    var body: some View {
        NavigationView {
            VStack(spacing: 16) {
                M3Field(label: "备注名", text: $text, placeholder: friend.nickname, icon: "tag")
                M3Button(title: busy ? "保存中…" : "保存", fullWidth: true, enabled: !busy) { save() }
                Spacer()
            }
            .padding(18)
            .background(m.surface.ignoresSafeArea())
            .navigationBarTitle("设置备注", displayMode: .inline)
            .navigationBarItems(leading: Button("取消") { presentation.wrappedValue.dismiss() })
        }
    }

    private func save() {
        busy = true
        Task {
            do {
                try await Api.setRemark(uid: friend.uid, remark: text)
                await onSaved?()
                await MainActor.run { busy = false; presentation.wrappedValue.dismiss() }
            } catch {
                await MainActor.run { busy = false }
            }
        }
    }
}

// MARK: - 新的朋友

struct NewFriendsView: View {
    @EnvironmentObject private var store: Store
    @Environment(\.presentationMode) private var presentation
    @Environment(\.m3) private var m

    @State private var busyID = 0

    var body: some View {
        NavigationView {
            ScrollView {
                LazyVStack(spacing: 8) {
                    if store.friendRequests.isEmpty {
                        EmptyHint(icon: "person.badge.plus", text: "没有新的好友申请")
                    } else {
                        ForEach(store.friendRequests) { req in
                            HStack(spacing: 12) {
                                Avatar(title: req.display.isEmpty ? "?" : String(req.display.prefix(1)),
                                       tint: Palette.forID(req.fromUID), size: 46, url: req.avatar)
                                VStack(alignment: .leading, spacing: 3) {
                                    Text(req.display)
                                        .font(.system(size: 14.5, weight: .semibold))
                                        .foregroundColor(m.onSurface)
                                    if !req.message.isEmpty {
                                        Text(req.message)
                                            .font(.system(size: 11.5))
                                            .foregroundColor(m.onSurfaceVariant)
                                            .lineLimit(2)
                                    }
                                    if !req.pending {
                                        Text(req.status == "accepted" ? "已同意" : "已拒绝")
                                            .font(.system(size: 10.5))
                                            .foregroundColor(m.onSurfaceVariant)
                                    }
                                }
                                Spacer()
                                if req.pending {
                                    HStack(spacing: 6) {
                                        Button {
                                            respond(req, accept: false)
                                        } label: {
                                            Text("拒绝")
                                                .font(.system(size: 12, weight: .medium))
                                                .foregroundColor(m.onSurfaceVariant)
                                                .padding(.horizontal, 11).frame(height: 32)
                                                .background(m.surfaceHighest).clipShape(Capsule())
                                        }
                                        Button {
                                            respond(req, accept: true)
                                        } label: {
                                            Text("同意")
                                                .font(.system(size: 12, weight: .semibold))
                                                .foregroundColor(m.onPrimary)
                                                .padding(.horizontal, 11).frame(height: 32)
                                                .background(m.primary).clipShape(Capsule())
                                        }
                                    }
                                    .disabled(busyID == req.id)
                                }
                            }
                            .padding(12)
                            .m3Card(m)
                        }
                    }
                }
                .padding(16)
            }
            .background(m.surface.ignoresSafeArea())
            .navigationBarTitle("新的朋友", displayMode: .inline)
            .navigationBarItems(trailing: Button("关闭") { presentation.wrappedValue.dismiss() })
        }
        .onAppear {
            Task { await store.loadRequests() }
        }
    }

    private func respond(_ req: FriendRequest, accept: Bool) {
        busyID = req.id
        Task {
            do {
                try await Api.respondFriendRequest(id: req.id, accept: accept)
                await store.loadRequests()
                if accept { await store.loadFriends() }
                await MainActor.run { busyID = 0; store.show(accept ? "已同意" : "已拒绝") }
            } catch {
                await MainActor.run { busyID = 0; store.show(error.localizedDescription) }
            }
        }
    }
}

// MARK: - 搜人 / 加好友

struct UserSearchView: View {
    @EnvironmentObject private var store: Store
    @Environment(\.presentationMode) private var presentation
    @Environment(\.m3) private var m

    @State private var q = ""
    @State private var results: [UserProfile] = []
    @State private var searching = false
    @State private var error = ""
    @State private var target: UserProfile?

    var body: some View {
        NavigationView {
            VStack(spacing: 12) {
                HStack(spacing: 9) {
                    Image(systemName: "magnifyingglass").foregroundColor(m.onSurfaceVariant)
                    TextField("用户名 / 旧号 / UID", text: $q, onCommit: search)
                        .font(.system(size: 14.5))
                        .autocapitalization(.none)
                    if searching { ProgressView() }
                }
                .padding(.horizontal, 14)
                .frame(height: 46)
                .background(m.surfaceHigh)
                .clipShape(Capsule())
                .padding(.horizontal, 16)
                .padding(.top, 8)

                if !error.isEmpty {
                    Text(error).font(.system(size: 12)).foregroundColor(m.error)
                }

                ScrollView {
                    LazyVStack(spacing: 8) {
                        if results.isEmpty {
                            EmptyHint(icon: "magnifyingglass", text: q.isEmpty ? "输入用户名找人" : "没有找到这个人")
                        }
                        ForEach(results, id: \.uid) { user in
                            HStack(spacing: 12) {
                                Avatar(title: user.initials, tint: user.tint, size: 46, url: user.avatar)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(user.display)
                                        .font(.system(size: 14.5, weight: .semibold))
                                        .foregroundColor(m.onSurface)
                                    Text("@\(user.username) · UID \(user.uid)")
                                        .font(.system(size: 11))
                                        .foregroundColor(m.onSurfaceVariant)
                                }
                                Spacer()
                                if store.friends.contains(where: { $0.uid == user.uid }) {
                                    Text("已是好友")
                                        .font(.system(size: 11))
                                        .foregroundColor(m.onSurfaceVariant)
                                } else {
                                    Button {
                                        target = user
                                    } label: {
                                        Text("加好友")
                                            .font(.system(size: 12, weight: .semibold))
                                            .foregroundColor(m.onPrimary)
                                            .padding(.horizontal, 12).frame(height: 32)
                                            .background(m.primary).clipShape(Capsule())
                                    }
                                }
                            }
                            .padding(12)
                            .m3Card(m)
                        }
                    }
                    .padding(16)
                }
            }
            .background(m.surface.ignoresSafeArea())
            .navigationBarTitle("加好友", displayMode: .inline)
            .navigationBarItems(trailing: Button("关闭") { presentation.wrappedValue.dismiss() })
            .sheet(item: $target) { user in
                AddFriendSheet(user: user) {
                    Task {
                        await store.loadRequests()
                    }
                }
            }
        }
    }

    private func search() {
        let text = q.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return }
        searching = true
        error = ""
        Task {
            do {
                let list = try await Api.findUsers(text)
                await MainActor.run { results = list; searching = false }
            } catch {
                await MainActor.run { searching = false; self.error = error.localizedDescription }
            }
        }
    }
}

struct AddFriendSheet: View {
    let user: UserProfile
    var onSent: (() -> Void)?

    @Environment(\.presentationMode) private var presentation
    @Environment(\.m3) private var m

    @State private var message = "你好，我在旧聊看到你"
    @State private var busy = false
    @State private var error = ""

    var body: some View {
        NavigationView {
            VStack(spacing: 16) {
                HStack(spacing: 12) {
                    Avatar(title: user.initials, tint: user.tint, size: 54, url: user.avatar)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(user.display).font(.system(size: 16, weight: .semibold)).foregroundColor(m.onSurface)
                        Text("@\(user.username)").font(.system(size: 12)).foregroundColor(m.onSurfaceVariant)
                    }
                    Spacer()
                }
                .padding(14)
                .m3Card(m)

                M3Field(label: "验证消息", text: $message, placeholder: "打个招呼", icon: "text.bubble")
                if !error.isEmpty {
                    Text(error).font(.system(size: 12)).foregroundColor(m.error)
                }
                M3Button(title: busy ? "发送中…" : "发送好友申请", icon: "paperplane", fullWidth: true, enabled: !busy) {
                    send()
                }
                Spacer()
            }
            .padding(18)
            .background(m.surface.ignoresSafeArea())
            .navigationBarTitle("加好友", displayMode: .inline)
            .navigationBarItems(leading: Button("取消") { presentation.wrappedValue.dismiss() })
        }
    }

    private func send() {
        busy = true
        Task {
            do {
                try await Api.addFriend(uid: user.uid, message: message)
                await MainActor.run {
                    busy = false
                    onSent?()
                    presentation.wrappedValue.dismiss()
                }
            } catch {
                await MainActor.run { busy = false; self.error = error.localizedDescription }
            }
        }
    }
}

// MARK: - 建群

struct NewGroupView: View {
    @EnvironmentObject private var store: Store
    @Environment(\.presentationMode) private var presentation
    @Environment(\.m3) private var m

    @State private var title = ""
    @State private var selected: Set<Int> = []
    @State private var busy = false
    @State private var error = ""

    var body: some View {
        NavigationView {
            VStack(spacing: 0) {
                VStack(spacing: 12) {
                    M3Field(label: "群名称", text: $title, placeholder: "例如 产品讨论组", icon: "textformat")
                    Text("已选 \(selected.count) 人")
                        .font(.system(size: 12))
                        .foregroundColor(m.onSurfaceVariant)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                .padding(16)

                ScrollView {
                    LazyVStack(spacing: 4) {
                        if store.friends.isEmpty {
                            EmptyHint(icon: "person.2", text: "还没有好友可以拉进群")
                        }
                        ForEach(store.friends) { friend in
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
                    .padding(.horizontal, 14)
                }

                if !error.isEmpty {
                    Text(error).font(.system(size: 12)).foregroundColor(m.error).padding(.top, 4)
                }

                M3Button(title: busy ? "创建中…" : "创建群聊",
                         icon: "person.3", fullWidth: true,
                         enabled: !busy && !title.trimmingCharacters(in: .whitespaces).isEmpty) {
                    create()
                }
                .padding(16)
            }
            .background(m.surface.ignoresSafeArea())
            .navigationBarTitle("发起群聊", displayMode: .inline)
            .navigationBarItems(leading: Button("取消") { presentation.wrappedValue.dismiss() })
        }
    }

    private func create() {
        busy = true
        error = ""
        Task {
            do {
                _ = try await Api.createGroup(title: title.trimmingCharacters(in: .whitespaces),
                                              memberIDs: Array(selected))
                await store.loadDialogs()
                await MainActor.run {
                    busy = false
                    store.show("群已创建")
                    presentation.wrappedValue.dismiss()
                }
            } catch {
                await MainActor.run { busy = false; self.error = error.localizedDescription }
            }
        }
    }
}
