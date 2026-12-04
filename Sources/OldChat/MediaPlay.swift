//
//  MediaPlay.swift
//  动图（GIF）与视频：解码、缩略图、播放器。
//

import SwiftUI
import AVKit
import ImageIO

// MARK: - GIF

enum Gif {
    /// 只看文件头，避免把整段数据读进解码器
    static func isGIF(_ data: Data) -> Bool {
        guard data.count > 6 else { return false }
        let head = [UInt8](data.prefix(6))
        return head[0] == 0x47 && head[1] == 0x49 && head[2] == 0x46
            && head[3] == 0x38 && (head[4] == 0x39 || head[4] == 0x37)
    }

    static func isGIF(fileURL: URL) -> Bool {
        guard let handle = try? FileHandle(forReadingFrom: fileURL) else { return false }
        defer { try? handle.close() }
        return isGIF(handle.readData(ofLength: 6))
    }

    private static func frameDelay(_ source: CGImageSource, index: Int) -> Double {
        guard let props = CGImageSourceCopyPropertiesAtIndex(source, index, nil) as? [String: Any],
              let gif = props[kCGImagePropertyGIFDictionary as String] as? [String: Any] else { return 0.1 }
        let free = gif[kCGImagePropertyGIFUnclampedDelayTime as String] as? Double
        let fixed = gif[kCGImagePropertyGIFDelayTime as String] as? Double
        let d = free ?? fixed ?? 0.1
        return d < 0.02 ? 0.1 : d
    }

    /// 解得成全帧动画；单帧 GIF 当普通图返回
    static func decode(_ data: Data) -> UIImage? {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil) else { return nil }
        let count = CGImageSourceGetCount(source)
        guard count > 1 else { return UIImage(data: data) }

        var frames: [UIImage] = []
        var total = 0.0
        for index in 0..<count {
            guard let cg = CGImageSourceCreateImageAtIndex(source, index, nil) else { continue }
            frames.append(UIImage(cgImage: cg))
            total += frameDelay(source, index: index)
        }
        guard !frames.isEmpty else { return nil }
        return UIImage.animatedImage(with: frames, duration: max(total, 0.1))
    }
}

/// SwiftUI 的 Image 不会播放 GIF，动图必须丢给 UIImageView
struct AnimatedImageView: UIViewRepresentable {
    let image: UIImage
    var contentMode: ContentMode = .fit

    func makeUIView(context: Context) -> UIImageView {
        let view = UIImageView()
        view.clipsToBounds = true
        view.backgroundColor = .clear
        view.setContentHuggingPriority(.defaultLow, for: .horizontal)
        view.setContentHuggingPriority(.defaultLow, for: .vertical)
        return view
    }

    func updateUIView(_ view: UIImageView, context: Context) {
        view.image = image
        view.contentMode = contentMode == .fill ? .scaleAspectFill : .scaleAspectFit
    }
}

/// 按地址取 GIF：先查缓存，没命中就下载解码；非 GIF 退化成普通图
struct GifImage: View {
    let url: String
    var contentMode: ContentMode = .fit

    @Environment(\.m3) private var m
    @State private var image: UIImage?
    @State private var failed = false

    var body: some View {
        ZStack {
            if let image {
                AnimatedImageView(image: image, contentMode: contentMode)
            } else if failed {
                Image(systemName: "exclamationmark.triangle")
                    .font(.system(size: 18))
                    .foregroundColor(m.onSurfaceVariant.opacity(0.6))
            } else {
                ProgressView()
            }
        }
        .onAppear(perform: load)
        .onChange(of: url) { _ in load() }
    }

    private func load() {
        guard !url.isEmpty else { return }
        if let hit = ImageCache.shared.cached(url) { image = hit; return }
        Task {
            let loaded = await ImageCache.shared.load(url)
            await MainActor.run {
                image = loaded
                failed = loaded == nil
            }
        }
    }
}

// MARK: - 视频

enum VideoTool {

    static func info(url: URL) -> (size: CGSize, duration: Double) {
        let asset = AVURLAsset(url: url, options: [AVURLAssetPreferPreciseDurationAndTimingKey: true])
        var size = CGSize.zero
        if let track = asset.tracks(withMediaType: .video).first {
            let natural = track.naturalSize.applying(track.preferredTransform)
            size = CGSize(width: abs(natural.width), height: abs(natural.height))
        }
        let seconds = CMTimeGetSeconds(asset.duration)
        return (size, seconds.isFinite ? max(0, seconds) : 0)
    }

    static func thumbnail(url: URL, maxSide: CGFloat = 720) -> UIImage? {
        let asset = AVURLAsset(url: url)
        let generator = AVAssetImageGenerator(asset: asset)
        generator.appliesPreferredTrackTransform = true
        generator.maximumSize = CGSize(width: maxSide, height: maxSide)
        generator.requestedTimeToleranceBefore = .zero
        generator.requestedTimeToleranceAfter = .zero
        for seconds in [0.1, 0.0] {
            if let cg = try? generator.copyCGImage(at: CMTime(seconds: seconds, preferredTimescale: 600),
                                                   actualTime: nil) {
                return UIImage(cgImage: cg)
            }
        }
        return nil
    }

