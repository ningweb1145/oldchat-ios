//
//  Personal12.swift
//  本机图片仓库：主页背景、收藏的表情。iOS 12 版（不依赖 SwiftUI）。
//  图片一律落地成文件，索引里只存文件名，不存远程链接。
//

import Foundation
import UIKit
import CoreImage

enum Personal12 {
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
    /// 预先高斯模糊过的一张，列表直接用，省得每帧实时模糊
    static var blurURL: URL { root.appendingPathComponent("home_blur.jpg") }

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

    /// 离屏高斯模糊（老设备上一千像素的图几十毫秒）
    static func blur(_ image: UIImage, radius: CGFloat) -> UIImage? {
        guard let input = CIImage(image: image) else { return nil }
        guard let filter = CIFilter(name: "CIGaussianBlur") else { return nil }
        filter.setValue(input.clampedToExtent(), forKey: kCIInputImageKey)
        filter.setValue(radius, forKey: kCIInputRadiusKey)
        guard let output = filter.outputImage else { return nil }
        let context = CIContext(options: [.useSoftwareRenderer: false])
        guard let cg = context.createCGImage(output, from: input.extent) else { return nil }
        return UIImage(cgImage: cg, scale: image.scale, orientation: image.imageOrientation)
    }

    static func size(of url: URL) -> Int {
        ((try? FileManager.default.attributesOfItem(atPath: url.path))?[.size] as? Int) ?? 0
    }

    static func totalBytes() -> Int {
        var total = size(of: homeURL) + size(of: blurURL) + size(of: indexURL)
        if let list = try? FileManager.default.contentsOfDirectory(at: emojiDir,
                                                                   includingPropertiesForKeys: nil,
                                                                   options: []) {
            for f in list { total += size(of: f) }
        }
        return total
    }
}

extension Notification.Name {
    /// 主页背景换图/移除后广播，会话列表与设置页据此刷新
    static let oc12HomeBackgroundChanged = Notification.Name("oc12.home.background")
}

// MARK: - 主页背景

final class HomeBackground12 {
    static let shared = HomeBackground12()

    private(set) var image: UIImage?
    /// 列表用的模糊版；没有单独模糊图时退回原图
    private(set) var blurred: UIImage?

    /// 0…0.6，压在模糊层上的底色浓度
    var dim: CGFloat {
        didSet { UserDefaults.standard.set(Double(dim), forKey: "oc12.home.dim") }
    }

    private init() {
        let saved = UserDefaults.standard.object(forKey: "oc12.home.dim") as? Double
        dim = CGFloat(saved ?? 0.20)
        reload()
    }

    var enabled: Bool { image != nil }

    func reload() {
        image = Personal12.hasHome() ? UIImage(contentsOfFile: Personal12.homeURL.path) : nil
        blurred = UIImage(contentsOfFile: Personal12.blurURL.path) ?? image
    }

    /// 存像素，不存相册地址。缩放、压 JPEG、做模糊图都在后台，老机器上不会卡住界面
    func save(_ picked: UIImage, completion: @escaping (Bool) -> Void) {
        DispatchQueue.global(qos: .userInitiated).async {
            let img = picked.oc12Scaled(maxSide: 1800)
            guard let data = img.jpegData(compressionQuality: 0.9) else {
                DispatchQueue.main.async { completion(false) }
                return
            }
            do {
                try data.write(to: Personal12.homeURL, options: .atomic)
            } catch {
                DispatchQueue.main.async { completion(false) }
                return
            }
            let full = UIImage(data: data) ?? img
            // 顺手做一张模糊图，列表滚动时不用实时模糊
            let small = Personal12.blur(img, radius: 22)
            if let small = small, let blurData = small.jpegData(compressionQuality: 0.82) {
                try? blurData.write(to: Personal12.blurURL, options: .atomic)
            }
            DispatchQueue.main.async {
                self.image = full
                self.blurred = small ?? full
                NotificationCenter.default.post(name: .oc12HomeBackgroundChanged, object: nil)
                completion(true)
            }
        }
    }

    func clear() {
        try? FileManager.default.removeItem(at: Personal12.homeURL)
        try? FileManager.default.removeItem(at: Personal12.blurURL)
        image = nil
        blurred = nil
        NotificationCenter.default.post(name: .oc12HomeBackgroundChanged, object: nil)
    }
}

