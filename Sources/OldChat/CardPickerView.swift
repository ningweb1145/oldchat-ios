import SwiftUI

/// 从好友/群聊里挑一个，作为名片发到当前会话。
/// 只读本地已缓存的资料，不做网络请求，翻列表不会打服务器。
struct CardPickerView: View {
    @EnvironmentObject private var store: Store
    @Environment(\.presentationMode) private var presentation
    @Environment(\.m3) private var m

    var onPick: (CardInfo) -> Void

    @State private var query = ""

    private var keyword: String {
        query.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
    }

    private var groups: [Dialog] {
        store.dialogs
            .filter { $0.isGroup }
            .filter { keyword.isEmpty || $0.displayTitle.lowercased().contains(keyword) }
            .sorted { $0.displayTitle < $1.displayTitle }
    }

    private var friends: [Friend] {
        store.friends
            .filter {
                keyword.isEmpty
                    || $0.display.lowercased().contains(keyword)
                    || $0.username.lowercased().contains(keyword)
            }
            .sorted { $0.display < $1.display }
    }

    var body: some View {
        NavigationView {
            VStack(spacing: 0) {
                searchBar

                ScrollView {
                    VStack(spacing: 12) {
                        if groups.isEmpty && friends.isEmpty {
                            emptyState
                        } else {
                            if !groups.isEmpty {
                                section(title: "群聊", count: groups.count) {
                                    ForEach(Array(groups.enumerated()), id: \.element.id) { idx, dialog in
                                        if idx > 0 { divider }
                                        groupRow(dialog)
                                    }
                                }
                            }
                            if !friends.isEmpty {
                                section(title: "好友", count: friends.count) {
                                    ForEach(Array(friends.enumerated()), id: \.element.uid) { idx, friend in
                                        if idx > 0 { divider }
                                        friendRow(friend)
                                    }
                                }
                            }
                        }
                    }
                    .padding(16)
                    .padding(.bottom, 24)
                }
            }
            .background(m.surface.ignoresSafeArea())
            .navigationBarTitle("发送名片", displayMode: .inline)
            .navigationBarItems(leading: Button("取消") { presentation.wrappedValue.dismiss() })
        }
        .onAppear {
            if store.friends.isEmpty { Task { await store.loadFriends() } }
        }
    }

    private var searchBar: some View {
        HStack(spacing: 8) {
            Image(systemName: "magnifyingglass")
                .font(.system(size: 13, weight: .semibold))
                .foregroundColor(m.onSurfaceVariant)
            TextField("搜索好友或群聊", text: $query)
                .font(.system(size: 14))
                .autocapitalization(.none)
                .disableAutocorrection(true)
        }
        .padding(.horizontal, 14)
        .frame(height: 40)
        .background(m.surfaceHigh)
        .clipShape(Capsule())
        .padding(.horizontal, 16)
        .padding(.top, 8)
        .padding(.bottom, 12)
    }

    private var emptyState: some View {
        VStack(spacing: 8) {
            Image(systemName: "person.crop.square")
                .font(.system(size: 34, weight: .light))
                .foregroundColor(m.onSurfaceVariant.opacity(0.6))
            Text(keyword.isEmpty ? "还没有好友或群聊" : "没找到匹配的名片")
                .font(.system(size: 13))
                .foregroundColor(m.onSurfaceVariant)
        }
        .frame(maxWidth: .infinity)
        .padding(.top, 80)
    }

    private func section<Content: View>(title: String, count: Int,
                                        @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                Text(title)
                    .font(.system(size: 12.5, weight: .semibold))
                    .foregroundColor(m.onSurfaceVariant)
                Text("\(count)")
                    .font(.system(size: 11, weight: .medium))
                    .foregroundColor(m.onSurfaceVariant.opacity(0.7))
                Spacer()
            }
            .padding(.leading, 4)

            VStack(spacing: 0) { content() }
                .m3Card(m)
        }
    }

    private var divider: some View {
        Rectangle()
            .fill(m.outlineVariant.opacity(0.5))
            .frame(height: 1)
            .padding(.leading, 64)
    }

    private func groupRow(_ dialog: Dialog) -> some View {
        Button {
            pick(CardInfo(kind: "group",
                          id: dialog.chatID,
                          ncuid: "",
                          name: dialog.displayTitle,
                          avatar: dialog.avatar,
                          title: "",
                          subtitle: dialog.memberCount > 0 ? "\(dialog.memberCount) 人" : "群聊",
                          memberCount: dialog.memberCount))
        } label: {
            row(title: dialog.displayTitle,
                subtitle: dialog.memberCount > 0 ? "\(dialog.memberCount) 名成员" : "群聊",
                avatar: dialog.avatar,
                tint: dialog.tint,
                symbol: "person.3.fill")
        }
        .buttonStyle(PressStyle())
    }

    private func friendRow(_ friend: Friend) -> some View {
        Button {
            pick(CardInfo(kind: "user",
                          id: friend.uid,
                          ncuid: "",
                          name: friend.display,
                          avatar: friend.avatar,
                          title: "",
                          subtitle: friend.username,
                          memberCount: 0))
        } label: {
            row(title: friend.display,
                subtitle: friend.username.isEmpty ? "用户\(friend.uid)" : "@\(friend.username)",
                avatar: friend.avatar,
                tint: friend.tint,
                symbol: "person.fill")
        }
        .buttonStyle(PressStyle())
    }

    private func row(title: String, subtitle: String, avatar: String,
                     tint: Color, symbol: String) -> some View {
        HStack(spacing: 12) {
            if avatar.isEmpty {
                ZStack {
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .fill(tint.opacity(0.16))
                        .frame(width: 40, height: 40)
                    Image(systemName: symbol)
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundColor(tint)
                }
            } else {
                Avatar(title: title, tint: tint, size: 40, url: avatar)
            }
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.system(size: 14.5, weight: .medium))
                    .foregroundColor(m.onSurface)
                    .lineLimit(1)
                Text(subtitle)
                    .font(.system(size: 11.5))
                    .foregroundColor(m.onSurfaceVariant)
                    .lineLimit(1)
            }
            Spacer(minLength: 0)
            Image(systemName: "paperplane")
                .font(.system(size: 13, weight: .semibold))
                .foregroundColor(m.primary.opacity(0.75))
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .contentShape(Rectangle())
    }

    private func pick(_ card: CardInfo) {
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
        onPick(card)
        presentation.wrappedValue.dismiss()
    }
}
