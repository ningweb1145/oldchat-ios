import SwiftUI
import UIKit

/// 全屏图片查看：双指缩放、双击放大/还原、拖动查看、下拉关闭、保存到相册。
/// 之前只是一个 aspectFit 的静态图，长图和小图都看不清。
struct ImageViewer: View {
    let url: String

    @Environment(\.presentationMode) private var presentation
    @State private var image: UIImage?
    @State private var failed = false
    @State private var saving = false
    @State private var savedHint: String?

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()

            if let image {
                ZoomableImage(image: image) { presentation.wrappedValue.dismiss() }
                    .ignoresSafeArea()
            } else if failed {
                VStack(spacing: 12) {
                    Image(systemName: "photo.badge.exclamationmark")
                        .font(.system(size: 34, weight: .light))
                        .foregroundColor(.white.opacity(0.7))
                    Text("图片加载失败")
                        .font(.system(size: 13))
                        .foregroundColor(.white.opacity(0.7))
                    Button("重试") {
                        failed = false
                        load()
                    }
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundColor(.white)
                    .padding(.horizontal, 18)
                    .padding(.vertical, 8)
                    .background(Color.white.opacity(0.18))
                    .clipShape(Capsule())
                }
            } else {
                ProgressView()
                    .progressViewStyle(CircularProgressViewStyle(tint: .white))
                    .scaleEffect(1.2)
            }

            VStack {
                HStack {
                    Button {
                        presentation.wrappedValue.dismiss()
                    } label: {
                        Image(systemName: "xmark")
                            .font(.system(size: 15, weight: .bold))
                            .foregroundColor(.white)
                            .frame(width: 38, height: 38)
                            .background(Color.white.opacity(0.18))
                            .clipShape(Circle())
                    }
                    Spacer()
                    if image != nil {
                        Button(action: save) {
                            Image(systemName: saving ? "arrow.down.circle" : "square.and.arrow.down")
                                .font(.system(size: 15, weight: .semibold))
                                .foregroundColor(.white)
                                .frame(width: 38, height: 38)
                                .background(Color.white.opacity(0.18))
                                .clipShape(Circle())
                        }
                        .disabled(saving)
                    }
                }
                .padding(.horizontal, 18)
                .padding(.top, 10)

                Spacer()

                if let hint = savedHint {
                    Text(hint)
                        .font(.system(size: 12, weight: .medium))
                        .foregroundColor(.white)
                        .padding(.horizontal, 14)
                        .padding(.vertical, 7)
                        .background(Color.black.opacity(0.5))
                        .clipShape(Capsule())
                        .padding(.bottom, 26)
                        .transition(.opacity)
                } else if image != nil {
                    Text("双指缩放 · 双击放大 · 单击关闭")
                        .font(.system(size: 11))
                        .foregroundColor(.white.opacity(0.55))
                        .padding(.bottom, 26)
                }
            }
        }
        .statusBar(hidden: true)
        .onAppear(perform: load)
    }

    private func load() {
        guard !url.isEmpty else { failed = true; return }
        if let hit = ImageCache.shared.cached(url) { image = hit; return }
        Task {
            let img = await ImageCache.shared.load(url)
            await MainActor.run {
                image = img
                failed = img == nil
            }
        }
    }

    private func save() {
        guard let image else { return }
        saving = true
        UIImageWriteToSavedPhotosAlbum(image, nil, nil, nil)
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) {
            saving = false
            withAnimation { savedHint = "已保存到相册" }
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.6) {
                withAnimation { savedHint = nil }
            }
        }
    }
}

// MARK: - 可缩放的 UIScrollView

struct ZoomableImage: UIViewRepresentable {
    let image: UIImage
    var onSingleTap: () -> Void

    func makeUIView(context: Context) -> ZoomScrollView {
        let scroll = ZoomScrollView()
        scroll.delegate = context.coordinator
        scroll.minimumZoomScale = 1
        scroll.maximumZoomScale = 5
        scroll.bouncesZoom = true
        scroll.bounces = true
        scroll.showsVerticalScrollIndicator = false
        scroll.showsHorizontalScrollIndicator = false
        scroll.backgroundColor = .clear
        scroll.contentInsetAdjustmentBehavior = .never

        let iv = UIImageView(image: image)
        iv.contentMode = .scaleAspectFit
        iv.isUserInteractionEnabled = true
        scroll.addSubview(iv)
        scroll.imageView = iv
        context.coordinator.imageView = iv

        let doubleTap = UITapGestureRecognizer(target: context.coordinator,
                                               action: #selector(Coordinator.handleDoubleTap(_:)))
        doubleTap.numberOfTapsRequired = 2
        scroll.addGestureRecognizer(doubleTap)

        let singleTap = UITapGestureRecognizer(target: context.coordinator,
                                               action: #selector(Coordinator.handleSingleTap))
        singleTap.numberOfTapsRequired = 1
        singleTap.require(toFail: doubleTap)
        scroll.addGestureRecognizer(singleTap)

        return scroll
    }

    func updateUIView(_ scroll: ZoomScrollView, context: Context) {
        if context.coordinator.imageView?.image !== image {
            context.coordinator.imageView?.image = image
        }
        scroll.setNeedsLayout()
    }

    func makeCoordinator() -> Coordinator { Coordinator(onSingleTap: onSingleTap) }

    final class Coordinator: NSObject, UIScrollViewDelegate {
        weak var imageView: UIImageView?
        private let onSingleTap: () -> Void

        init(onSingleTap: @escaping () -> Void) {
            self.onSingleTap = onSingleTap
        }

        func viewForZooming(in scrollView: UIScrollView) -> UIView? { imageView }

        func scrollViewDidZoom(_ scrollView: UIScrollView) {
            guard let iv = imageView else { return }
            let dx = max(0, (scrollView.bounds.width - iv.frame.width) / 2)
            let dy = max(0, (scrollView.bounds.height - iv.frame.height) / 2)
            scrollView.contentInset = UIEdgeInsets(top: dy, left: dx, bottom: dy, right: dx)
        }

        @objc func handleSingleTap() { onSingleTap() }

        @objc func handleDoubleTap(_ gesture: UITapGestureRecognizer) {
            guard let scroll = gesture.view as? UIScrollView, let iv = imageView else { return }
            if scroll.zoomScale > 1.01 {
                scroll.setZoomScale(1, animated: true)
                return
            }
            let point = gesture.location(in: iv)
            let w = scroll.bounds.width / 2.6
            let h = scroll.bounds.height / 2.6
            let rect = CGRect(x: point.x - w / 2, y: point.y - h / 2, width: w, height: h)
            scroll.zoom(to: rect, animated: true)
        }
    }
}

/// layoutSubviews 时把图片铺满滚动区，避免初始 bounds 为 0 导致图片尺寸错乱
final class ZoomScrollView: UIScrollView {
    weak var imageView: UIImageView?

    override func layoutSubviews() {
        super.layoutSubviews()
        guard let iv = imageView else { return }
        if zoomScale <= 1.001 {
            iv.frame = CGRect(origin: .zero, size: bounds.size)
            contentSize = bounds.size
        }
    }
}
