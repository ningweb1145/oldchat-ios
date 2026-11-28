import SwiftUI
import UIKit

@main
struct OldChatApp: App {
    @StateObject private var store = Store.shared

    init() {
        Prefs.migrate()
        // 自绘界面，统一把系统 List 的背景清掉
        UITableView.appearance().backgroundColor = .clear
        UINavigationBar.appearance().largeTitleTextAttributes = [.font: UIFont.systemFont(ofSize: 30, weight: .bold)]
    }

    var body: some Scene {
        WindowGroup {
            RootView()
                .environmentObject(store)
                .accentColor(Theme.accent)
        }
    }
}
