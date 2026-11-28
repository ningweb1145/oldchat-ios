import SwiftUI

struct ChatsView: View {
    @EnvironmentObject private var store: Store
    @Environment(\.colorScheme) private var scheme

    @State private var query = ""
    @State private var showSettings = false

    private var filtered: [Dialog] {
        let list = store.dialogs.sorted {
            if $0.pinned != $1.pinned { return $0.pinned && !$1.pinned }
            return $0.activity > $1.activity
        }
        guard !query.isEmpty else { return list }
        return list.filter { $0.title.lowercased().contains(query.lowercased()) }
    }

    var body: some View {
        NavigationView {
            ZStack {
                Theme.bg(scheme).ignoresSafeArea()

                ScrollView {
                    LazyVStack(spacing: 8) {
                        if filtered.isEmpty {
                            EmptyHint(icon: "bubble.left.and.bubble.right",
                                      text: store.dialogs.isEmpty ? "还没有会话\n去通讯录找人聊两句" : "没有匹配的会话")
                        } else {
                            ForEach(filtered) { dialog in
                                NavigationLink(destination: ChatView(chatID: dialog.chatID, title: dialog.title, isGroup: dialog.isGroup)) {
                                    row(dialog)
                                }
                                .buttonStyle(PressStyle())
                            }
                        }
                    }
                    .padding(.horizontal, 14)
                    .padding(.top, 6)
                    .padding(.bottom, 24)
                }
                .refreshableCompat { await store.loadDialogs() }
            }
            .navigationBarTitle("消息", displayMode: .large)
            .navigationBarItems(trailing: HStack(spacing: 16) {
                Button {
                    Task { await store.refreshAll() }
                } label: {
                    Image(systemName: "arrow.clockwise")
                }
                Button {
                    showSettings = true
                } label: {
                    Image(systemName: "gearshape")
                }
            })
            .sheet(isPresented: $showSettings) {
                SettingsView().environmentObject(store)
            }
        }
        .navigationViewStyle(StackNavigationViewStyle())
    }

    private func row(_ dialog: Dialog) -> some View {
        HStack(spacing: 12) {
            Avatar(title: dialog.initials, tint: dialog.tint, size: 48)

            VStack(alignment: .leading, spacing: 5) {
                HStack(spacing: 6) {
                    Text(dialog.title)
                        .font(.system(size: 15.5, weight: .medium))
                        .foregroundColor(Theme.text(scheme))
                        .lineLimit(1)
                    if dialog.pinned {
                        Image(systemName: "pin.fill")
                            .font(.system(size: 9))
                            .foregroundColor(Theme.sub(scheme))
                    }
                    if dialog.isGroup && dialog.memberCount > 0 {
                        Text("\(dialog.memberCount)")
                            .font(.system(size: 10.5))
                            .foregroundColor(Theme.sub(scheme))
                    }
                    Spacer(minLength: 4)
                    Text(Fmt.short(dialog.activity))
                        .font(.system(size: 11))
                        .foregroundColor(Theme.sub(scheme))
                }
                HStack(spacing: 6) {
                    Text(dialog.preview.isEmpty ? "暂无消息" : dialog.preview)
                        .font(.system(size: 13))
                        .foregroundColor(Theme.sub(scheme))
                        .lineLimit(1)
                    Spacer(minLength: 4)
                    if dialog.mentions > 0 {
                        Text("[\(dialog.mentions)条@我]")
                            .font(.system(size: 11))
                            .foregroundColor(.orange)
                    }
                    Badge(count: dialog.unread)
                }
            }
        }
        .padding(.horizontal, 13)
        .padding(.vertical, 11)
        .cardStyle(scheme)
    }
}

/// iOS 14 没有 .refreshable，用 UIScrollView 的 refreshControl 兜一层
extension View {
    @ViewBuilder
    func refreshableCompat(action: @escaping () async -> Void) -> some View {
        if #available(iOS 15.0, *) {
            self.refreshable { await action() }
        } else {
            self
        }
    }
}
