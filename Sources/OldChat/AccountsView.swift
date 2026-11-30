import SwiftUI

/// 账号列表：切换 / 添加 / 删除。
/// 密码都在 Keychain 里，切换时直接用保存的密码重新登录。
struct AccountsView: View {
    @EnvironmentObject private var store: Store
    @Environment(\.presentationMode) private var presentation
    @Environment(\.m3) private var m

    @State private var accounts: [Account] = []
    @State private var pendingDelete: Account?

    var body: some View {
        NavigationView {
            ScrollView {
                VStack(spacing: 10) {
                    ForEach(accounts) { account in
                        row(account)
                    }

                    M3Button(title: "添加账号", icon: "person.badge.plus",
                             kind: .outlined, fullWidth: true) {
                        store.prepareAddAccount()
                        presentation.wrappedValue.dismiss()
                    }
                    .padding(.top, 8)

                    Text("账号密码保存在本机 Keychain，切换时自动重新登录。")
                        .font(.system(size: 11.5))
                        .foregroundColor(m.onSurfaceVariant)
                        .multilineTextAlignment(.center)
                        .padding(.top, 2)
                }
                .padding(16)
            }
            .background(m.surface.ignoresSafeArea())
            .navigationBarTitle("账号", displayMode: .inline)
            .navigationBarItems(trailing: Button("完成") { presentation.wrappedValue.dismiss() })
            .onAppear { accounts = AccountBook.all }
            .alert(item: $pendingDelete) { account in
                Alert(title: Text("删除「\(account.display)」？"),
                      message: Text("只从这台设备移除，不影响账号本身。"),
                      primaryButton: .destructive(Text("删除")) {
                          store.removeAccount(account)
                          accounts = AccountBook.all
                      },
                      secondaryButton: .cancel(Text("取消")))
            }
        }
    }

    private func row(_ account: Account) -> some View {
        let active = account.uid == Prefs.uid
        return Button {
            if !active { store.switchAccount(account) }
            presentation.wrappedValue.dismiss()
        } label: {
            HStack(spacing: 12) {
                Avatar(title: account.display, tint: Palette.forID(account.uid),
                       size: 44, url: account.avatar)

                VStack(alignment: .leading, spacing: 3) {
                    Text(account.display)
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundColor(m.onSurface)
                        .lineLimit(1)
                    Text("@\(account.username)")
                        .font(.system(size: 12))
                        .foregroundColor(m.onSurfaceVariant)
                        .lineLimit(1)
                }

                Spacer(minLength: 8)

                if active {
                    Text("当前")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundColor(m.onPrimary)
                        .padding(.horizontal, 9)
                        .padding(.vertical, 4)
                        .background(m.primary)
                        .clipShape(Capsule())
                }
            }
            .padding(12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(active ? m.primaryContainer.opacity(0.55) : m.surfaceContainer)
            .clipShape(RoundedRectangle(cornerRadius: M3Shape.large, style: .continuous))
        }
        .buttonStyle(PressStyle())
        .contextMenu {
            if !active {
                Button {
                    pendingDelete = account
                } label: {
                    Label("删除账号", systemImage: "trash")
                }
            }
        }
    }
}