// MARK: - 收藏的表情

struct SavedEmoji12: Codable, Identifiable, Equatable {
    var id: String
    var name: String
    var mediaID: Int
    var remote: String
    var file: String
    var addedAt: Double
    var fromPlaza: Bool

    var fileURL: URL { Personal12.emojiDir.appendingPathComponent(file) }
}

final class EmojiBook12 {
    static let shared = EmojiBook12()

    private(set) var items: [SavedEmoji12] = []
    private let cache = NSCache<NSString, UIImage>()

    private init() {
        load()
    }

    func image(for emoji: SavedEmoji12) -> UIImage? {
        if let hit = cache.object(forKey: emoji.id as NSString) { return hit }
        guard let img = UIImage(contentsOfFile: emoji.fileURL.path) else { return nil }
        cache.setObject(img, forKey: emoji.id as NSString)
        return img
    }

    func isSaved(mediaID: Int, remote: String) -> Bool {
        saved(mediaID: mediaID, remote: remote) != nil
    }

    func saved(mediaID: Int, remote: String) -> SavedEmoji12? {
        items.first { e in
            (mediaID > 0 && e.mediaID == mediaID) || (!remote.isEmpty && e.remote == remote)
        }
    }

    /// 主线程调用
    @discardableResult
    func add(image picked: UIImage, name: String = "", mediaID: Int = 0,
             remote: String = "", fromPlaza: Bool = false) -> SavedEmoji12? {
        let img = picked.oc12Scaled(maxSide: 480)
        let id = UUID().uuidString
        var ext = "png"
        var data = img.pngData()
        if data == nil {
            ext = "jpg"
            data = img.jpegData(compressionQuality: 0.92)
        }
        guard let body = data else { return nil }
        let file = "\(id).\(ext)"
        do {
            try body.write(to: Personal12.emojiDir.appendingPathComponent(file), options: .atomic)
        } catch {
            return nil
        }
        let item = SavedEmoji12(id: id,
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

    /// 把广场里的图拉下来（阻塞，放后台队列跑），拿到 UIImage 后再回主线程 add
    func fetchPlazaImage(_ item: EmojiItem) -> UIImage? {
        var link = item.url.trimmingCharacters(in: .whitespacesAndNewlines)
        if link.isEmpty, item.mediaID > 0 {
            link = MediaResolver.shared.resolve(MediaRef.build(scope: 0, mediaID: item.mediaID))
        }
        guard !link.isEmpty, let url = URL(string: link) else { return nil }

        var result: UIImage?
        let sem = DispatchSemaphore(value: 0)
        var req = URLRequest(url: url)
        req.timeoutInterval = 20
        URLSession.shared.dataTask(with: req) { data, _, _ in
            if let data = data { result = UIImage(data: data) }
            sem.signal()
        }.resume()
        _ = sem.wait(timeout: .now() + 25)
        return result
    }

    func remove(_ emoji: SavedEmoji12) {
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

    private func load() {
        guard let data = try? Data(contentsOf: Personal12.indexURL),
              let list = try? JSONDecoder().decode([SavedEmoji12].self, from: data) else { return }
        items = list.filter { FileManager.default.fileExists(atPath: $0.fileURL.path) }
    }

    private func persist() {
        guard let data = try? JSONEncoder().encode(items) else { return }
        try? data.write(to: Personal12.indexURL, options: .atomic)
    }
}

// MARK: - 表情标记

enum StickerMarks12 {
    private static let key = "oc12.sticker.ids"
    private static var cache: Set<Int>?

    static func has(_ mediaID: Int) -> Bool {
        guard mediaID > 0 else { return false }
        if let cache = cache { return cache.contains(mediaID) }
        let set = Set(UserDefaults.standard.array(forKey: key) as? [Int] ?? [])
        cache = set
        return set.contains(mediaID)
    }

    static func mark(_ mediaID: Int) {
        guard mediaID > 0 else { return }
        var set = cache ?? Set(UserDefaults.standard.array(forKey: key) as? [Int] ?? [])
        guard !set.contains(mediaID) else { return }
        set.insert(mediaID)
        UserDefaults.standard.set(Array(set.suffix(800)), forKey: key)
        cache = set
    }
}
