import SwiftUI
import UIKit
import PhotosUI
import AVFoundation

// MARK: - 相册（单张）

struct ImagePicker: UIViewControllerRepresentable {
    var onPick: (UIImage?) -> Void

    func makeUIViewController(context: Context) -> UIImagePickerController {
        let picker = UIImagePickerController()
        picker.sourceType = .photoLibrary
        picker.delegate = context.coordinator
        return picker
    }

    func updateUIViewController(_ uiViewController: UIImagePickerController, context: Context) {}

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    final class Coordinator: NSObject, UIImagePickerControllerDelegate, UINavigationControllerDelegate {
        let parent: ImagePicker
        init(_ parent: ImagePicker) { self.parent = parent }

        func imagePickerController(_ picker: UIImagePickerController,
                                   didFinishPickingMediaWithInfo info: [UIImagePickerController.InfoKey: Any]) {
            let image = info[.originalImage] as? UIImage
            picker.dismiss(animated: true) { self.parent.onPick(image) }
        }

        func imagePickerControllerDidCancel(_ picker: UIImagePickerController) {
            picker.dismiss(animated: true) { self.parent.onPick(nil) }
        }
    }
}

// MARK: - 相册 / 视频（聊天发送）

/// 选出来的东西：普通图、GIF 原文件、视频（已拷到临时目录）
enum PickedMedia {
    case image(UIImage)
    case gif(Data, CGSize)
    case video(URL, CGSize, Double)
}

/// 聊天用选择器：能选图、能选视频，GIF 保留原始数据不转码
struct MediaPicker: UIViewControllerRepresentable {
    enum Mode { case image, video, all }

    var mode: Mode = .all
    var onPick: (PickedMedia?) -> Void

    func makeUIViewController(context: Context) -> UIImagePickerController {
        let picker = UIImagePickerController()
        picker.sourceType = .photoLibrary
        switch mode {
        case .image: picker.mediaTypes = ["public.image"]
        case .video: picker.mediaTypes = ["public.movie"]
        case .all:   picker.mediaTypes = ["public.image", "public.movie"]
        }
        picker.videoMaximumDuration = 3 * 60
        picker.videoQuality = .typeHigh
        picker.delegate = context.coordinator
        return picker
    }

    func updateUIViewController(_ uiViewController: UIImagePickerController, context: Context) {}

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    final class Coordinator: NSObject, UIImagePickerControllerDelegate, UINavigationControllerDelegate {
        let parent: MediaPicker
        init(_ parent: MediaPicker) { self.parent = parent }

        func imagePickerController(_ picker: UIImagePickerController,
                                   didFinishPickingMediaWithInfo info: [UIImagePickerController.InfoKey: Any]) {
            // 视频：先拷到自己的临时目录，picker 的地址在 dismiss 后就不保证有效了
            if let url = info[.mediaURL] as? URL {
                let temp = FileManager.default.temporaryDirectory
                    .appendingPathComponent("oc_pick_\(Int(Date().timeIntervalSince1970)).\(url.pathExtension.isEmpty ? "mov" : url.pathExtension)")
                try? FileManager.default.removeItem(at: temp)
                let ok = (try? FileManager.default.copyItem(at: url, to: temp)) != nil
                let target = ok ? temp : url
                let info = VideoTool.info(url: target)
                picker.dismiss(animated: true) {
                    self.parent.onPick(.video(target, info.size, info.duration))
                }
                return
            }

            // GIF：拿原始文件，解开后按动画帧交给发送端
            if let imageURL = info[.imageURL] as? URL, Gif.isGIF(fileURL: imageURL),
               let data = try? Data(contentsOf: imageURL) {
                let size = Gif.decode(data)?.size ?? CGSize(width: 240, height: 240)
                picker.dismiss(animated: true) { self.parent.onPick(.gif(data, size)) }
                return
            }

            let image = info[.originalImage] as? UIImage
            picker.dismiss(animated: true) { self.parent.onPick(image.map { .image($0) }) }
        }

        func imagePickerControllerDidCancel(_ picker: UIImagePickerController) {
            picker.dismiss(animated: true) { self.parent.onPick(nil) }
        }
    }
}

