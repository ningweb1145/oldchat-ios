//
//  Noise12.swift
//  和服务端一致的 Noise_NK_25519_ChaChaPoly_SHA256（prologue `ocnext-v3`）。
//  报文结构：26 字节头 + 密文 + 16 字节 tag，头部本身作为 AAD。
//  与主分支唯一的区别：加密原语换成纯 Swift 实现，调用方式改成同步。
//

import Foundation

enum Noise12 {

    enum Kind: UInt8 {
        case data = 0
        case handshake1 = 1
        case handshake2 = 2
        case ticketResume = 3
    }

    struct Keys {
        let keyID: Int
        let serverPub: Data
    }

    struct Session {
        let keyID: Int
        let sid: Data
        let c2s: Data
        let s2c: Data
        let ticket: Data
        let expiresAt: Date
        let rekeyAt: Date
        var counter: UInt64
        let base: URL
    }

    enum Failure: LocalizedError {
        case keys(String)
        case handshake(String)
        case crypto(String)

        var errorDescription: String? {
            switch self {
            case .keys(let m): return "获取服务器公钥失败：\(m)"
            case .handshake(let m): return "加密握手失败：\(m)"
            case .crypto(let m): return "解密失败：\(m)"
            }
        }
    }

    static let prologue = Data("ocnext-v3".utf8)
    private static let protocolName = Data("Noise_NK_25519_ChaChaPoly_SHA256".utf8)

    // MARK: - 基础件

    static func hkdf2(salt: Data, ikm: Data) -> (Data, Data) {
        Crypto12.hkdf2(salt: salt, ikm: ikm)
    }

    static func mix(_ h: Data, _ input: Data) -> Data {
        Crypto12.sha256(h + input)
    }

    /// 12 字节 nonce：前 4 字节 0，后 8 字节是 counter 的小端
    static func nonce(_ counter: UInt64) -> Data {
        var bytes = Data([0, 0, 0, 0])
        var value = counter.littleEndian
        withUnsafeBytes(of: &value) { bytes.append(contentsOf: $0) }
        return bytes
    }

    static func header(_ kind: Kind, keyID: Int, sid: Data, counter: UInt64) -> Data {
        var out = Data([1, (kind.rawValue << 6) | UInt8(keyID & 0x3F)])
        out.append(sid)
        if sid.count < 16 {
            out.append(Data(repeating: 0, count: 16 - sid.count))
        }
        var big = counter.bigEndian
        withUnsafeBytes(of: &big) { out.append(contentsOf: $0) }
        return out
    }

    static func seal(_ key: Data, counter: UInt64, plain: Data, aad: Data) -> Data {
        AEAD12.seal(key: key, nonce: nonce(counter), plain: plain, aad: aad)
    }

    static func open(_ key: Data, counter: UInt64, blob: Data, aad: Data) throws -> Data {
        guard blob.count > 16 else { throw Failure.crypto("报文太短（\(blob.count) 字节）") }
        guard let plain = AEAD12.open(key: key, nonce: nonce(counter), sealed: blob, aad: aad) else {
            throw Failure.crypto("校验失败（counter=\(counter)，\(blob.count) 字节）——通常是加密会话已失效")
        }
        return plain
    }

    /// counter 起点：((毫秒 × 1000) & 2^48) << 16
    static func counterStart() -> UInt64 {
        let ms = UInt64(Date().timeIntervalSince1970 * 1000)
        return (ms &* 1000 & 0x0000_FFFF_FFFF_FFFF) << 16
    }

    // MARK: - 公钥

    static func fetchKeys(base: URL) throws -> Keys {
        if let data = try? HTTP12.get(base.appendingPathComponent("v3/keys")),
           let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
           let list = obj["keys"] as? [[String: Any]] {
            let sorted = list.sorted { (($0["active"] as? Bool) ?? false) && !(($1["active"] as? Bool) ?? false) }
            if let first = sorted.first,
               let hex = first["public_hex"] as? String,
               let pub = Data(hexString: hex) {
                let keyID = (first["key_id"] as? NSNumber)?.intValue ?? 1
                Prefs.cacheKeys(keyID: keyID, hex: hex)
                return Keys(keyID: keyID, serverPub: pub)
            }
        }
        if let cached = Prefs.cachedKeys() { return cached }
        throw Failure.keys("服务端没有返回可用的 key")
    }

    // MARK: - 握手

