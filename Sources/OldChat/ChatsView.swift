import SwiftUI

struct ChatsView: View {
    @EnvironmentObject private var store: Store
    @Environment(\.m3) private var m
    @ObservedObject private var home = HomeBackground.shared

    @State private var query = ""
    /// 顶部“实时同步中”那个点的呼吸动画
    @State private var livePulse = false
    @State private var showGroup = false
    @State private var showJoin = false
    @State private var showSearchUser = false

    private var list: [Dialog] {
        let sorted = store.dialogs.sorted {
            if $0.pinned != $1.pinned { return $0.pinned && !$1.pinned }
            return $0.activity > $1.activity
        }
        guard !query.isEmpty else { return sorted }
        return sorted.filter { $0.title.lowercased().contains(query.lowercased()) }
    }

    var body: some View {
        NavigationView {
            ZStack(alignment: .bottomTrailing) {
                m.surface.ignoresSafeArea()
                homeLayer

                VStack(spacing: 0) {
                    header
                    if list.isEmpty {
                        ScrollView {
                            EmptyHint(icon: "bubble.left.and.bubble.right",
                                      text: store.dialogs.isEmpty ? "还没有会话\n去通讯录找个人聊两句" : "没有匹配的会话",
                                      actionTitle: store.dialogs.isEmpty ? "去通讯录" : nil,
                                      action: nil)
                            .padding(.horizontal, 16)
                        }
                    } else {
                        ScrollView {
                            LazyVStack(spacing: 8) {
                                ForEach(list) { dialog in
                                    NavigationLink(destination: ChatView(chatID: dialog.chatID,
                                                                        title: dialog.displayTitle,
                                                                        isGroup: dialog.isGroup)) {
                                        row(dialog)
                                    }
                                    .buttonStyle(PressStyle())
                                }
                            }
                            .padding(.horizontal, 16)
                            .padding(.top, 4)
                            .padding(.bottom, 110)
                        }
                    }
                }

                M3FAB(icon: "square.and.pencil") { showGroup = true }
                    .padding(.trailing, 20)
                    .padding(.bottom, 92)
            }
            .navigationBarHidden(true)
        .nativeSwipeBack()
            .sheet(isPresented: $showGroup) { NewGroupView().environmentObject(store) }
            .sheet(isPresented: $showJoin) { JoinGroupView().environmentObject(store) }
            .sheet(isPresented: $showSearchUser) { UserSearchView().environmentObject(store) }
        }
        .navigationViewStyle(StackNavigationViewStyle())
    }

    /// 主页背景：铺满 + 模糊 + 上下深色渐变，保证标题和搜索框始终看得清
    @ViewBuilder
    private var homeLayer: some View {
        if let img = home.image {
            GeometryReader { geo in
                Image(uiImage: img)
                    .resizable()
                    .scaledToFill()
                    .frame(width: geo.size.width * 1.14, height: geo.size.height * 1.14)
                    .blur(radius: CGFloat(home.blur))
                    .frame(width: geo.size.width, height: geo.size.height)
                    .clipped()
                    .overlay(
                        LinearGradient(
                            gradient: Gradient(colors: [
                                m.surface.opacity(min(0.94, home.scrim + 0.44)),
                                m.surface.opacity(home.scrim),
                                m.surface.opacity(min(0.96, home.scrim + 0.36)),
                            ]),
                            startPoint: .top, endPoint: .bottom)
                    )
            }
            .ignoresSafeArea()
            .allowsHitTesting(false)
            .transition(.opacity)
        }
    }

    private var rowBackground: some View {
        RoundedRectangle(cornerRadius: M3Shape.large, style: .continuous)
            .fill(m.surfaceLow.opacity(home.enabled ? 0.88 : 1))
    }