// MARK: - 相册（多张，朋友圈）

struct MultiImagePicker: UIViewControllerRepresentable {
    var limit: Int = 9
    var onPick: ([UIImage]) -> Void

    func makeUIViewController(context: Context) -> PHPickerViewController {
        var config = PHPickerConfiguration()
        config.filter = .images
        config.selectionLimit = limit
        let picker = PHPickerViewController(configuration: config)
        picker.delegate = context.coordinator
        return picker
    }

    func updateUIViewController(_ uiViewController: PHPickerViewController, context: Context) {}

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    final class Coordinator: NSObject, PHPickerViewControllerDelegate {
        let parent: MultiImagePicker
        init(_ parent: MultiImagePicker) { self.parent = parent }

        func picker(_ picker: PHPickerViewController, didFinishPicking results: [PHPickerResult]) {
            picker.dismiss(animated: true)
            guard !results.isEmpty else { parent.onPick([]); return }
            let group = DispatchGroup()
            var images: [UIImage] = []
            let lock = NSLock()
            for result in results {
                guard result.itemProvider.canLoadObject(ofClass: UIImage.self) else { continue }
                group.enter()
                result.itemProvider.loadObject(ofClass: UIImage.self) { object, _ in
                    if let image = object as? UIImage {
                        lock.lock(); images.append(image); lock.unlock()
                    }
                    group.leave()
                }
            }
            group.notify(queue: .main) { self.parent.onPick(images) }
        }
    }
}

// MARK: - 文件

struct DocumentPicker: UIViewControllerRepresentable {
    var onPick: (URL?) -> Void

    func makeUIViewController(context: Context) -> UIDocumentPickerViewController {
        let picker = UIDocumentPickerViewController(documentTypes: ["public.data"], in: .import)
        picker.delegate = context.coordinator
        picker.allowsMultipleSelection = false
        return picker
    }

    func updateUIViewController(_ uiViewController: UIDocumentPickerViewController, context: Context) {}

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    final class Coordinator: NSObject, UIDocumentPickerDelegate {
        let parent: DocumentPicker
        init(_ parent: DocumentPicker) { self.parent = parent }

        func documentPicker(_ controller: UIDocumentPickerViewController, didPickDocumentsAt urls: [URL]) {
            parent.onPick(urls.first)
        }

        func documentPickerWasCancelled(_ controller: UIDocumentPickerViewController) {
            parent.onPick(nil)
        }
    }
}

// MARK: - 录音

struct VoiceRecorder: View {
    @Environment(\.presentationMode) private var presentation
    @Environment(\.m3) private var m

    let onFinish: (URL?, Int) -> Void

    @State private var recording = false
    @State private var seconds = 0
    @State private var level: CGFloat = 0
    @State private var error = ""
    @State private var recorder: AVAudioRecorder?
    @State private var fileURL: URL?
    @State private var timer: Timer?
    @State private var granted = false

    var body: some View {
        VStack(spacing: 22) {
            Capsule().fill(m.outlineVariant).frame(width: 34, height: 4).padding(.top, 8)

            Text(recording ? "正在录音" : "语音消息")
                .font(.system(size: 20, weight: .semibold))
                .foregroundColor(m.onSurface)

            ZStack {
                Circle().fill(m.primaryContainer).frame(width: 128, height: 128)
                    .scaleEffect(recording ? 1 + level * 0.10 : 1)
                Image(systemName: recording ? "waveform" : "mic.fill")
                    .font(.system(size: 44, weight: .light))
                    .foregroundColor(m.onPrimaryContainer)
            }
            .animation(.easeOut(duration: 0.15), value: level)

            Text(String(format: "%02d:%02d", seconds / 60, seconds % 60))
                .font(.system(size: 32, weight: .bold, design: .monospaced))
                .foregroundColor(m.onSurface)

            if !error.isEmpty {
                Text(error).font(.system(size: 12)).foregroundColor(m.error)
            }

            HStack(spacing: 12) {
                M3Button(title: "取消", icon: "xmark", kind: .outlined) {
                    stop(cancel: true)
                    presentation.wrappedValue.dismiss()
                }
                M3Button(title: recording ? "停止并发送" : "开始录音",
                         icon: recording ? "checkmark" : "mic",
                         enabled: recording ? seconds >= 1 : true) {
                    if recording {
                        if let (url, dur) = stop(cancel: false) {
                            onFinish(url, dur)
                            presentation.wrappedValue.dismiss()
                        }
                    } else {
                        start()
                    }
                }
            }
            .padding(.top, 4)

            Spacer()
        }
        .padding(.horizontal, 22)
        .background(m.surface.ignoresSafeArea())
        .onDisappear { stop(cancel: true) }
    }

