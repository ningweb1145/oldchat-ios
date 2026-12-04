import Foundation
import Combine
import UIKit

// MARK: - 本机图片仓库

/// 主页背景、自己收藏的表情，全部落地成文件，只存路径不存远程链接。
/// 目录：Application Support/Personal/
///   home.jpg        主页背景（已等比缩到 1800px 以内）
///   emojis.json     表情索引
///   Emoji/<id>.png  表情本体（PNG 保留透明边）
enum PersonalStore {
    static var root: URL {
        let fm = FileManager.default
        let base = fm.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? fm.temporaryDirectory
        let dir = base.appendingPathComponent("Personal", isDirectory: true)
        if !fm.fileExists(atPath: dir.path) {
            try? fm.createDirectory(at: dir, withIntermediateDirectories: true, attributes: nil)
        }
        return dir
    }

    static var homeURL: URL { root.appendingPathComponent("home.jpg") }

    static var emojiDir: URL {
        let dir = root.appendingPathComponent("Emoji", isDirectory: true)
        if !FileManager.default.fileExists(atPath: dir.path) {
            try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true,
                                                     attributes: nil)
        }
        return dir
    }

    static var indexURL: URL { root.appendingPathComponent("emojis.json") }

    static func hasHome() -> Bool {
        FileManager.default.fileExists(atPath: homeURL.path)
    }

    static func size(of url: URL) -> Int {
        (try? FileManager.default.attributesOfItem(atPath: url.path)[.size] as? Int) ?? 0
    }

    /// 缓存清理用：把本机图片一起算进去（返回字节数）
    static func totalBytes() -> Int {
        var total = size(of: homeURL)
        if let list = try? FileManager.default.contentsOfDirectory(at: emojiDir,
                                                                   includingPropertiesForKeys: nil,
                                                                   options: []) {
            for f in list { total += size(of: f) }
        }
        total += size(of: indexURL)
        return total
    }
}

// MARK: - 缩放

enum ImageScale {
    /// 等比缩到最长边不超过 maxSide；顺便把 EXIF 方向烤进像素，避免存下来是歪的
    static func fit(_ image: UIImage, maxSide: CGFloat) -> UIImage {
        let w = image.size.width, h = image.size.height
        guard w > 1, h > 1 else { return image }
        let longest = max(w, h)
        let ratio = longest > maxSide ? maxSide / longest : 1
        // 已经很小、方向也正常，就不重画了
        if ratio >= 1, image.imageOrientation == .up { return image }
        let target = CGSize(width: max(1, floor(w * ratio)), height: max(1, floor(h * ratio)))
        let format = UIGraphicsImageRendererFormat.default()
        format.scale = 1
        format.opaque = false
        return UIGraphicsImageRenderer(size: target, format: format).image { _ in
            image.draw(in: CGRect(origin: .zero, size: target))
        }
    }
}

// MARK: - 主页背景

final class HomeBackground: ObservableObject {
    static let shared = HomeBackground()

    @Published private(set) var image: UIImage?

    /// 0…24，模糊半径
    @Published var blur: Double {
        didSet { UserDefaults.standard.set(blur, forKey: "oc.home.blur") }
    }

    /// 0…0.6，底色遮罩浓度
    @Published var scrim: Double {
        didSet { UserDefaults.standard.set(scrim, forKey: "oc.home.scrim") }
    }

    private init() {
        let d = UserDefaults.standard
        blur = d.object(forKey: "oc.home.blur") as? Double ?? 14
        scrim = d.object(forKey: "oc.home.scrim") as? Double ?? 0.18
        reload()
    }

    var enabled: Bool { image != nil }

    func reload() {
        guard PersonalStore.hasHome() else { image = nil; return }
        image = UIImage(contentsOfFile: PersonalStore.homeURL.path)
    }

    /// 存的是像素本身，不是相册里的地址（相册可能被清理、iCloud 也可能离线）
    @discardableResult
    func save(_ picked: UIImage) -> Bool {
        let img = ImageScale.fit(picked, maxSide: 1800)
        guard let data = img.jpegData(compressionQuality: 0.9) else { return false }
        do {
            try data.write(to: PersonalStore.homeURL, options: .atomic)
        } catch {
            return false
        }
        image = UIImage(data: data) ?? img
        return true
    }

    func clear() {
        try? FileManager.default.removeItem(at: PersonalStore.homeURL)
        image = nil
    }
}

// MARK: - 表情标记

/// 服务端有的版本会把图片消息的 body 吃掉，只剩 media_id。
/// 自己发出去的表情在这里记一笔，重新拉历史时也还能按贴纸渲染。
enum StickerMarks {
    private static let key = "oc.sticker.ids"
    private static let lock = NSLock()
    private static var cache: Set<Int>?

    private static func load() -> Set<Int> {
        if let cache { return cache }
        let list = UserDefaults.standard.array(forKey: key) as? [Int] ?? []
        let set = Set(list)
        cache = set
        return set
    }

    static func has(_ mediaID: Int) -> Bool {
        guard mediaID > 0 else { return false }
        lock.lock(); defer { lock.unlock() }
        return load().contains(mediaID)
    }

