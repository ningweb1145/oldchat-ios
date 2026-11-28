import SwiftUI

struct SettingsView: View {
    @EnvironmentObject private var store: Store
    @Environment(\.presentationMode) private var presentation
    @Environment(\.m3) private var m

    @State private var showServer = false
    @State private var showDiagnose = false
    @State private var confirmClear = false
    @State private var confirmLogout = false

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
                        row("用户名", Prefs.username.isEmpty ? "—" : Prefs.username)
                        divider
                        row("UID", "\(Prefs.uid)")
                        divider
                        row("旧币", "\(Prefs.coins)")
                        divider
                        row("信誉分", "\(Prefs.reputation)")
                        divider
                        row("事件游标", "\(Prefs.pts)")
                    }

                    group("数据") {
                        M3Row(icon: "trash", title: "清除本地聊天缓存", iconTint: m.error) { confirmClear = true }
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
            .navigationBarTitle("设置", displayMode: .inline)
            .navigationBarItems(trailing: Button("完成") { presentation.wrappedValue.dismiss() })
            .sheet(isPresented: $showServer) { ServerView().environmentObject(store) }
            .sheet(isPresented: $showDiagnose) { DiagnoseView() }
            .alert(isPresented: $confirmClear) {
                Alert(title: Text("清除本地聊天缓存？"),
                      message: Text("只删本机副本，服务端不受影响。"),
                      primaryButton: .destructive(Text("清除")) {
                          store.messages = [:]
                          MediaLinkCache.shared.clear()
                          store.show("已清除")
                      },
                      secondaryButton: .cancel(Text("取消")))
            }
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