    private var header: some View {
        VStack(spacing: 12) {
            HStack(alignment: .center) {
                VStack(alignment: .leading, spacing: 3) {
                    Text("消息")
                        .font(.system(size: 32, weight: .bold))
                        .foregroundColor(m.onSurface)
                    HStack(spacing: 6) {
                        ZStack {
                            if Live.shared.connected {
                                Circle()
                                    .stroke(m.success.opacity(0.45), lineWidth: 1)
                                    .frame(width: 6, height: 6)
                                    .scaleEffect(livePulse ? 2.4 : 1)
                                    .opacity(livePulse ? 0 : 1)
                                    .animation(.easeOut(duration: 1.4).repeatForever(autoreverses: false),
                                               value: livePulse)
                            }
                            Circle()
                                .fill(Live.shared.connected ? m.success : m.outline)
                                .frame(width: 6, height: 6)
                        }
                        .frame(width: 12, height: 6)
                        Text(Live.shared.connected ? "实时同步中" : "连接中…")
                            .font(.system(size: 11.5))
                            .foregroundColor(m.onSurfaceVariant)
                    }
                }
                Spacer()
                Menu {
                    Button { showGroup = true } label: { Label("发起群聊", systemImage: "person.3") }
                    Button { showJoin = true } label: { Label("加入群聊", systemImage: "arrow.down.right.circle") }
                    Button { showSearchUser = true } label: { Label("加好友", systemImage: "person.badge.plus") }
                    Button {
                        Task { await store.refreshAll() }
                    } label: { Label("刷新", systemImage: "arrow.clockwise") }
                } label: {
                    ZStack {
                        Circle().fill(m.primaryContainer).frame(width: 44, height: 44)
                        Image(systemName: "plus")
                            .font(.system(size: 17, weight: .semibold))
                            .foregroundColor(m.onPrimaryContainer)
                    }
                }
            }

            HStack(spacing: 9) {
                Image(systemName: "magnifyingglass")
                    .font(.system(size: 14))
                    .foregroundColor(m.onSurfaceVariant)
                TextField("搜索会话", text: $query)
                    .font(.system(size: 14.5))
                if !query.isEmpty {
                    Button { query = "" } label: {
                        Image(systemName: "xmark.circle.fill")
                            .foregroundColor(m.onSurfaceVariant)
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
        .onAppear { livePulse = true }
    }

    private func row(_ dialog: Dialog) -> some View {
        HStack(spacing: 13) {
            Avatar(title: dialog.initials, tint: dialog.tint, size: 50, url: dialog.avatar)

            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 6) {
                    Text(dialog.displayTitle)
                        .font(.system(size: 15.5, weight: .semibold))
                        .foregroundColor(m.onSurface)
                        .lineLimit(1)
                    if dialog.pinned {
                        Image(systemName: "pin.fill")
                            .font(.system(size: 9))
                            .foregroundColor(m.onSurfaceVariant)
                    }
                    if dialog.isMuted {
                        Image(systemName: "bell.slash.fill")
                            .font(.system(size: 9))
                            .foregroundColor(m.onSurfaceVariant)
                    }
                    Spacer(minLength: 4)
                    Text(Fmt.short(dialog.activity))
                        .font(.system(size: 10.5))
                        .foregroundColor(m.onSurfaceVariant)
                }
                HStack(spacing: 6) {
                    Text(dialog.preview.isEmpty ? "暂无消息" : dialog.preview)
                        .font(.system(size: 13))
                        .foregroundColor(m.onSurfaceVariant)
                        .lineLimit(1)
                    Spacer(minLength: 4)
                    if dialog.mentions > 0 {
                        Text("@\(dialog.mentions)")
                            .font(.system(size: 10.5, weight: .semibold))
                            .foregroundColor(m.onTertiaryContainer)
                            .padding(.horizontal, 5)
                            .padding(.vertical, 1)
                            .background(m.tertiaryContainer)
                            .clipShape(Capsule())
                    }
                    if dialog.unread > 0 {
                        Badge(count: dialog.unread)
                            .transition(.scale(scale: 0.3).combined(with: .opacity))
                    }
                }
            }
        }
        .animation(.spring(response: 0.34, dampingFraction: 0.62), value: dialog.unread)
        .padding(.horizontal, 13)
        .padding(.vertical, 11)
        .background(rowBackground)
    }
}

// MARK: - 加入群聊

struct JoinGroupView: View {
    @EnvironmentObject private var store: Store
    @Environment(\.presentationMode) private var presentation
    @Environment(\.m3) private var m

    @State private var text = ""
    @State private var busy = false

    var body: some View {
        NavigationView {
            VStack(spacing: 14) {
                Text("输入群号（chat_id）。群成员也能在群资料里看到群号。")
                    .font(.system(size: 12.5))
                    .foregroundColor(m.onSurfaceVariant)
                    .frame(maxWidth: .infinity, alignment: .leading)
                M3Field(label: "群号", text: $text, placeholder: "例如 10086", keyboard: .numberPad, icon: "number")
                M3Button(title: busy ? "加入中…" : "加入群聊", icon: "arrow.right", fullWidth: true, enabled: !busy && Int(text) != nil) {
                    join()
                }
                Spacer()
            }
            .padding(20)
            .background(m.surface.ignoresSafeArea())
            .navigationBarTitle("加入群聊", displayMode: .inline)
            .navigationBarItems(leading: Button("关闭") { presentation.wrappedValue.dismiss() })
        }
    }

    private func join() {
        guard let id = Int(text.trimmingCharacters(in: .whitespaces)) else { return }
        busy = true
        Task {
            do {
                let result = try await Api.joinGroup(chatID: id)
                await MainActor.run {
                    busy = false
                    switch result {
                    case .joined:
                        store.show("已加入")
                    case .already:
                        store.show("你已经在这个群里了")
                    case .pending(let reason):
                        store.show(reason.isEmpty ? "申请已提交，等待群主审核" : "申请已提交：\(reason)")
                    }
                    presentation.wrappedValue.dismiss()
                    Task { await store.loadDialogs() }
                }
            } catch {
                await MainActor.run { busy = false; store.show(error.localizedDescription) }
            }
        }
    }
}
