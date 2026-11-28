import SwiftUI

struct ContactsView: View {
    @EnvironmentObject private var store: Store
    @Environment(\.colorScheme) private var scheme

    @State private var query = ""
    @State private var target: Int?
    @State private var targetTitle = ""
    @State private var targetGroup = false
    @State private var showSettings = false

    private var filtered: [Friend] {
        let list = store.friends.sorted { $0.display.localizedCompare($1.display) == .orderedAscending }
        guard !query.isEmpty else { return list }
        return list.filter {
            $0.display.lowercased().contains(query.lowercased()) || $0.username.lowercased().contains(query.lowercased())
        }
    }

    var body: some View {
        NavigationView {
            ZStack {
                Theme.bg(scheme).ignoresSafeArea()

                ScrollView {
                    LazyVStack(spacing: 8) {
                        searchBar

                        if filtered.isEmpty {
                            EmptyHint(icon: "person.2", text: store.friends.isEmpty ? "还没有好友\n在 Android 端加过的好友会同步过来" : "没有匹配的联系人")
                        } else {
                            ForEach(filtered) { friend in
                                Button {
                                    open(friend)
                                } label: {
                                    row(friend)
                                }
                                .buttonStyle(PressStyle())
                            }
                        }
                    }
                    .padding(.horizontal, 14)
                    .padding(.top, 6)
                    .padding(.bottom, 24)
                }
                .refreshableCompat { await store.loadFriends() }

                NavigationLink(destination: ChatView(chatID: target ?? 0, title: targetTitle, isGroup: targetGroup),
                               isActive: Binding(get: { target != nil }, set: { if !$0 { target = nil } })) {
                    EmptyView()
                }
                .hidden()
            }
            .navigationBarTitle("通讯录", displayMode: .large)
            .navigationBarItems(trailing: HStack(spacing: 16) {
                Button {
                    Task { await store.loadFriends() }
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

    private var searchBar: some View {
        HStack(spacing: 8) {
            Image(systemName: "magnifyingglass")
                .font(.system(size: 13))
                .foregroundColor(Theme.sub(scheme))
            TextField("搜索联系人", text: $query)
                .font(.system(size: 14))
                .autocapitalization(.none)
                .disableAutocorrection(true)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 9)
        .background(Theme.surface2(scheme))
        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
    }

    private func row(_ friend: Friend) -> some View {
        HStack(spacing: 12) {
            Avatar(title: friend.initials, tint: friend.tint, size: 44, online: friend.online)
            VStack(alignment: .leading, spacing: 3) {
                Text(friend.display)
                    .font(.system(size: 15, weight: .medium))
                    .foregroundColor(Theme.text(scheme))
                Text(friend.online ? "在线" : "@\(friend.username)")
                    .font(.system(size: 11.5))
                    .foregroundColor(friend.online ? Color.green.opacity(0.8) : Theme.sub(scheme))
            }
            Spacer()
            Image(systemName: "bubble.left")
                .font(.system(size: 13))
                .foregroundColor(Theme.sub(scheme))
        }
        .padding(.horizontal, 13)
        .padding(.vertical, 10)
        .cardStyle(scheme)
    }

    private func open(_ friend: Friend) {
        store.openDirect(peer: friend.uid) { chatID in
            targetTitle = friend.display
            targetGroup = false
            target = chatID
        }
    }
}
