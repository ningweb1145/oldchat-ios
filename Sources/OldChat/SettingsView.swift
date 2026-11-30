import SwiftUI

struct SettingsView: View {
    @EnvironmentObject private var store: Store
    @Environment(\.presentationMode) private var presentation
    @Environment(\.m3) private var m

    @State private var showServer = false
    @State private var showDiagnose = false
    @State private var confirmLogout = false
    @State private var showAccounts = false

    /// 缓存分区与体量，进页面异步统计一次
    @State private var slices: [CacheSlice] = []
    @State private var counting = true
    @State private var clearing = false
    @State private var showClearSheet = false

    private var version: String {
        let v = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "2.0.0"
        let b = Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? "1"
        return "\(v) (\(b))"
    }

    var body: some View {
        NavigationView {
            ScrollView {
                VStack(spacing: 14) {
                    group("连接") {
                        M3Row(icon: "server.rack", title: "服务器", detail: Prefs.addressSummary) { showServer = true }
                        divider
                        M3Row(icon: "bolt.horizontal.circle", title: "实时通道",
                              detail: Live.shared.connected ? "已连接" : "未连接", iconTint: m.tertiary) {}
                        divider
                        M3Row(icon: "timer", title: "轮询间隔", detail: "3 秒", iconTint: m.secondary) {}
                        divider
                        M3Row(icon: "lock.shield", title: "加密", detail: "Noise NK · ChaCha20") {}
                        divider
                        M3Row(icon: "stethoscope", title: "接口自检", detail: "六步定位") { showDiagnose = true }
                    }

                    if let a = store.announcement {
                        VStack(alignment: .leading, spacing: 6) {
                            Label(a.title, systemImage: "megaphone.fill")
                                .font(.system(size: 13, weight: .semibold))
                                .foregroundColor(m.primary)
                            Text(a.body)
                                .font(.system(size: 12.5))
                                .foregroundColor(m.onSurface)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(14)
                        .background(m.primaryContainer)
                        .clipShape(RoundedRectangle(cornerRadius: M3Shape.large, style: .continuous))
                    }

                    group("账号") {
                        accountRow
                        divider
                        row("用户名", Prefs.username.isEmpty ? "—" : Prefs.username)
                        divider
                        row("UID", "\(Prefs.uid)")
                        divider
                        row("旧币", "\(Prefs.coins)")
                        divider
                        row("信誉分", "\(Prefs.reputation)")
                        divider
                        row("事件游标", "\(Prefs.pts)")
                        divider
                        M3Row(icon: "arrow.left.arrow.right",
                              title: "切换账号",
                              detail: AccountBook.count > 1 ? "\(AccountBook.count) 个已保存" : "只有一个",
                              iconTint: m.secondary) { showAccounts = true }
                        divider
                        M3Row(icon: "person.badge.plus",
                              title: "添加账号",
                              detail: "登录另一个账号",
                              iconTint: m.secondary) {
                            store.prepareAddAccount()
                            presentation.wrappedValue.dismiss()
                        }
                    }

                    group("存储与缓存") {
                        if slices.isEmpty {
                            HStack(spacing: 10) {
                                ProgressView().scaleEffect(0.7)
                                Text(counting ? "正在统计缓存…" : "暂无缓存")
                                    .font(.system(size: 13))
                                    .foregroundColor(m.onSurfaceVariant)
                                Spacer()
                            }
                            .padding(.horizontal, 16)
                            .padding(.vertical, 14)
                        } else {
                            ForEach(slices) { slice in
                                M3Row(icon: slice.kind.icon,
                                      title: slice.kind.title,
                                      subtitle: slice.kind.hint,
                                      detail: ByteText.of(slice.bytes),
                                      iconTint: m.secondary)
                                divider
                            }
                            HStack {
                                Text("合计")
                                    .font(.system(size: 14, weight: .medium))
                                    .foregroundColor(m.onSurface)
                                Spacer()
                                Text(ByteText.of(totalBytes))
                                    .font(.system(size: 13, weight: .semibold))
                                    .foregroundColor(m.onSurfaceVariant)
                            }
                            .padding(.horizontal, 16)
                            .padding(.vertical, 12)
                            .animation(.easeOut(duration: 0.25), value: totalBytes)
                            divider
                        }

                        M3Row(icon: clearing ? "arrow.triangle.2.circlepath" : "trash",
                              title: clearing ? "正在清理…" : "清理缓存",
                              subtitle: "只删本机副本，服务端不受影响",
                              detail: clearing ? "" : ByteText.of(totalBytes),
                              iconTint: m.error) {
                            guard !clearing else { return }
                            showClearSheet = true
                        }
                    }

                    group("关于") {
                        row("版本", version)
                        divider
                        row("客户端", "柠跃")
                        divider
                        row("最低系统", "iOS 14.0")
                        divider
                        row("界面", "Material 3 Expressive")
                    }

                    M3Button(title: "退出登录", icon: "rectangle.portrait.and.arrow.right",
                             kind: .outlined, fullWidth: true) { confirmLogout = true }
                        .padding(.top, 2)

                    HStack(spacing: 0) {
                        Text("柠跃")
                            .fontWeight(.semibold)
                            .foregroundColor(Color(hex: "#2F6BFF"))
                        Text(" · 旧聊 Next 原生 iOS 客户端")
                            .foregroundColor(m.onSurfaceVariant)
                    }
                    .font(.system(size: 10.5))
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 10)
                }
                .padding(16)
                .padding(.bottom, 20)
            }
            .background(m.surface.ignoresSafeArea())
            .onAppear { if slices.isEmpty { refreshCache() } }
            .navigationBarTitle("设置", displayMode: .inline)
            .navigationBarItems(trailing: Button("完成") { presentation.wrappedValue.dismiss() })
            .sheet(isPresented: $showServer) { ServerView().environmentObject(store) }
            .sheet(isPresented: $showDiagnose) { DiagnoseView() }
            .sheet(isPresented: $showAccounts) { AccountsView().environmentObject(store) }
            .overlay(clearPanel)
            .alert(isPresented: $confirmLogout) {
                Alert(title: Text("退出登录？"),
                      primaryButton: .destructive(Text("退出")) {
                          store.logout()
                          presentation.wrappedValue.dismiss()
                      },
                      secondaryButton: .cancel(Text("取消")))
            }
        }
    }

