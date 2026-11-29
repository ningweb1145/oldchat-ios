import SwiftUI

struct RootView: View {
    @EnvironmentObject private var store: Store
    @ObservedObject private var theme = ThemeStore.shared
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        let m = M3.palette(seed: theme.seed, dark: theme.isDark(scheme))

        ZStack(alignment: .top) {
            m.surface.ignoresSafeArea()

            if store.loggedIn {
                MainShell()
            } else {
                AuthView()
            }

            if let toast = store.toast {
                ToastView(text: toast)
                    .padding(.top, 6)
                    .transition(.asymmetric(insertion: .move(edge: .top).combined(with: .opacity),
                                            removal: .opacity.combined(with: .scale(scale: 0.96))))
                    .zIndex(9)
            }
        }
        .environment(\.m3, m)
        .preferredColorScheme(theme.preferredScheme)
        .animation(.spring(response: 0.38, dampingFraction: 0.82), value: store.toast)
        .onAppear { store.start() }
    }
}

struct MainShell: View {
    @EnvironmentObject private var store: Store
    @State private var tab = 0

    private let items = [
        M3TabItem(icon: "bubble.left", activeIcon: "bubble.left.fill", title: "消息"),
        M3TabItem(icon: "person.2", activeIcon: "person.2.fill", title: "通讯录"),
        M3TabItem(icon: "circle.grid.2x2", activeIcon: "circle.grid.2x2.fill", title: "发现"),
        M3TabItem(icon: "person.crop.circle", activeIcon: "person.crop.circle.fill", title: "我"),
    ]

    var body: some View {
        ZStack(alignment: .bottom) {
            Group {
                switch tab {
                case 0: ChatsView()
                case 1: ContactsView()
                case 2: DiscoverView()
                default: MeView()
                }
            }
            .softSwap("tab-\(tab)")
            .frame(maxWidth: .infinity, maxHeight: .infinity)

            if store.activeChatID == nil {
                M3NavBar(items: items, selection: $tab, badge: store.unreadTotal)
                    .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
        .animation(.spring(response: 0.32, dampingFraction: 0.86), value: store.activeChatID)
        .animation(.easeInOut(duration: 0.2), value: tab)
        .ignoresSafeArea(.keyboard, edges: .bottom)
    }
}
