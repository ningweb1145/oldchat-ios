import SwiftUI
import UIKit

/// SwiftUI 把导航栏藏起来后，系统的侧滑返回（interactivePopGestureRecognizer）会被
/// 默认 delegate 拦掉。这里塞一个零尺寸的 UIViewController，在出现时把 delegate
/// 换成自己：只要栈里还有上一页就允许侧滑。
struct SwipeBackEnabler: UIViewControllerRepresentable {
    func makeUIViewController(context: Context) -> Controller { Controller() }
    func updateUIViewController(_ uiViewController: Controller, context: Context) {}

    final class Controller: UIViewController, UIGestureRecognizerDelegate {
        override func viewDidAppear(_ animated: Bool) {
            super.viewDidAppear(animated)
            install(on: navigationController)
        }

        override func didMove(toParent parent: UIViewController?) {
            super.didMove(toParent: parent)
            install(on: parent?.navigationController ?? navigationController)
        }

        private func install(on nav: UINavigationController?) {
            guard let nav, let gesture = nav.interactivePopGestureRecognizer else { return }
            gesture.delegate = self
            gesture.isEnabled = true
        }

        func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool {
            (navigationController?.viewControllers.count ?? 0) > 1
        }

        func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer,
                               shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer) -> Bool {
            true
        }

        func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer,
                               shouldBeRequiredToFailBy other: UIGestureRecognizer) -> Bool {
            false
        }
    }
}

extension View {
    /// 挂在每个 NavigationView 的根视图上，恢复原生侧滑返回
    func nativeSwipeBack() -> some View {
        self.background(
            SwipeBackEnabler()
                .frame(width: 0, height: 0)
                .allowsHitTesting(false)
        )
    }
}