    /// 压成 720p mp4，moov 前置，边下边播不卡
    static func export(url: URL) async -> URL? {
        let asset = AVURLAsset(url: url)
        guard let session = AVAssetExportSession(asset: asset,
                                                 presetName: AVAssetExportPreset1280x720) else { return nil }
        let out = FileManager.default.temporaryDirectory
            .appendingPathComponent("oc_video_\(Int(Date().timeIntervalSince1970)).mp4")
        try? FileManager.default.removeItem(at: out)
        session.outputURL = out
        session.outputFileType = .mp4
        session.shouldOptimizeForNetworkUse = true
        await session.ocExport()
        guard session.status == .completed else {
            try? FileManager.default.removeItem(at: out)
            return nil
        }
        return out
    }
}

extension AVAssetExportSession {
    /// iOS 14 还没有 async 版 export，这里包一层
    func ocExport() async {
        await withCheckedContinuation { (cont: CheckedContinuation<Void, Never>) in
            exportAsynchronously { cont.resume() }
        }
    }
}

/// 视频首帧缓存：自己发的用本地帧，收到的从远端资产抽一帧
final class VideoThumbStore {
    static let shared = VideoThumbStore()

    private let cache = NSCache<NSString, UIImage>()
    private var inflight: Set<String> = []
    private let lock = NSLock()

    private init() {
        cache.countLimit = 40
    }

    private func key(_ chatID: Int, _ mediaID: Int) -> String { "\(chatID):\(mediaID)" }

    func put(_ image: UIImage, chatID: Int, mediaID: Int) {
        cache.setObject(image, forKey: key(chatID, mediaID) as NSString)
    }

    func thumb(chatID: Int, mediaID: Int, completion: @escaping (UIImage?) -> Void) {
        let k = key(chatID, mediaID)
        if let hit = cache.object(forKey: k as NSString) { completion(hit); return }
        lock.lock()
        if inflight.contains(k) { lock.unlock(); return }
        inflight.insert(k)
        lock.unlock()

        Task.detached(priority: .utility) {
            let ref = MediaRef.build(scope: chatID, mediaID: mediaID)
            let link = await MediaResolver.shared.resolve(ref)
            var image: UIImage?
            if !link.isEmpty, let url = URL(string: link) {
                image = VideoTool.thumbnail(url: url)
            }
            if let image { self.cache.setObject(image, forKey: k as NSString) }
            self.lock.lock(); self.inflight.remove(k); self.lock.unlock()
            await MainActor.run { completion(image) }
        }
    }
}

/// 视频尺寸与时长：发出去时记住，自己这条不用等远端
final class VideoMetaStore {
    static let shared = VideoMetaStore()

    private var sizes: [Int: CGSize] = [:]
    private var lengths: [Int: Int] = [:]
    private let lock = NSLock()

    func put(mediaID: Int, size: CGSize, durationMS: Int) {
        lock.lock()
        sizes[mediaID] = size
        lengths[mediaID] = durationMS
        lock.unlock()
    }

    func size(mediaID: Int) -> CGSize? {
        lock.lock(); defer { lock.unlock() }
        return sizes[mediaID]
    }

    func durationMS(mediaID: Int) -> Int {
        lock.lock(); defer { lock.unlock() }
        return lengths[mediaID] ?? 0
    }
}

// MARK: - 播放器

struct VideoPlayerScreen: View {
    let url: String

    @Environment(\.presentationMode) private var presentation

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()
            if let link = URL(string: url) {
                PlayerBox(url: link)
                    .ignoresSafeArea()
            }
            VStack {
                HStack {
                    Button { presentation.wrappedValue.dismiss() } label: {
                        Image(systemName: "xmark")
                            .font(.system(size: 15, weight: .bold))
                            .foregroundColor(.white)
                            .frame(width: 38, height: 38)
                            .background(Color.white.opacity(0.18))
                            .clipShape(Circle())
                    }
                    Spacer()
                }
                .padding(.horizontal, 16)
                .padding(.top, 10)
                Spacer()
            }
        }
        .statusBar(hidden: true)
    }
}

private struct PlayerBox: UIViewControllerRepresentable {
    let url: URL

    func makeUIViewController(context: Context) -> AVPlayerViewController {
        let controller = AVPlayerViewController()
        let player = AVPlayer(url: url)
        controller.player = player
        controller.videoGravity = .resizeAspect
        controller.showsPlaybackControls = true
        player.play()
        return controller
    }

    func updateUIViewController(_ controller: AVPlayerViewController, context: Context) {}

    static func dismantleUIViewController(_ controller: AVPlayerViewController, coordinator: ()) {
        controller.player?.pause()
        controller.player = nil
    }
}