    private func start() {
        let session = AVAudioSession.sharedInstance()
        session.requestRecordPermission { ok in
            DispatchQueue.main.async {
                guard ok else {
                    error = "没有麦克风权限，去系统设置里打开"
                    return
                }
                do {
                    try session.setCategory(.playAndRecord, mode: .default, options: [.defaultToSpeaker])
                    try session.setActive(true)
                    let url = FileManager.default.temporaryDirectory
                        .appendingPathComponent("voice_\(Int(Date().timeIntervalSince1970)).m4a")
                    let settings: [String: Any] = [
                        AVFormatIDKey: Int(kAudioFormatMPEG4AAC),
                        AVSampleRateKey: 16000,
                        AVNumberOfChannelsKey: 1,
                        AVEncoderAudioQualityKey: AVAudioQuality.medium.rawValue,
                    ]
                    let rec = try AVAudioRecorder(url: url, settings: settings)
                    rec.isMeteringEnabled = true
                    rec.record()
                    recorder = rec
                    fileURL = url
                    recording = true
                    seconds = 0
                    timer?.invalidate()
                    timer = Timer.scheduledTimer(withTimeInterval: 0.25, repeats: true) { _ in
                        seconds = Int(rec.currentTime)
                        rec.updateMeters()
                        let power = max(-60, rec.averagePower(forChannel: 0))
                        level = CGFloat((power + 60) / 60)
                    }
                } catch {
                    self.error = error.localizedDescription
                }
            }
        }
    }

    private func stop(cancel: Bool) -> (URL, Int)? {
        timer?.invalidate(); timer = nil
        recording = false
        let dur = seconds * 1000
        recorder?.stop()
        recorder = nil
        try? AVAudioSession.sharedInstance().setActive(false)
        guard !cancel, let url = fileURL, dur >= 500 else {
            if let url = fileURL { try? FileManager.default.removeItem(at: url) }
            fileURL = nil
            return nil
        }
        fileURL = nil
        return (url, max(dur, 1000))
    }
}

// MARK: - 红包（M3）

/// 名片气泡（1.0.40 新增 type=7）
struct CardBubble: View {
    let card: CardInfo
    var mine: Bool
    @Environment(\.m3) private var m

    var body: some View {
        HStack(spacing: 10) {
            Avatar(title: String(card.display.prefix(1)),
                   tint: Palette.forID(card.id == 0 ? card.name.hashValue : card.id),
                   size: 40,
                   url: card.avatar)
            VStack(alignment: .leading, spacing: 3) {
                Text(card.display)
                    .font(.system(size: 14, weight: .medium))
                    .foregroundColor(mine ? m.onPrimaryContainer : m.onSurface)
                    .lineLimit(1)
                Text(card.isGroup ? "群聊名片" : (card.title.isEmpty ? "个人名片" : card.title))
                    .font(.system(size: 11))
                    .foregroundColor(m.onSurfaceVariant)
                    .lineLimit(1)
                if !card.subtitle.isEmpty {
                    Text(card.subtitle)
                        .font(.system(size: 10.5))
                        .foregroundColor(m.onSurfaceVariant.opacity(0.8))
                        .lineLimit(1)
                }
            }
            Spacer(minLength: 0)
        }
        .padding(11)
        .frame(width: 232, alignment: .leading)
        .background(mine ? m.surfaceHigh : m.surface)
        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .stroke(m.outlineVariant.opacity(0.6), lineWidth: 0.6)
        )
    }
}

