import SwiftUI

struct RootView: View {
    @EnvironmentObject private var store: Store
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        ZStack(alignment: .top) {
            Theme.bg(scheme).ignoresSafeArea()

            if store.loggedIn {
                MainTabs()
            } else {
                LoginView()
            }

            if let toast = store.toast {
                ToastView(text: toast)
                    .padding(.top, 8)
                    .transition(.move(edge: .top).combined(with: .opacity))
                    .zIndex(9)
            }
        }
        .animation(.easeOut(duration: 0.2), value: store.toast)
        .onAppear { store.start() }
    }
}

struct MainTabs: View {
    @EnvironmentObject private var store: Store

    var body: some View {
        TabView {
            ChatsView()
                .tabItem { Label("消息", systemImage: "bubble.left.and.bubble.right") }

            ContactsView()
                .tabItem { Label("通讯录", systemImage: "person.2") }

            MeView()
                .tabItem { Label("我", systemImage: "person.crop.circle") }
        }
    }
}
