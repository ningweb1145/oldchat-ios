import SwiftUI
import UIKit

// MARK: - 我发出的好友申请（服务端没有「我发出的申请」查询，本地记住，避免重复发）

enum SentFriendRequests {
    private static let key = "oc.sent_friend_requests"

    private static func all() -> [Int] {
        (UserDefaults.standard.string(forKey: key) ?? "")
            .split(separator: ",").compactMap { Int($0) }
    }

    static func has(_ uid: Int) -> Bool { all().contains(uid) }

    static func mark(_ uid: Int) {
        var list = all()
        if !list.contains(uid) { list.append(uid) }
        UserDefaults.standard.set(list.map(String.init).joined(separator: ","), forKey: key)
    }

    static func clear(_ uid: Int) {
        let list = all().filter { $0 != uid }
        UserDefaults.standard.set(list.map(String.init).joined(separator: ","), forKey: key)
    }
}

// MARK: - 用户资料（加好友 / 发消息 / 看动态 / 备注 / 删除）

struct UserProfileView: View {
    let uid: Int
    var fallbackName: String = ""
    var fallbackAvatar: String = ""
    var onlineHint: Bool = false
    var isSheet: Bool = true

    @EnvironmentObject private var store: Store
    @Environment(\.m3) private var m
    @Environment(\.presentationMode) private var presentation

    @State private var profile: UserProfile?
    @State private var loading = true
    @State private var loadError = ""
    @State private var showReport = false

    @State private var moments: [Moment] = []
    @State private var momentsLoading = true
    @State private var momentsError = ""

    @State private var showAdd = false
    @State private var showRemark = false
    @State private var showDelete = false
    @State private var showEdit = false
    @State private var showMoments = false
    @State private var chatTarget: Int?
    @State private var justSent = false

    private enum Relation: Equatable { case me, friend, requested, stranger }

    // MARK: 派生数据

    private var friend: Friend? { store.friends.first(where: { $0.uid == uid }) }

    private var relation: Relation {
        if uid > 0 && uid == store.me.uid { return .me }
        if friend != nil { return .friend }
        if SentFriendRequests.has(uid) || justSent { return .requested }
        return .stranger
    }

    /// 备注 > 昵称 > 传来的名字 > 兜底
    private var display: String {
        if let remark = friend?.remark, !remark.isEmpty { return remark }
        if let p = profile, !p.nickname.isEmpty { return p.nickname }
        if let p = profile, !p.username.isEmpty { return p.username }
        return fallbackName.isEmpty ? "用户\(uid)" : fallbackName
    }

    private var avatar: String {
        if let a = profile?.avatar, !a.isEmpty { return a }
        return fallbackAvatar
    }

    private var username: String { profile?.username ?? friend?.username ?? "" }
    private var online: Bool { friend?.online ?? onlineHint }
    private var isSelf: Bool { relation == .me }

    private var relationText: String {
        switch relation {
        case .me: return "我自己"
        case .friend: return "好友"
        case .requested: return "已发送申请"
        case .stranger: return "陌生人"
        }
    }

    private var relationColor: Color {
        switch relation {
        case .me: return m.tertiary
        case .friend: return m.primary
        case .requested: return m.onSurfaceVariant
        case .stranger: return m.onSurfaceVariant
        }
    }

    /// 已知的私聊会话（有就显示「聊天记录」入口）
    private var directChatID: Int? {
        store.dialogs.first(where: { !$0.isGroup && $0.peerID == uid })?.chatID
    }

    // MARK: Body

