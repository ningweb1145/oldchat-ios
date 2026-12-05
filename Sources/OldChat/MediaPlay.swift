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

    /// 是不是真的 mp4 容器：只看文件头 12 字节，`ftyp` 之后不是 `qt  ` 才算。
    /// 只改扩展名不算数 —— 服务端按真实内容识别，mov 会变成一条普通文件。
    static func isMP4(url: URL) -> Bool {
        guard let handle = try? FileHandle(forReadingFrom: url) else { return false }
        defer { try? handle.close() }
        guard let head = try? handle.read(upToCount: 12), head.count == 12 else { return false }
        let bytes = [UInt8](head)
        guard bytes[4] == 0x66, bytes[5] == 0x74, bytes[6] == 0x79, bytes[7] == 0x70 else { return false }
        let brand = String(bytes: bytes[8..<12], encoding: .ascii) ?? ""
        return brand != "qt  "
    }

    /// 有视频轨、时长有效，才值得上传
    static func playable(url: URL) -> Bool {
        let asset = AVURLAsset(url: url)
        guard !asset.tracks(withMediaType: .video).isEmpty else { return false }
        let seconds = CMTimeGetSeconds(asset.duration)
        return seconds.isFinite && seconds > 0.05
    }

    /// 统一出 mp4：先 720p 硬件转码，退一档再试，最后用自定义合成兜底。
    /// 都失败就返回 nil，交给上层提示 —— 绝不把 mov 改名成 mp4 硬发。
    static func export(url: URL) async -> URL? {
        for preset in [AVAssetExportPreset1280x720,
                       AVAssetExportPreset960x540,
                       AVAssetExportPresetMediumQuality] {
            if let out = await exportPreset(url: url, preset: preset) { return out }
        }
        return await exportComposition(url: url)
    }

    private static func scratchPath() -> URL {
        FileManager.default.temporaryDirectory
            .appendingPathComponent("oc_video_\(Int(Date().timeIntervalSince1970))_\(Int.random(in: 1000...9999)).mp4")
    }

    /// 常规转码：preset 自己会处理方向和尺寸
    private static func exportPreset(url: URL, preset: String) async -> URL? {
        let asset = AVURLAsset(url: url)
        guard !asset.tracks(withMediaType: .video).isEmpty,
              let session = AVAssetExportSession(asset: asset, presetName: preset),
              session.supportedFileTypes.contains(.mp4) else { return nil }
        let out = scratchPath()
        try? FileManager.default.removeItem(at: out)
        session.outputURL = out
        session.outputFileType = .mp4
        session.shouldOptimizeForNetworkUse = true
        await session.ocExport()
        if session.status == .completed, isMP4(url: out), playable(url: out) { return out }
        try? FileManager.default.removeItem(at: out)
        return nil
    }

    /// 兜底：自己组 composition，摆正方向、缩到长边 1280，再走一遍导出。
    /// 有些 mov / 高帧率 / 特殊编码的视频 preset 不认，这条一般是能过的。
    private static func exportComposition(url: URL, maxSide: CGFloat = 1280) async -> URL? {
        let asset = AVURLAsset(url: url, options: [AVURLAssetPreferPreciseDurationAndTimingKey: true])
        guard let sourceVideo = asset.tracks(withMediaType: .video).first else { return nil }
        let duration = asset.duration
        guard duration.isValid, CMTimeGetSeconds(duration) > 0 else { return nil }

        let composition = AVMutableComposition()
        guard let videoTrack = composition.addMutableTrack(withMediaType: .video,
                                                           preferredTrackID: kCMPersistentTrackID_Invalid) else { return nil }
        do {
            try videoTrack.insertTimeRange(CMTimeRange(start: .zero, duration: duration),
                                           of: sourceVideo, at: .zero)
        } catch { return nil }
        if let sourceAudio = asset.tracks(withMediaType: .audio).first,
           let audioTrack = composition.addMutableTrack(withMediaType: .audio,
                                                        preferredTrackID: kCMPersistentTrackID_Invalid) {
            try? audioTrack.insertTimeRange(CMTimeRange(start: .zero, duration: duration),
                                            of: sourceAudio, at: .zero)
        }

        // preferredTransform 之后画面的实际矩形，可能带负原点
        let rect = CGRect(origin: .zero, size: sourceVideo.naturalSize).applying(sourceVideo.preferredTransform)
        let oriented = CGSize(width: abs(rect.width), height: abs(rect.height))
        guard oriented.width >= 2, oriented.height >= 2 else { return nil }

        let s = min(1, maxSide / max(oriented.width, oriented.height))
        let renderW = max(2, (oriented.width * s / 2).rounded(.down) * 2)
        let renderH = max(2, (oriented.height * s / 2).rounded(.down) * 2)
        let renderSize = CGSize(width: renderW, height: renderH)

        // 先按原方向变换，再把负原点挪回 (0,0)，最后按输出尺寸缩放 —— 顺序不能反
        let p = sourceVideo.preferredTransform
        let final = p
            .concatenating(CGAffineTransform(translationX: -rect.minX, y: -rect.minY))
            .concatenating(CGAffineTransform(scaleX: renderW / oriented.width,
                                             y: renderH / oriented.height))

        let videoComposition = AVMutableVideoComposition()
        videoComposition.renderSize = renderSize
        let fps = sourceVideo.nominalFrameRate > 0 ? min(30, max(24, sourceVideo.nominalFrameRate)) : 30
        videoComposition.frameDuration = CMTime(value: 1, timescale: CMTimeScale(fps.rounded()))
        let instruction = AVMutableVideoCompositionInstruction()
        instruction.timeRange = CMTimeRange(start: .zero, duration: duration)
        let layer = AVMutableVideoCompositionLayerInstruction(assetTrack: videoTrack)
        layer.setTransform(final, at: .zero)
        instruction.layerInstructions = [layer]
        videoComposition.instructions = [instruction]

        guard let session = AVAssetExportSession(asset: composition,
                                                 presetName: AVAssetExportPresetHighestQuality),
              session.supportedFileTypes.contains(.mp4) else { return nil }
        let out = scratchPath()
        try? FileManager.default.removeItem(at: out)
        session.outputURL = out
        session.outputFileType = .mp4
        session.videoComposition = videoComposition
        session.shouldOptimizeForNetworkUse = true
        await session.ocExport()
        if session.status == .completed, isMP4(url: out), playable(url: out) { return out }
        try? FileManager.default.removeItem(at: out)
        return nil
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

    /// 优先用发送方传的首帧缩略图（官方客户端都带），没有再自己从视频里抽
    func thumb(chatID: Int, mediaID: Int, thumbMediaID: Int = 0,
               completion: @escaping (UIImage?) -> Void) {
        let k = key(chatID, mediaID)
        if let hit = cache.object(forKey: k as NSString) { completion(hit); return }
        lock.lock()
        if inflight.contains(k) { lock.unlock(); return }
        inflight.insert(k)
        lock.unlock()

        Task.detached(priority: .utility) {
            var image: UIImage?
            if thumbMediaID > 0 {
                let ref = MediaRef.build(scope: chatID, mediaID: thumbMediaID)
                let link = await MediaResolver.shared.resolve(ref)
                if !link.isEmpty, let url = URL(string: link),
                   let pair = try? await URLSession.shared.ocData(URLRequest(url: url)) {
                    image = UIImage(data: pair.0)
                }
            }
            if image == nil {
                let ref = MediaRef.build(scope: chatID, mediaID: mediaID)
                let link = await MediaResolver.shared.resolve(ref)
                if !link.isEmpty, let url = URL(string: link) {
                    image = VideoTool.thumbnail(url: url)
                }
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