struct RedPacketCard: View {
    let title: String
    var mine: Bool

    var body: some View {
        HStack(spacing: 11) {
            ZStack {
                Circle().fill(Color.white.opacity(0.20)).frame(width: 38, height: 38)
                Image(systemName: "envelope.fill")
                    .font(.system(size: 17))
                    .foregroundColor(Color(red: 1, green: 0.88, blue: 0.66))
            }
            VStack(alignment: .leading, spacing: 3) {
                Text(title)
                    .font(.system(size: 14.5, weight: .semibold))
                    .foregroundColor(.white)
                    .lineLimit(2)
                Text("点击拆开")
                    .font(.system(size: 11))
                    .foregroundColor(Color.white.opacity(0.75))
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 11)
        .frame(width: 220, alignment: .leading)
        .background(LinearGradient(colors: [Color(red: 0.87, green: 0.30, blue: 0.24),
                                            Color(red: 0.70, green: 0.16, blue: 0.15)],
                                   startPoint: .topLeading, endPoint: .bottomTrailing))
        .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
    }
}

struct RedPacketSheet: View {
    let packetID: String
    var onChanged: (() -> Void)?

    @Environment(\.presentationMode) private var presentation
    @Environment(\.m3) private var m

    @State private var detail: RedPacketDetail?
    @State private var loading = true
    @State private var claiming = false
    @State private var message = ""

    var body: some View {
        NavigationView {
            ScrollView {
                VStack(spacing: 16) {
                    VStack(spacing: 8) {
                        ZStack {
                            Circle().fill(Color(red: 0.78, green: 0.26, blue: 0.20).opacity(0.12)).frame(width: 68, height: 68)
                            Image(systemName: "envelope.fill")
                                .font(.system(size: 28))
                                .foregroundColor(Color(red: 0.78, green: 0.26, blue: 0.20))
                        }
                        Text(detail?.creatorName.isEmpty == false ? "\(detail!.creatorName) 的红包" : "旧聊红包")
                            .font(.system(size: 12.5))
                            .foregroundColor(m.onSurfaceVariant)
                        Text(detail?.title.isEmpty == false ? detail!.title : "恭喜发财，大吉大利")
                            .font(.system(size: 19, weight: .bold))
                            .foregroundColor(m.onSurface)
                            .multilineTextAlignment(.center)
                    }
                    .padding(.top, 6)

                    if let d = detail {
                        HStack(spacing: 0) {
                            stat(d.finished ? "已领完" : "进行中", "\(d.remainingCount)/\(d.totalCount) 个")
                            Rectangle().fill(m.outlineVariant).frame(width: 1, height: 30)
                            stat("\(d.totalAmount)", "共 \(d.totalCount) 个 · 旧币")
                        }
                        .padding(.vertical, 12)
                        .m3Card(m)

                        if d.myClaimAmount > 0 {
                            Text("你领到了 \(d.myClaimAmount) 旧币")
                                .font(.system(size: 13, weight: .medium))
                                .foregroundColor(Color(red: 0.72, green: 0.26, blue: 0.20))
                        }

                        if d.canClaim {
                            M3Button(title: claiming ? "拆开中…" : "拆红包", icon: "envelope.open",
                                     fullWidth: true, enabled: !claiming) { claim() }
                        }

                        if !d.claims.isEmpty {
                            VStack(spacing: 0) {
                                ForEach(Array(d.claims.enumerated()), id: \.offset) { idx, c in
                                    if idx > 0 {
                                        Rectangle().fill(m.outlineVariant).frame(height: 1).padding(.leading, 48)
                                    }
                                    HStack(spacing: 10) {
                                        Avatar(title: String(c.name.prefix(1)), tint: Palette.forID(c.uid), size: 32)
                                        Text(c.name)
                                            .font(.system(size: 14))
                                            .foregroundColor(m.onSurface)
                                        Spacer()
                                        Text("\(c.amount) 旧币")
                                            .font(.system(size: 13))
                                            .foregroundColor(m.onSurfaceVariant)
                                    }
                                    .padding(.horizontal, 12)
                                    .padding(.vertical, 10)
                                }
                            }
                            .m3Card(m)
                        }
                    } else if loading {
                        ProgressView().padding(.top, 24)
                    } else {
                        EmptyHint(icon: "envelope", text: message.isEmpty ? "红包加载失败" : message)
                    }

                    if !message.isEmpty && detail != nil {
                        Text(message).font(.system(size: 12)).foregroundColor(m.onSurfaceVariant)
                    }
                }
                .padding(18)
            }
            .background(m.surface.ignoresSafeArea())
            .navigationBarTitle("红包", displayMode: .inline)
            .navigationBarItems(trailing: Button("关闭") { presentation.wrappedValue.dismiss() })
        }
        .onAppear(perform: load)
    }