    /// 账号组第一行：头像 + 昵称 + 用户名
    private var accountRow: some View {
        HStack(spacing: 12) {
            Avatar(title: store.me.display.isEmpty ? Prefs.username : store.me.display,
                   tint: Palette.forID(Prefs.uid), size: 44, url: store.me.avatar)
            VStack(alignment: .leading, spacing: 2) {
                Text(store.me.display.isEmpty ? Prefs.username : store.me.display)
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundColor(m.onSurface)
                Text("@\(Prefs.username) · \(AccountBook.count) 个账号")
                    .font(.system(size: 11.5))
                    .foregroundColor(m.onSurfaceVariant)
            }
            Spacer(minLength: 8)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
    }

    // MARK: 清理面板

    /// iOS 14 上同一个视图挂两个系统弹层只有最后一个生效，这里自己画一个，
    /// 顺便和 Material 3 的圆角、配色统一。
    @ViewBuilder
    private var clearPanel: some View {
        ZStack(alignment: .bottom) {
            if showClearSheet {
                Color.black.opacity(0.32)
                    .ignoresSafeArea()
                    .transition(.opacity)
                    .onTapGesture { dismissPanel() }

                VStack(spacing: 0) {
                    Capsule()
                        .fill(m.onSurfaceVariant.opacity(0.35))
                        .frame(width: 36, height: 4)
                        .padding(.top, 10)
                        .padding(.bottom, 14)

                    VStack(spacing: 3) {
                        Text("清理缓存")
                            .font(.system(size: 17, weight: .semibold))
                            .foregroundColor(m.onSurface)
                        Text("当前占用 \(ByteText.of(totalBytes))，只删本机副本，服务端不受影响")
                            .font(.system(size: 12))
                            .foregroundColor(m.onSurfaceVariant)
                            .multilineTextAlignment(.center)
                    }
                    .padding(.horizontal, 20)
                    .padding(.bottom, 14)

                    option(icon: "trash.fill",
                           title: "全部清理",
                           detail: "含聊天记录，清完会重新联网拉取",
                           destructive: true) {
                        dismissPanel()
                        clear([.messages, .media, .temp, .themes])
                    }

                    option(icon: "photo.on.rectangle",
                           title: "只清图片与临时文件",
                           detail: "保留聊天记录与主题包",
                           destructive: false) {
                        dismissPanel()
                        clear([.media, .temp])
                    }

                    option(icon: "paintpalette",
                           title: "只清主题包",
                           detail: "已下载的安装包，需要时可重新下载",
                           destructive: false) {
                        dismissPanel()
                        clear([.themes])
                    }

                    M3Button(title: "取消", kind: .text, fullWidth: true) { dismissPanel() }
                        .padding(.top, 6)
                        .padding(.bottom, 6)
                }
                .padding(.horizontal, 8)
                .background(
                    RoundedRectangle(cornerRadius: 24, style: .continuous)
                        .fill(m.surfaceHigh)
                        .shadow(color: Color.black.opacity(0.22), radius: 22, y: -6)
                )
                .padding(.horizontal, 10)
                .padding(.bottom, 10)
                .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
        .animation(.spring(response: 0.36, dampingFraction: 0.86), value: showClearSheet)
    }

    private func option(icon: String, title: String, detail: String,
                        destructive: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 13) {
                ZStack {
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .fill((destructive ? m.error : m.primary).opacity(0.14))
                        .frame(width: 40, height: 40)
                    Image(systemName: icon)
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundColor(destructive ? m.error : m.primary)
                }
                VStack(alignment: .leading, spacing: 2) {
                    Text(title)
                        .font(.system(size: 15, weight: .medium))
                        .foregroundColor(destructive ? m.error : m.onSurface)
                    Text(detail)
                        .font(.system(size: 11.5))
                        .foregroundColor(m.onSurfaceVariant)
                        .lineLimit(1)
                }
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 9)
            .contentShape(Rectangle())
        }
        .buttonStyle(PressStyle())
    }

    private func dismissPanel() {
        withAnimation(.easeOut(duration: 0.2)) { showClearSheet = false }
    }

    // MARK: 缓存

    private var totalBytes: Int64 {
        slices.reduce(0) { $0 + $1.bytes }
    }

    private func refreshCache() {
        Task {
            let list = await CacheCleaner.snapshot()
            await MainActor.run {
                withAnimation(.easeOut(duration: 0.25)) { slices = list }
                counting = false
            }
        }
    }

    private func clear(_ kinds: Set<CacheKind>) {
        guard !clearing else { return }
        clearing = true
        let wipeMessages = kinds.contains(.messages)
        Task {
            let freed = await CacheCleaner.clear(kinds)
            await MainActor.run {
                if wipeMessages {
                    // 内存里的会话也一起放掉，否则看着像没清干净
                    store.messages = [:]
                    // 正开着的会话立刻重拉一页，避免清完白屏
                    if let chatID = store.activeChatID { store.loadHistory(chatID: chatID) }
                }
                clearing = false
                withAnimation(.easeOut(duration: 0.25)) { slices = [] }
                counting = true
                store.show(freed > 0 ? "已释放 \(ByteText.of(freed))" : "缓存已经是空的")
            }
            let list = await CacheCleaner.snapshot()
            await MainActor.run {
                withAnimation(.easeOut(duration: 0.3)) { slices = list }
                counting = false
            }
        }
    }

    private func group<Content: View>(_ title: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title)
                .font(.system(size: 12.5, weight: .semibold))
                .foregroundColor(m.onSurfaceVariant)
                .padding(.leading, 4)
            VStack(spacing: 0) { content() }
                .m3Card(m)
        }
    }

    private func row(_ title: String, _ value: String) -> some View {
        HStack {
            Text(title).font(.system(size: 14)).foregroundColor(m.onSurface)
            Spacer()
            Text(value)
                .font(.system(size: 12.5))
                .foregroundColor(m.onSurfaceVariant)
                .lineLimit(1)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
    }

    private var divider: some View {
        Rectangle().fill(m.outlineVariant.opacity(0.55)).frame(height: 1).padding(.leading, 16)
    }
}