    static func mark(_ mediaID: Int) {
        guard mediaID > 0 else { return }
        lock.lock(); defer { lock.unlock() }
        var set = load()
        guard !set.contains(mediaID) else { return }
        set.insert(mediaID)
        // 只留最近 800 条，防止 UserDefaults 无限增长
        var list = Array(set)
        if list.count > 800 { list = Array(list.suffix(800)) }
        UserDefaults.standard.set(list, forKey: key)
        cache = Set(list)
    }
}

// MARK: - 收藏的表情

struct SavedEmoji: Codable, Identifiable, Equatable {
    var id: String
    var name: String
    /// 发出去用；为 0 表示还没上传成功，发送时再补
    var mediaID: Int
    /// 来源地址（广场里的原始地址），只作去重与排查用，界面一律读本地文件
    var remote: String
    var file: String
    var addedAt: Double
    var fromPlaza: Bool

    var fileURL: URL { PersonalStore.emojiDir.appendingPathComponent(file) }
}

final class EmojiBook: ObservableObject {
    static let shared = EmojiBook()

    @Published private(set) var items: [SavedEmoji] = []

    private let cache = NSCache<NSString, UIImage>()
    private let lock = NSLock()

    private init() {
        load()
    }

    // MARK: 读

    func image(for emoji: SavedEmoji) -> UIImage? {
        if let hit = cache.object(forKey: emoji.id as NSString) { return hit }
        guard let img = UIImage(contentsOfFile: emoji.fileURL.path) else { return nil }
        cache.setObject(img, forKey: emoji.id as NSString)
        return img
    }

    func isSaved(mediaID: Int, remote: String) -> Bool {
        items.contains { e in
            (mediaID > 0 && e.mediaID == mediaID) || (!remote.isEmpty && e.remote == remote)
        }
    }

    func saved(mediaID: Int, remote: String) -> SavedEmoji? {
        items.first { e in
            (mediaID > 0 && e.mediaID == mediaID) || (!remote.isEmpty && e.remote == remote)
        }
    }

    var totalBytes: Int {
        items.reduce(0) { $0 + PersonalStore.size(of: $1.fileURL) }
    }

    // MARK: 写

    /// 从相册选一张：缩到 480px、存 PNG（保留透明边），立刻入列表。
    @discardableResult
    func add(image picked: UIImage, name: String = "", mediaID: Int = 0,
             remote: String = "", fromPlaza: Bool = false) -> SavedEmoji? {
        let img = ImageScale.fit(picked, maxSide: 480)
        let id = UUID().uuidString
        var ext = "png"
        var data = img.pngData()
        if data == nil {
            ext = "jpg"
            data = img.jpegData(compressionQuality: 0.92)
        }
        guard let body = data else { return nil }
        let file = "\(id).\(ext)"
        let url = PersonalStore.emojiDir.appendingPathComponent(file)
        do {
            try body.write(to: url, options: .atomic)
        } catch {
            return nil
        }
        let item = SavedEmoji(id: id,
                              name: name.isEmpty ? "表情" : name,
                              mediaID: mediaID,
                              remote: remote,
                              file: file,
                              addedAt: Date().timeIntervalSince1970,
                              fromPlaza: fromPlaza)
        cache.setObject(img, forKey: id as NSString)
        items.insert(item, at: 0)
        persist()
        return item
    }

    /// 从表情广场收藏：现在就把图下下来，之后没网也能用。
    func addFromPlaza(_ item: EmojiItem) async throws -> SavedEmoji {
        if let hit = saved(mediaID: item.mediaID, remote: item.url) {
            return hit
        }
        var link = item.url.trimmingCharacters(in: .whitespacesAndNewlines)
        if link.isEmpty, item.mediaID > 0 {
            link = await MediaResolver.shared.resolve(MediaRef.build(scope: 0, mediaID: item.mediaID))
        }
        guard !link.isEmpty else { throw RpcError.malformed("这个表情没有可下载的地址") }
        guard let img = await ImageCache.shared.load(link) else {
            throw RpcError.malformed("图片下载失败，检查网络后重试")
        }
        guard let saved = add(image: img,
                              name: item.name,
                              mediaID: item.mediaID,
                              remote: item.url.isEmpty ? link : item.url,
                              fromPlaza: true) else {
            throw RpcError.malformed("保存到本机失败")
        }
        return saved
    }

    func remove(_ emoji: SavedEmoji) {
        try? FileManager.default.removeItem(at: emoji.fileURL)
        cache.removeObject(forKey: emoji.id as NSString)
        items.removeAll { $0.id == emoji.id }
        persist()
    }

    func updateMediaID(id: String, mediaID: Int) {
        guard mediaID > 0, let idx = items.firstIndex(where: { $0.id == id }),
              items[idx].mediaID != mediaID else { return }
        items[idx].mediaID = mediaID
        persist()
    }

    func rename(id: String, name: String) {
        let text = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty, let idx = items.firstIndex(where: { $0.id == id }) else { return }
        items[idx].name = text
        persist()
    }

    // MARK: 落盘

    private func load() {
        guard let data = try? Data(contentsOf: PersonalStore.indexURL),
              let list = try? JSONDecoder().decode([SavedEmoji].self, from: data) else { return }
        // 文件被系统清掉的那几条直接丢掉，免得列表里出现空白格
        items = list.filter { FileManager.default.fileExists(atPath: $0.fileURL.path) }
    }

    private func persist() {
        guard let data = try? JSONEncoder().encode(items) else { return }
        try? data.write(to: PersonalStore.indexURL, options: .atomic)
    }
}
