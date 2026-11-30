import Foundation
import UIKit

/// 本地缓存分区。设置页按这个粒度展示占用、分别清理。
enum CacheKind: String, CaseIterable, Identifiable {
    case messages
    case media
    case temp
    case themes

    var id: String { rawValue }

    var title: String {
        switch self {
        case .messages: return "聊天记录"
        case .media:    return "图片与网络缓存"
        case .temp:     return "临时文件"
        case .themes:   return "主题包"
        }
    }

    var icon: String {
        switch self {
        case .messages: return "bubble.left.and.bubble.right"
        case .media:    return "photo.on.rectangle"
        case .temp:     return "folder.badge.minus"
        case .themes:   return "paintpalette"
        }
    }

    var hint: String {
        switch self {
        case .messages: return "会话消息的本机副本"
        case .media:    return "头像、图片、签名地址"
        case .temp:     return "语音、下载文件的中间产物"
        case .themes:   return "已下载的主题安装包"
        }
    }
}

struct CacheSlice: Identifiable {
    let kind: CacheKind
    var bytes: Int64
    var id: String { kind.id }
}

enum ByteText {
    static func of(_ bytes: Int64) -> String {
        if bytes <= 0 { return "0 KB" }
        let f = ByteCountFormatter()
        f.countStyle = .file
        return f.string(fromByteCount: bytes)
    }
}

/// 缓存体量统计与清理。
///
/// 分四块：聊天记录（Application Support/oc_messages）、图片与网络缓存
/// （URLCache 磁盘/内存 + 解码后的图片 + 签名地址表）、临时目录、Documents/Themes。
/// 统计全部放到后台线程，设置页不会因为目录里有几千个小文件而卡住。
enum CacheCleaner {

    // MARK: - 目录

    /// 只统计当前账号的子目录（消息缓存按 uid 分开放）
    static var messageDir: URL? {
        guard let base = FileManager.default.urls(for: .applicationSupportDirectory,
                                                  in: .userDomainMask).first else { return nil }
        let scope = Prefs.uid > 0 ? "u\(Prefs.uid)" : "guest"
        return base.appendingPathComponent("oc_messages", isDirectory: true)
            .appendingPathComponent(scope, isDirectory: true)
    }

    static var themeDir: URL? {
        guard let base = FileManager.default.urls(for: .documentDirectory,
                                                  in: .userDomainMask).first else { return nil }
        return base.appendingPathComponent("Themes", isDirectory: true)
    }

    /// 临时目录：语音的 m4a、另存的文件都堆在这儿，系统也会往里面丢东西
    static var tempDir: URL { FileManager.default.temporaryDirectory }

    // MARK: - 统计

    /// 逐块统计当前占用
    static func snapshot() async -> [CacheSlice] {
        await withCheckedContinuation { (cont: CheckedContinuation<[CacheSlice], Never>) in
            DispatchQueue.global(qos: .utility).async {
                var out: [CacheSlice] = []
                for kind in CacheKind.allCases {
                    out.append(CacheSlice(kind: kind, bytes: size(of: kind)))
                }
                cont.resume(returning: out)
            }
        }
    }

    static func total(_ slices: [CacheSlice]) -> Int64 {
        slices.reduce(0) { $0 + $1.bytes }
    }

    private static func size(of kind: CacheKind) -> Int64 {
        switch kind {
        case .messages:
            guard let dir = messageDir else { return 0 }
            return folderSize(dir)
        case .media:
            let disk = Int64(URLCache.shared.currentDiskUsage)
            let mem = Int64(URLCache.shared.currentMemoryUsage)
            let decoded = Int64(ImageCache.shared.memoryBytes)
            return max(0, disk) + max(0, mem) + max(0, decoded)
        case .temp:
            return folderSize(tempDir)
        case .themes:
            guard let dir = themeDir else { return 0 }
            return folderSize(dir)
        }
    }

    private static func folderSize(_ url: URL) -> Int64 {
        let keys: [URLResourceKey] = [.isRegularFileKey, .totalFileAllocatedSizeKey, .fileAllocatedSizeKey]
        guard let e = FileManager.default.enumerator(at: url,
                                                     includingPropertiesForKeys: keys,
                                                     options: [.skipsHiddenFiles]) else { return 0 }
        var total: Int64 = 0
        for case let f as URL in e {
            guard let v = try? f.resourceValues(forKeys: Set(keys)), v.isRegularFile == true else { continue }
            total += Int64(v.totalFileAllocatedSize ?? v.fileAllocatedSize ?? 0)
        }
        return total
    }

    // MARK: - 清理

    /// 清理指定分区，返回实际释放的字节数
    @discardableResult
    static func clear(_ kinds: Set<CacheKind>) async -> Int64 {
        let before = await snapshot().filter { kinds.contains($0.kind) }.reduce(0) { $0 + $1.bytes }
        await withCheckedContinuation { (cont: CheckedContinuation<Void, Never>) in
            DispatchQueue.global(qos: .userInitiated).async {
                for kind in kinds {
                    wipe(kind)
                }
                cont.resume()
            }
        }
        let after = await snapshot().filter { kinds.contains($0.kind) }.reduce(0) { $0 + $1.bytes }
        return max(0, before - after)
    }

    private static func wipe(_ kind: CacheKind) {
        switch kind {
        case .messages:
            MessageCache.clearAll()
        case .media:
            URLCache.shared.removeAllCachedResponses()
            ImageCache.shared.clear()
            // 签名地址 9 分钟左右就过期，顺手也丢掉，免得清完还指着已经删掉的缓存
            MediaResolver.shared.clear()
            MediaLinkCache.shared.clear()
        case .temp:
            removeChildren(of: tempDir, skipRecent: 60)
        case .themes:
            if let dir = themeDir { removeChildren(of: dir, skipRecent: 0) }
        }
    }

    /// 删目录下的内容但保留目录本身。`skipRecent` 秒内改过的文件不动，
    /// 免得把正在录的语音、正在播放的音频删掉。
    private static func removeChildren(of dir: URL, skipRecent: TimeInterval) {
        let fm = FileManager.default
        let items = (try? fm.contentsOfDirectory(at: dir,
                                                 includingPropertiesForKeys: [.contentModificationDateKey],
                                                 options: [.skipsHiddenFiles])) ?? []
        let now = Date()
        for url in items {
            if skipRecent > 0,
               let date = (try? url.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate,
               now.timeIntervalSince(date) < skipRecent {
                continue
            }
            try? fm.removeItem(at: url)
        }
    }
}