    private func stat(_ top: String, _ bottom: String) -> some View {
        VStack(spacing: 4) {
            Text(top).font(.system(size: 15, weight: .semibold)).foregroundColor(m.onSurface)
            Text(bottom).font(.system(size: 11)).foregroundColor(m.onSurfaceVariant)
        }
        .frame(maxWidth: .infinity)
    }

    private func load() {
        guard !packetID.isEmpty else {
            loading = false
            message = "这条消息里没有红包编号"
            return
        }
        Task {
            do {
                let d = try await Api.redPacketDetail(packetID: packetID)
                await MainActor.run { detail = d; loading = false }
            } catch {
                await MainActor.run { loading = false; message = error.localizedDescription }
            }
        }
    }

    private func claim() {
        claiming = true
        Task {
            do {
                let amount = try await Api.claimRedPacket(packetID: packetID)
                await MainActor.run {
                    claiming = false
                    message = "领到 \(amount) 旧币"
                    onChanged?()
                }
                let d = try await Api.redPacketDetail(packetID: packetID)
                await MainActor.run { detail = d }
            } catch {
                await MainActor.run { claiming = false; message = error.localizedDescription }
            }
        }
    }
}

struct SendRedPacketSheet: View {
    let chatID: Int
    var isGroup: Bool
    var onSent: () -> Void

    @Environment(\.presentationMode) private var presentation
    @Environment(\.m3) private var m

    @State private var title = "恭喜发财，大吉大利"
    @State private var amount = ""
    @State private var count = "1"
    @State private var sending = false
    @State private var error = ""

    var body: some View {
        NavigationView {
            ScrollView {
                VStack(spacing: 14) {
                    M3Field(label: "祝福语", text: $title, placeholder: "恭喜发财，大吉大利", icon: "text.bubble")
                    M3Field(label: "总金额（旧币）", text: $amount, placeholder: "整数，没有小数",
                            keyboard: .numberPad, icon: "yensign.circle")
                    if isGroup {
                        M3Field(label: "红包个数", text: $count, placeholder: "每人至少 1 旧币",
                                keyboard: .numberPad, icon: "person.3")
                    }
                    Text(error.isEmpty ? "余额 \(Prefs.coins) 旧币" : error)
                        .font(.system(size: 12))
                        .foregroundColor(error.isEmpty ? m.onSurfaceVariant : m.error)
                        .frame(maxWidth: .infinity, alignment: .leading)

                    M3Button(title: sending ? "发送中…" : "塞钱进红包", icon: "envelope",
                             fullWidth: true, enabled: !sending && valid) { send() }
                }
                .padding(18)
            }
            .background(m.surface.ignoresSafeArea())
            .navigationBarTitle("发红包", displayMode: .inline)
            .navigationBarItems(leading: Button("取消") { presentation.wrappedValue.dismiss() })
        }
    }

    private var total: Int { Int(amount.trimmingCharacters(in: .whitespaces)) ?? 0 }
    private var number: Int { isGroup ? max(1, Int(count) ?? 1) : 1 }
    private var valid: Bool { total > 0 && total >= number }

