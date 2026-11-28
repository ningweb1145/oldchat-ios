import SwiftUI

struct MeView: View {
    @EnvironmentObject private var store: Store
    @Environment(\.colorScheme) private var scheme

    @State private var showSettings = false
    @State private var confirmLogout = false
    @State private var checkingIn = false
    @State private var coins = Prefs.coins

    var body: some View {
        NavigationView {
            ZStack {
                Theme.bg(scheme).ignoresSafeArea()

                ScrollView {
                    VStack(spacing: 16) {
                        profileCard

                        VStack(spacing: 0) {
                            item(icon: "calendar.badge.plus",
                                 title: "每日签到",
                                 detail: coins > 0 ? "\(coins) 旧币" : "领旧币") {
                                checkin()
                            }
                            divider
                            item(icon: "gearshape", title: "设置", detail: "") {
                                showSettings = true
                            }
                            divider
                            item(icon: "server.rack", title: "服务器", detail: Prefs.addressSummary) {
                                showSettings = true
                            }
                            divider
                            item(icon: "info.circle", title: "关于旧聊", detail: "1.0.28") {
                                showSettings = true
                            }
                        }
                        .cardStyle(scheme)

                        Button {
                            confirmLogout = true
                        } label: {
                            Text("退出登录")
                                .font(.system(size: 15, weight: .medium))
                                .foregroundColor(.red)
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 13)
                                .cardStyle(scheme)
                        }
                        .buttonStyle(PressStyle())

                        Text("未签名测试版 · 协议与 Android 端一致")
                            .font(.system(size: 11))
                            .foregroundColor(Theme.sub(scheme).opacity(0.8))
                            .padding(.top, 6)
                    }
                    .padding(.horizontal, 14)
                    .padding(.top, 10)
                }
            }
            .navigationBarTitle("我", displayMode: .large)
            .navigationBarItems(trailing: Button {
                Task { await store.refreshAll() }
            } label: {
                Image(systemName: "arrow.clockwise")
            })
            .sheet(isPresented: $showSettings) {
                SettingsView().environmentObject(store)
            }
            .alert(isPresented: $confirmLogout) {
                Alert(title: Text("退出登录？"),
                      message: Text("本机保存的登录状态会被清除。"),
                      primaryButton: .destructive(Text("退出")) { store.logout() },
                      secondaryButton: .cancel(Text("取消")))
            }
        }
        .navigationViewStyle(StackNavigationViewStyle())
    }

    private var profileCard: some View {
        VStack(spacing: 12) {
            Avatar(title: store.me.initials, tint: store.me.tint, size: 74)

            VStack(spacing: 4) {
                Text(store.me.display)
                    .font(.system(size: 19, weight: .semibold))
                    .foregroundColor(Theme.text(scheme))
                Text("@\(store.me.username)  ·  UID \(store.me.uid)")
                    .font(.system(size: 12))
                    .foregroundColor(Theme.sub(scheme))
                if !store.me.signature.isEmpty {
                    Text(store.me.signature)
                        .font(.system(size: 12.5))
                        .foregroundColor(Theme.sub(scheme))
                        .multilineTextAlignment(.center)
                        .padding(.top, 2)
                }
            }

            HStack(spacing: 26) {
                stat("\(store.dialogs.count)", "会话")
                stat("\(store.friends.count)", "好友")
                stat("\(store.dialogs.reduce(0) { $0 + $1.unread })", "未读")
            }
            .padding(.top, 4)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 22)
        .cardStyle(scheme)
    }

    private func stat(_ value: String, _ label: String) -> some View {
        VStack(spacing: 2) {
            Text(value)
                .font(.system(size: 17, weight: .semibold))
                .foregroundColor(Theme.text(scheme))
            Text(label)
                .font(.system(size: 11))
                .foregroundColor(Theme.sub(scheme))
        }
    }

    private func checkin() {
        guard !checkingIn else { return }
        checkingIn = true
        Task {
            do {
                let r = try await Api.checkin()
                await MainActor.run {
                    checkingIn = false
                    coins = Prefs.coins
                    store.show(r.text)
                }
            } catch {
                await MainActor.run {
                    checkingIn = false
                    store.show(error.localizedDescription)
                }
            }
        }
    }

    private var divider: some View {
        Rectangle().fill(Theme.line(scheme)).frame(height: 1).padding(.leading, 46)
    }

    private func item(icon: String, title: String, detail: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 12) {
                Image(systemName: icon)
                    .font(.system(size: 14))
                    .foregroundColor(Theme.sub(scheme))
                    .frame(width: 22)
                Text(title)
                    .font(.system(size: 15))
                    .foregroundColor(Theme.text(scheme))
                Spacer()
                if !detail.isEmpty {
                    Text(detail)
                        .font(.system(size: 12))
                        .foregroundColor(Theme.sub(scheme))
                        .lineLimit(1)
                }
                Image(systemName: "chevron.right")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundColor(Theme.sub(scheme).opacity(0.6))
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 13)
            .contentShape(Rectangle())
        }
        .buttonStyle(PressStyle())
    }
}