    static func handshake(base: URL) throws -> Session {
        let keys = try fetchKeys(base: base)
        guard keys.serverPub.count == 32 else { throw Failure.handshake("公钥长度不是 32") }

        var h = protocolName.count > 32
            ? mix(Data(), protocolName)
            : protocolName + Data(repeating: 0, count: 32 - protocolName.count)
        var ck = h
        h = mix(h, prologue)
        h = mix(h, keys.serverPub)

        // 生成临时密钥对
        // 系统随机源，等价于 SecRandomCopyBytes，且不依赖 Security 框架
        let ephPriv = Data((0..<32).map { _ in UInt8.random(in: 0...255) })
        let epub = Data(X25519_12.publicKey(privateKey: ephPriv))
        h = mix(h, epub)

        let dh = Data(X25519_12.agree(privateKey: ephPriv, publicKey: keys.serverPub))
        let step1 = hkdf2(salt: ck, ikm: dh)
        ck = step1.0
        let k = step1.1

        let hello = Data("{\"client\":\"ocnext-android\"}".utf8)
        let ct = seal(k, counter: 0, plain: hello, aad: h)
        h = mix(h, ct)

        var frame = header(.handshake1, keyID: keys.keyID, sid: Data(), counter: 0)
        frame.append(epub)
        frame.append(ct)

        let resp = try HTTP12.post(base.appendingPathComponent("v3/rpc"),
                                   body: frame, contentType: "application/octet-stream")
        guard resp.count > 74, resp[0] == 1, (resp[1] >> 6) == 2 else {
            let hint = resp.isEmpty ? "空响应" : "\(resp.count) 字节：\(previewText(resp, limit: 120))"
            throw Failure.handshake("不是握手响应帧（\(hint)）")
        }

        let sid = resp.subdata(in: 2..<18)
        let body = resp.subdata(in: 26..<resp.count)
        let serverEph = body.prefix(32)
        h = mix(h, serverEph)

        let dh2 = Data(X25519_12.agree(privateKey: ephPriv, publicKey: Data(serverEph)))
        let step2 = hkdf2(salt: ck, ikm: dh2)
        ck = step2.0
        let k2 = step2.1

        let sealed = Data(body.dropFirst(32))
        let plain = try open(k2, counter: 0, blob: sealed, aad: h)
        h = mix(h, sealed)

        let obj = (try? JSONSerialization.jsonObject(with: plain)) as? [String: Any] ?? [:]
        let ticket = Data(base64Encoded: obj["ticket"] as? String ?? "") ?? Data()
        let expires = (obj["expires_at"] as? NSNumber)?.doubleValue ?? 0
        let rekey = (obj["rekey_at"] as? NSNumber)?.doubleValue ?? expires

        let pair = hkdf2(salt: ck, ikm: Data())
        return Session(keyID: keys.keyID,
                       sid: sid,
                       c2s: pair.0,
                       s2c: pair.1,
                       ticket: ticket,
                       expiresAt: Date(timeIntervalSince1970: expires / 1000),
                       rekeyAt: Date(timeIntervalSince1970: rekey / 1000),
                       counter: counterStart(),
                       base: base)
    }

    // MARK: - 数据帧

    static func sealJSON(_ json: Data, session: inout Session, resume: Bool) -> Data {
        session.counter += 1
        let counter = session.counter
        let kind: Kind = (resume && !session.ticket.isEmpty) ? .ticketResume : .data
        var head = header(kind, keyID: session.keyID, sid: session.sid, counter: counter)
        if kind == .ticketResume {
            let len = UInt16(min(session.ticket.count, 0xFFFF))
            head.append(UInt8((len >> 8) & 0xFF))
            head.append(UInt8(len & 0xFF))
            head.append(session.ticket.prefix(Int(len)))
        }
        let body = seal(session.c2s, counter: counter, plain: json, aad: head)
        return head + body
    }

    static func openServerFrame(_ frame: Data, session: Session) throws -> Data {
        guard frame.count > 42, frame[0] == 1, (frame[1] >> 6) == 0 else {
            var hint = "\(frame.count) 字节"
            if frame.isEmpty {
                hint = "空响应"
            } else if frame[0] == 0x7B || frame[0] == 0x3C {
                hint = "明文：\(previewText(frame, limit: 120))"
            } else {
                hint = "\(frame.count) 字节，开头 \(frame.prefix(6).hexString)"
            }
            throw Failure.crypto("服务端帧格式异常（\(hint)）")
        }
        var counter: UInt64 = 0
        for i in 18..<26 { counter = (counter << 8) | UInt64(frame[i]) }
        return try open(session.s2c, counter: counter, blob: Data(frame.dropFirst(26)),
                        aad: Data(frame.prefix(26)))
    }
}

// MARK: - 小工具

extension Data {
    init?(hexString: String) {
        let clean = hexString.trimmingCharacters(in: .whitespacesAndNewlines)
        guard clean.count % 2 == 0 else { return nil }
        var out = Data(capacity: clean.count / 2)
        var index = clean.startIndex
        while index < clean.endIndex {
            let next = clean.index(index, offsetBy: 2)
            guard let byte = UInt8(clean[index..<next], radix: 16) else { return nil }
            out.append(byte)
            index = next
        }
        self = out
    }

    var hexString: String {
        map { String(format: "%02x", $0) }.joined()
    }
}