    private func send() {
        sending = true
        error = ""
        Task {
            do {
                _ = try await Api.sendRedPacket(chatID: chatID,
                                                title: title.trimmingCharacters(in: .whitespacesAndNewlines),
                                                amount: total, count: number)
                await MainActor.run {
                    sending = false
                    onSent()
                    presentation.wrappedValue.dismiss()
                }
            } catch {
                await MainActor.run { sending = false; self.error = error.localizedDescription }
            }
        }
    }
}

// MARK: - 会话内搜索

struct MessageSearchSheet: View {
    let chatID: Int
    @EnvironmentObject private var store: Store
    @Environment(\.presentationMode) private var presentation
    @Environment(\.m3) private var m

    @State private var keyword = ""
    @State private var results: [Message] = []
    @State private var searching = false
    @State private var error = ""

    var body: some View {
        NavigationView {
            VStack(spacing: 12) {
                HStack(spacing: 9) {
                    Image(systemName: "magnifyingglass").foregroundColor(m.onSurfaceVariant)
                    TextField("搜索聊天记录", text: $keyword, onCommit: search)
                        .font(.system(size: 14.5))
                    if searching { ProgressView() }
                }
                .padding(.horizontal, 14)
                .frame(height: 46)
                .background(m.surfaceHigh)
                .clipShape(Capsule())
                .padding(.horizontal, 16)
                .padding(.top, 8)

                if !error.isEmpty {
                    Text(error).font(.system(size: 12)).foregroundColor(m.error)
                }

                ScrollView {
                    LazyVStack(spacing: 8) {
                        if results.isEmpty {
                            EmptyHint(icon: "text.magnifyingglass", text: keyword.isEmpty ? "输入关键词搜索" : "没有找到相关消息")
                        } else {
                            ForEach(results) { message in
                                VStack(alignment: .leading, spacing: 5) {
                                    HStack {
                                        Text(message.senderName.isEmpty ? "用户\(message.senderID)" : message.senderName)
                                            .font(.system(size: 12, weight: .semibold))
                                            .foregroundColor(m.primary)
                                        Spacer()
                                        Text(Fmt.messageTime(message.createdAt))
                                            .font(.system(size: 10.5))
                                            .foregroundColor(m.onSurfaceVariant)
                                    }
                                    Text(message.body)
                                        .font(.system(size: 14))
                                        .foregroundColor(m.onSurface)
                                        .lineLimit(4)
                                }
                                .padding(13)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .m3Card(m)
                                .contextMenu {
                                    Button { UIPasteboard.general.string = message.body } label: {
                                        Label("复制", systemImage: "doc.on.doc")
                                    }
                                }
                            }
                        }
                    }
                    .padding(.horizontal, 16)
                    .padding(.bottom, 30)
                }
            }
            .background(m.surface.ignoresSafeArea())
            .navigationBarTitle("搜索", displayMode: .inline)
            .navigationBarItems(trailing: Button("关闭") { presentation.wrappedValue.dismiss() })
        }
    }

    private func search() {
        let q = keyword.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !q.isEmpty else { return }
        searching = true
        error = ""
        Task {
            do {
                let list = try await Api.searchMessages(chatID: chatID, keyword: q)
                await MainActor.run { results = list; searching = false }
            } catch {
                await MainActor.run { searching = false; self.error = error.localizedDescription }
            }
        }
    }
}

// MARK: - 聊天文件

struct ChatFilesSheet: View {
    let chatID: Int
    @Environment(\.presentationMode) private var presentation
    @Environment(\.m3) private var m

    @State private var files: [ChatFile] = []
    @State private var loading = true
    @State private var error = ""