    var body: some View {
        ScrollView {
            VStack(spacing: 12) {
                header
                actionBar
                infoCard
                momentsCard
                moreCard
            }
            .padding(.horizontal, 16)
            .padding(.top, 6)
            .padding(.bottom, 40)
        }
        .background(m.surface.ignoresSafeArea())
        .navigationBarTitle("", displayMode: .inline)
        .navigationBarItems(trailing: AnyView(
            HStack(spacing: 10) {
                if uid > 0, uid != Prefs.uid {
                    Button { showReport = true } label: {
                        Image(systemName: "ellipsis.circle").foregroundColor(m.primary)
                    }
                }
                if isSheet {
                    Button("关闭") { presentation.wrappedValue.dismiss() }
                        .foregroundColor(m.primary)
                }
            }
        ))
        .sheet(isPresented: $showReport) {
            ReportUserSheet(userID: uid, chatID: 0, name: profile?.display ?? fallbackName)
        }
        .sheet(isPresented: $showAdd) {
            AddFriendSheet(user: addTarget) { onFriendRequestSent() }
                .environmentObject(store)
        }
        .sheet(isPresented: $showRemark) {
            if let f = friend {
                RemarkSheet(friend: f, text: f.remark) { await store.loadFriends() }
            }
        }
        .sheet(isPresented: $showEdit) {
            EditProfileView().environmentObject(store)
        }
        .sheet(isPresented: $showMoments) {
            NavigationView {
                UserMomentsView(uid: uid, name: display)
                    .environmentObject(store)
                    .navigationBarItems(leading: Button("关闭") { showMoments = false })
            }
            .navigationViewStyle(StackNavigationViewStyle())
        }
        .sheet(item: Binding(get: { chatTarget.map { IntRef(id: $0) } },
                             set: { chatTarget = $0?.id })) { ref in
            ChatView(chatID: ref.id, title: display, isGroup: false)
                .environmentObject(store)
        }
        .alert(isPresented: $showDelete) {
            Alert(title: Text("删除好友？"),
                  message: Text("聊天记录不会删除，但对方会从通讯录消失。"),
                  primaryButton: .destructive(Text("删除")) { deleteFriend() },
                  secondaryButton: .cancel(Text("取消")))
        }
        .onAppear(perform: loadAll)
    }

    private var addTarget: UserProfile {
        if let p = profile { return p }
        return UserProfile(uid: uid, username: username, nickname: display, avatar: avatar)
    }

    // MARK: 名片

    private var header: some View {
        VStack(spacing: 0) {
            ZStack(alignment: .top) {
                LinearGradient(colors: [m.primary.opacity(0.92), m.tertiary.opacity(0.78)],
                               startPoint: .topLeading, endPoint: .bottomTrailing)
                    .frame(height: 116)

                HStack {
                    Spacer()
                    if online {
                        HStack(spacing: 5) {
                            Circle().fill(Color.white).frame(width: 6, height: 6)
                            Text("在线")
                                .font(.system(size: 10.5, weight: .semibold))
                                .foregroundColor(.white)
                        }
                        .padding(.horizontal, 9)
                        .padding(.vertical, 5)
                        .background(Color.black.opacity(0.22))
                        .clipShape(Capsule())
                    }
                }
                .padding(.horizontal, 14)
                .padding(.top, 10)
            }
            .clipShape(RoundedCorner(radius: M3Shape.xlarge, corners: [.topLeft, .topRight]))

            VStack(spacing: 7) {
                Avatar(title: display.isEmpty ? "?" : String(display.prefix(1)),
                       tint: Palette.forID(uid), size: 88, url: avatar, online: online)
                    .overlay(Circle().stroke(m.surfaceLow, lineWidth: 4))
                    .offset(y: -44)
                    .padding(.bottom, -34)

                Text(display)
                    .font(.system(size: 22, weight: .bold))
                    .foregroundColor(m.onSurface)
                    .multilineTextAlignment(.center)

                HStack(spacing: 6) {
                    if !username.isEmpty {
                        Text("@\(username)")
                            .font(.system(size: 12))
                            .foregroundColor(m.onSurfaceVariant)
                    }
                    Text("UID \(uid)")
                        .font(.system(size: 11, weight: .medium))
                        .foregroundColor(m.onSurfaceVariant)
                        .padding(.horizontal, 7)
                        .padding(.vertical, 2)
                        .background(m.surfaceHighest)
                        .clipShape(Capsule())
                }

                HStack(spacing: 6) {
                    if let title = profile?.title, !title.isEmpty {
                        chip(title, fg: m.onPrimaryContainer, bg: m.primaryContainer)
                    }
                    chip(relationText, fg: relationColor, bg: relationColor.opacity(0.12))
                }

                if let sig = profile?.signature, !sig.isEmpty {
                    Text(sig)
                        .font(.system(size: 13))
                        .foregroundColor(m.onSurfaceVariant)
                        .multilineTextAlignment(.center)
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(.horizontal, 18)
                        .padding(.top, 1)
                }

                if !loadError.isEmpty {
                    Button(action: loadAll) {
                        HStack(spacing: 5) {
                            Image(systemName: "arrow.clockwise").font(.system(size: 10, weight: .semibold))
                            Text("资料加载失败，点击重试").font(.system(size: 11))
                        }
                        .foregroundColor(m.error)
                    }
                    .buttonStyle(PressStyle())
                }
            }
            .padding(.bottom, 16)
        }
        .frame(maxWidth: .infinity)
        .m3Card(m, radius: M3Shape.xlarge)
    }

