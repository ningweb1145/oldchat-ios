import Foundation

/// 服务端返回的 JSON 有两处不固定：
/// 1. 数字有时是 JSON number、有时是字符串（`uid`、`seq` 在老版本里就是字符串）
/// 2. 布尔有时是 0/1
/// 这里统一收口，避免某个字段类型一变就整条数据解析成 0。
func jsonInt(_ value: Any?) -> Int? {
    switch value {
    case let n as NSNumber: return n.intValue
    case let s as String: return Int(s.trimmingCharacters(in: .whitespaces))
    case let b as Bool: return b ? 1 : 0
    default: return nil
    }
}

func jsonDouble(_ value: Any?) -> Double? {
    switch value {
    case let n as NSNumber: return n.doubleValue
    case let s as String: return Double(s.trimmingCharacters(in: .whitespaces))
    default: return nil
    }
}

func jsonString(_ value: Any?) -> String {
    switch value {
    case let s as String: return s
    case let n as NSNumber: return n.stringValue
    default: return ""
    }
}

func jsonBool(_ value: Any?) -> Bool? {
    switch value {
    case let b as Bool: return b
    case let n as NSNumber: return n.intValue != 0
    case let s as String: return s == "true" || s == "1"
    default: return nil
    }
}

extension Dictionary where Key == String, Value == Any {
    func i(_ key: String) -> Int { jsonInt(self[key]) ?? 0 }
    func d(_ key: String) -> Double { jsonDouble(self[key]) ?? 0 }
    func s(_ key: String) -> String { jsonString(self[key]) }
    func b(_ key: String) -> Bool { jsonBool(self[key]) ?? false }
    func o(_ key: String) -> [String: Any]? { self[key] as? [String: Any] }
    func arr(_ key: String) -> [[String: Any]] { self[key] as? [[String: Any]] ?? [] }
    /// 取第一个存在的键，服务端老字段/新字段并存时用
    func firstString(_ keys: String...) -> String {
        for k in keys {
            let v = jsonString(self[k])
            if !v.isEmpty { return v }
        }
        return ""
    }
    func firstInt(_ keys: String...) -> Int {
        for k in keys {
            if let v = jsonInt(self[k]) { return v }
        }
        return 0
    }
}

/// 把一段明文压成一行便于展示：去掉换行、超过长度截断
func previewText(_ data: Data, limit: Int = 180) -> String {
    let text = String(data: data, encoding: .utf8) ?? ""
    let clean = text
        .replacingOccurrences(of: "\r", with: " ")
        .replacingOccurrences(of: "\n", with: " ")
        .trimmingCharacters(in: .whitespacesAndNewlines)
    if clean.isEmpty { return "（非文本内容 · \(data.count) 字节）" }
    return clean.count > limit ? String(clean.prefix(limit)) + "…" : clean
}

/// 最近若干次线上往返的摘要：出了「格式异常」这类问题时，
/// 用户能在设置里直接看到服务端到底回了什么，不用连电脑抓包。
final class WireLog {
    static let shared = WireLog()

    private let lock = NSLock()
    private var lines: [String] = []

    private init() {}

    func add(_ line: String) {
        lock.lock()
        let stamp = Self.clock.string(from: Date())
        lines.append("[\(stamp)] \(line)")
        if lines.count > 40 { lines.removeFirst(lines.count - 40) }
        lock.unlock()
    }

    var snapshot: [String] {
        lock.lock()
        defer { lock.unlock() }
        return lines
    }

    func clear() {
        lock.lock()
        lines.removeAll()
        lock.unlock()
    }

    private static let clock: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat = "HH:mm:ss"
        return f
    }()
}