    var body: some View {
        NavigationView {
            ScrollView {
                LazyVStack(spacing: 8) {
                    if loading {
                        ProgressView().padding(.top, 40)
                    } else if files.isEmpty {
                        EmptyHint(icon: "folder", text: error.isEmpty ? "这个会话还没有文件" : error)
                    } else {
                        ForEach(files) { file in
                            HStack(spacing: 12) {
                                ZStack {
                                    RoundedRectangle(cornerRadius: 12).fill(m.tertiaryContainer)
                                        .frame(width: 42, height: 42)
                                    Image(systemName: "doc.fill")
                                        .foregroundColor(m.onTertiaryContainer)
                                }
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(file.name)
                                        .font(.system(size: 14, weight: .medium))
                                        .foregroundColor(m.onSurface)
                                        .lineLimit(1)
                                    Text("\(Fmt.fileSize(file.size)) · \(file.senderName.isEmpty ? "成员" : file.senderName) · \(Fmt.short(file.createdAt))")
                                        .font(.system(size: 11))
                                        .foregroundColor(m.onSurfaceVariant)
                                }
                                Spacer()
                            }
                            .padding(12)
                            .m3Card(m)
                        }
                    }
                }
                .padding(16)
            }
            .background(m.surface.ignoresSafeArea())
            .navigationBarTitle("聊天文件", displayMode: .inline)
            .navigationBarItems(trailing: Button("关闭") { presentation.wrappedValue.dismiss() })
        }
        .onAppear(perform: load)
    }

    private func load() {
        Task {
            do {
                let list = try await Api.chatFiles(chatID: chatID)
                await MainActor.run { files = list; loading = false }
            } catch {
                await MainActor.run { loading = false; self.error = error.localizedDescription }
            }
        }
    }
}

// MARK: - 转发

struct ForwardSheet: View {
    let message: Message
    @EnvironmentObject private var store: Store
    @Environment(\.presentationMode) private var presentation
    @Environment(\.m3) private var m

    @State private var selected: Set<Int> = []
    @State private var sending = false
    @State private var merge = true

    var body: some View {
        NavigationView {
            VStack(spacing: 0) {
                ScrollView {
                    LazyVStack(spacing: 6) {
                        ForEach(store.dialogs) { dialog in
                            Button {
                                if selected.contains(dialog.chatID) {
                                    selected.remove(dialog.chatID)
                                } else {
                                    selected.insert(dialog.chatID)
                                }
                            } label: {
                                HStack(spacing: 12) {
                                    Avatar(title: dialog.initials, tint: dialog.tint, size: 42, url: dialog.avatar)
                                    Text(dialog.displayTitle)
                                        .font(.system(size: 14.5, weight: .medium))
                                        .foregroundColor(m.onSurface)
                                    Spacer()
                                    Image(systemName: selected.contains(dialog.chatID) ? "checkmark.circle.fill" : "circle")
                                        .foregroundColor(selected.contains(dialog.chatID) ? m.primary : m.outline)
                                }
                                .padding(.horizontal, 13)
                                .padding(.vertical, 9)
                                .background(selected.contains(dialog.chatID) ? m.primaryContainer.opacity(0.5) : Color.clear)
                                .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                            }
                            .buttonStyle(PressStyle())
                        }
                    }
                    .padding(14)
                }

                VStack(spacing: 12) {
                    Toggle(isOn: $merge) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("合并为聊天记录")
                                .font(.system(size: 13.5, weight: .medium))
                                .foregroundColor(m.onSurface)
                            Text("收件人看到一张聊天记录卡片，点开是完整内容")
                                .font(.system(size: 10.5))
                                .foregroundColor(m.onSurfaceVariant)
                        }
                    }
                    .accentColor(m.primary)

                    M3Button(title: sending ? "发送中…" : "转发到 \(selected.count) 个会话",
                             icon: "arrowshape.turn.up.right", fullWidth: true,
                             enabled: !selected.isEmpty && !sending) { send() }
                }
                .padding(16)
            }
            .background(m.surface.ignoresSafeArea())
            .navigationBarTitle("转发", displayMode: .inline)
            .navigationBarItems(leading: Button("取消") { presentation.wrappedValue.dismiss() })
        }
    }

    private func send() {
        sending = true
        Task {
            var count = 0
            if merge {
                let title = store.title(for: message.chatID, fallback: "聊天记录")
                let bundle = ForwardBundle.make(title: title, from: [message], me: store.me)
                count = (try? await Api.forwardMerged(bundle: bundle, to: Array(selected))) ?? 0
            } else {
                count = (try? await Api.forward(message, to: Array(selected))) ?? 0
            }
            await MainActor.run {
                sending = false
                store.show("已转发到 \(count) 个会话")
                presentation.wrappedValue.dismiss()
            }
        }
    }
}