    private func chip(_ text: String, fg: Color, bg: Color) -> some View {
        Text(text)
            .font(.system(size: 10.5, weight: .semibold))
            .foregroundColor(fg)
            .lineLimit(1)
            .padding(.horizontal, 9)
            .padding(.vertical, 3)
            .background(bg)
            .clipShape(Capsule())
    }

    // MARK: 主操作

    private var actionBar: some View {
        HStack(spacing: 9) {
            actionCell(icon: "bubble.left.fill", title: "发消息",
                       tint: m.onPrimary, bg: m.primary, enabled: !isSelf) {
                openChat()
            }

            switch relation {
            case .friend:
                actionCell(icon: "photo.on.rectangle", title: "朋友圈",
                           tint: m.onSecondaryContainer, bg: m.secondaryContainer) {
                    showMoments = true
                }
            case .requested:
                actionCell(icon: "hourglass", title: "等待验证",
                           tint: m.onSurfaceVariant, bg: m.surfaceHighest, enabled: false) {}
            case .stranger:
                actionCell(icon: "person.badge.plus", title: "加好友",
                           tint: m.onSecondaryContainer, bg: m.secondaryContainer) {
                    showAdd = true
                }
            case .me:
                actionCell(icon: "square.and.pencil", title: "编辑资料",
                           tint: m.onSecondaryContainer, bg: m.secondaryContainer) {
                    showEdit = true
                }
            }

            actionCell(icon: "photo.on.rectangle.angled", title: "动态",
                       tint: m.onTertiaryContainer, bg: m.tertiaryContainer) {
                showMoments = true
            }
        }
    }

    private func actionCell(icon: String, title: String, tint: Color, bg: Color,
                            enabled: Bool = true, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(spacing: 7) {
                Image(systemName: icon)
                    .font(.system(size: 18, weight: .medium))
                    .foregroundColor(enabled ? tint : tint.opacity(0.5))
                Text(title)
                    .font(.system(size: 11.5, weight: .semibold))
                    .foregroundColor(enabled ? tint : tint.opacity(0.5))
                    .lineLimit(1)
            }
            .frame(maxWidth: .infinity)
            .frame(height: 74)
            .background(enabled ? bg : bg.opacity(0.45))
            .clipShape(RoundedRectangle(cornerRadius: M3Shape.large, style: .continuous))
        }
        .buttonStyle(PressStyle())
        .disabled(!enabled)
    }

    // MARK: 资料

    private var infoCard: some View {
        VStack(spacing: 0) {
            sectionTitle("资料")
            row(icon: "at", title: "用户名",
                detail: username.isEmpty ? "—" : username) {
                copy(username.isEmpty ? "UID \(uid)" : username)
            }
            divider
            row(icon: "number", title: "旧聊号",
                detail: "UID \(uid)") { copy("UID \(uid)") }
            if let p = profile, !p.nickname.isEmpty, p.nickname != display {
                divider
                row(icon: "person.text.rectangle", title: "昵称", detail: p.nickname) {}
            }
            if let p = profile, !p.email.isEmpty, isSelf {
                divider
                row(icon: "envelope", title: "邮箱", detail: p.email) {}
            }
            if let p = profile, p.reputation > 0 {
                divider
                row(icon: "checkmark.seal", title: "信誉分", detail: "\(p.reputation)") {}
            }
            if let chatID = directChatID {
                divider
                row(icon: "clock.arrow.circlepath", title: "聊天记录",
                    detail: "查看") { chatTarget = chatID }
            }
        }
        .m3Card(m)
    }

    private var moreCard: some View {
        VStack(spacing: 0) {
            sectionTitle("操作")
            if relation == .friend {
                row(icon: "tag", title: "设置备注", detail: friend?.remark ?? "") {
                    showRemark = true
                }
                divider
                row(icon: "photo.on.rectangle", title: "TA 的朋友圈", detail: "\(moments.count) 条") {
                    showMoments = true
                }
                divider
                row(icon: "person.badge.minus", title: "删除好友", iconTint: m.error) {
                    showDelete = true
                }
            } else if relation == .stranger || relation == .requested {
                row(icon: "person.badge.plus", title: relation == .requested ? "已发送好友申请" : "加为好友",
                    detail: relation == .requested ? "等待对方通过" : "", iconTint: m.primary) {
                    if relation == .stranger { showAdd = true }
                }
                divider
                row(icon: "doc.on.doc", title: "复制资料", detail: "") { copyProfile() }
            } else {
                row(icon: "square.and.pencil", title: "编辑我的资料", detail: "") { showEdit = true }
                divider
                row(icon: "doc.on.doc", title: "复制我的资料", detail: "") { copyProfile() }
            }
        }
        .m3Card(m)
    }

    private func sectionTitle(_ text: String) -> some View {
        HStack {
            Text(text)
                .font(.system(size: 11.5, weight: .semibold))
                .foregroundColor(m.onSurfaceVariant)
            Spacer()
        }
        .padding(.horizontal, 14)
        .padding(.top, 12)
        .padding(.bottom, 4)
    }

    private func row(icon: String, title: String, detail: String = "",
                     iconTint: Color? = nil, action: @escaping () -> Void) -> some View {
        M3Row(icon: icon, title: title, detail: detail, iconTint: iconTint, action: action)
    }

    private var divider: some View {
        Rectangle().fill(m.outlineVariant.opacity(0.55))
            .frame(height: 1)
            .padding(.leading, 66)
    }

    // MARK: 动态预览

    private var momentsCard: some View {
        VStack(spacing: 0) {
            HStack {
                Text("动态")
                    .font(.system(size: 11.5, weight: .semibold))
                    .foregroundColor(m.onSurfaceVariant)
                Spacer()
                if !moments.isEmpty {
                    Button { showMoments = true } label: {
                        HStack(spacing: 2) {
                            Text("查看全部").font(.system(size: 11.5, weight: .medium))
                            Image(systemName: "chevron.right").font(.system(size: 9, weight: .bold))
                        }
                        .foregroundColor(m.primary)
                    }
                    .buttonStyle(PressStyle())
                }
            }
            .padding(.horizontal, 14)
            .padding(.top, 12)
            .padding(.bottom, 8)

            if momentsLoading {
                HStack(spacing: 8) {
                    ProgressView().scaleEffect(0.7)
                    Text("正在加载动态…")
                        .font(.system(size: 11.5))
                        .foregroundColor(m.onSurfaceVariant)
                    Spacer()
                }
                .padding(.horizontal, 14)
                .padding(.bottom, 14)
            } else if moments.isEmpty {
                HStack(spacing: 8) {
                    Image(systemName: "photo.on.rectangle")
                        .font(.system(size: 14))
                        .foregroundColor(m.onSurfaceVariant.opacity(0.7))
                    Text(momentsError.isEmpty ? "还没有发过动态" : "动态不可见")
                        .font(.system(size: 12))
                        .foregroundColor(m.onSurfaceVariant)
                    Spacer()
                }
                .padding(.horizontal, 14)
                .padding(.bottom, 14)
            } else {
                VStack(spacing: 7) {
                    ForEach(moments.prefix(3)) { moment in
                        momentPeek(moment)
                            .onTapGesture { showMoments = true }
                    }
                }
                .padding(.horizontal, 10)
                .padding(.bottom, 10)
            }
        }
        .m3Card(m)
    }

    private func momentPeek(_ moment: Moment) -> some View {
        HStack(alignment: .top, spacing: 10) {
            VStack(alignment: .leading, spacing: 5) {
                Text(moment.body.isEmpty ? "[图片动态]" : moment.body)
                    .font(.system(size: 13.5))
                    .foregroundColor(m.onSurface)
                    .lineLimit(2)
                    .fixedSize(horizontal: false, vertical: true)
                HStack(spacing: 9) {
                    Text(Fmt.moment(moment.createdAt))
                    if moment.likeCount > 0 {
                        Label("\(moment.likeCount)", systemImage: "heart")
                    }
                    if !moment.comments.isEmpty {
                        Label("\(moment.comments.count)", systemImage: "text.bubble")
                    }
                }
                .font(.system(size: 10))
                .foregroundColor(m.onSurfaceVariant)
            }
            Spacer(minLength: 0)
            if let ref = thumb(moment) {
                WebImage(url: ref)
                    .frame(width: 54, height: 54)
                    .clipShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
            }
        }
        .padding(10)
        .background(m.surfaceHigh)
        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
    }

    private func thumb(_ moment: Moment) -> String? {
        for url in moment.images where !url.isEmpty { return url }
        if let id = moment.mediaIDs.first { return MediaRef.build(scope: 0, mediaID: id) }
        return nil
    }

    // MARK: 动作

    private func openChat() {
        if let id = directChatID {
            chatTarget = id
            return
        }
        store.openDirect(peer: uid) { id in chatTarget = id }
    }

    private func onFriendRequestSent() {
        SentFriendRequests.mark(uid)
        justSent = true
        store.show("好友申请已发送")
        Task { await store.loadRequests() }
    }

    private func deleteFriend() {
        Task {
            try? await Api.deleteFriend(uid: uid)
            SentFriendRequests.clear(uid)
            await store.loadFriends()
            await MainActor.run { presentation.wrappedValue.dismiss() }
        }
    }

    private func copy(_ text: String) {
        guard !text.isEmpty else { return }
        UIPasteboard.general.string = text
        store.show("已复制")
    }

    private func copyProfile() {
        var lines = [display]
        if !username.isEmpty { lines.append("@\(username)") }
        lines.append("UID \(uid)")
        if let sig = profile?.signature, !sig.isEmpty { lines.append(sig) }
        copy(lines.joined(separator: "\n"))
    }

    // MARK: 加载

    private func loadAll() {
        guard uid > 0 else { loading = false; loadError = "无效的用户"; return }
        if store.friends.contains(where: { $0.uid == uid }) { SentFriendRequests.clear(uid) }
        loading = true
        loadError = ""
        Task {
            do {
                let p = try await Api.user(uid: uid)
                await MainActor.run { profile = p; loading = false }
            } catch {
                await MainActor.run {
                    loading = false
                    loadError = error.localizedDescription
                }
            }
            await loadMoments()
        }
    }

    private func loadMoments() async {
        await MainActor.run { momentsLoading = true }
        do {
            let list = try await Api.userMoments(uid: uid, limit: 3)
            await MainActor.run {
                moments = list
                momentsLoading = false
                momentsError = ""
            }
        } catch {
            await MainActor.run {
                momentsLoading = false
                momentsError = error.localizedDescription
            }
        }
    }
}

// MARK: - Sheet 包装（聊天里点头像、搜索结果、好友申请都走这里）

struct UserProfileSheet: View {
    let uid: Int
    var name: String = ""
    var avatar: String = ""
    var online: Bool = false

    var body: some View {
        NavigationView {
            UserProfileView(uid: uid, fallbackName: name, fallbackAvatar: avatar,
                            onlineHint: online, isSheet: true)
        }
        .navigationViewStyle(StackNavigationViewStyle())
    }
}

// MARK: - 圆角（只圆上面两角，给封面用）

struct RoundedCorner: Shape {
    var radius: CGFloat = 12
    var corners: UIRectCorner = .allCorners

    func path(in rect: CGRect) -> Path {
        let path = UIBezierPath(roundedRect: rect, byRoundingCorners: corners,
                                cornerRadii: CGSize(width: radius, height: radius))
        return Path(path.cgPath)
    }
}
