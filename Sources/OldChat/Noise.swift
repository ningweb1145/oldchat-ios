import Foundation
import CryptoKit

/// 旧聊 Next 的传输层：Noise_NK_25519_ChaChaPoly_SHA256，prologue `ocnext-v3`。
///
/// 报文结构（26 字节头 + 密文）：
///   0      u8   version = 1
///   1      u8   (type << 6) | key_id
///   2..17  16B  session_id（握手第一帧全 0）
///   18..25 u64  counter，大端
///   26..   n    ciphertext || tag(16)，头部本身作为 AAD
enum Noise {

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
        let host: String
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

    /// 只取两块输出的 HKDF：prk = HMAC(ck, ikm)，okm1/okm2 再各自 HMAC-prk
    static func hkdf2(salt: Data, ikm: Data) -> (Data, Data) {
        let prk = Data(HMAC<SHA256>.authenticationCode(for: ikm, using: SymmetricKey(data: salt)))
        let one = Data(HMAC<SHA256>.authenticationCode(for: Data([1]), using: SymmetricKey(data: prk)))
        let two = Data(HMAC<SHA256>.authenticationCode(for: one + Data([2]), using: SymmetricKey(data: prk)))
        return (one, two)
    }

    static func mix(_ h: Data, _ input: Data) -> Data {
        var sha = SHA256()
        sha.update(data: h)
        if !input.isEmpty { sha.update(data: input) }
        return Data(sha.finalize())
    }

    /// 12 字节 nonce：前 4 字节 0，后 8 字节是 counter 的小端
    static func nonce(_ counter: UInt64) -> ChaChaPoly.Nonce {
        var bytes = Data([0, 0, 0, 0])
        var value = counter.littleEndian
        withUnsafeBytes(of: &value) { bytes.append(contentsOf: $0) }
        return try! ChaChaPoly.Nonce(data: bytes)
    }

    static func header(_ kind: Kind, keyID: Int, sid: Data, counter: UInt64) -> Data {
        var out = Data([1, (kind.rawValue << 6) | UInt8(keyID & 0x3F)])
        if sid.count == 16 {
            out.append(sid)
        } else {
            out.append(sid)
            out.append(Data(repeating: 0, count: max(0, 16 - sid.count)))
        }
        var big = counter.bigEndian
        withUnsafeBytes(of: &big) { out.append(contentsOf: $0) }
        return out
    }

    static func seal(_ key: Data, counter: UInt64, plain: Data, aad: Data) throws -> Data {
        do {
            let box = try ChaChaPoly.seal(plain, using: SymmetricKey(data: key),
                                          nonce: nonce(counter), authenticating: aad)
            return box.ciphertext + box.tag
        } catch {
            throw Failure.crypto("\(error)")
        }
    }

    static func open(_ key: Data, counter: UInt64, blob: Data, aad: Data) throws -> Data {
        guard blob.count > 16 else { throw Failure.crypto("报文太短（\(blob.count) 字节）") }
        let split = blob.count - 16
        let box = try ChaChaPoly.SealedBox(nonce: nonce(counter),
                                           ciphertext: blob.prefix(split),
                                           tag: blob.suffix(16))
        do {
            return try ChaChaPoly.open(box, using: SymmetricKey(data: key), authenticating: aad)
        } catch {
            throw Failure.crypto("校验失败（counter=\(counter)，\(blob.count) 字节）——通常是加密会话已失效")
        }
    }

    /// counter 起点：((毫秒 × 1000) & 2^48) << 16，保证每次新会话都远大于上一次
    static func counterStart() -> UInt64 {
        let ms = UInt64(Date().timeIntervalSince1970 * 1000)
        return (ms &* 1000 & 0x0000_FFFF_FFFF_FFFF) << 16
    }

    // MARK: - 公钥

    /// GET /v3/keys，取 active 的那把；失败时回落到 bootstrap.json 里的 server_keys
    static func fetchKeys(base: URL) async throws -> Keys {
        if let data = try? await HTTP.get(base.appendingPathComponent("v3/keys")),
           let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
           let list = obj["keys"] as? [[String: Any]] {
            let sorted = list.sorted { (($0["active"] as? Bool) ?? false) && !(($1["active"] as? Bool) ?? false) }
            if let first = sorted.first,
               let hex = first["public_hex"] as? String,
               let pub = Data(hexString: hex) {
                return Keys(keyID: (first["key_id"] as? NSNumber)?.intValue ?? 1, serverPub: pub)
            }
        }
        if let cached = Prefs.cachedKeys() { return cached }
        throw Failure.keys("服务端没有返回可用的 key")
    }

    // MARK: - 握手

    static func handshake(base: URL) async throws -> Session {
        let keys = try await fetchKeys(base: base)
        guard keys.serverPub.count == 32 else { throw Failure.handshake("公钥长度不是 32") }

        var h = protocolName.count > 32 ? mix(Data(), protocolName) : protocolName + Data(repeating: 0, count: 32 - protocolName.count)
        var ck = h
        h = mix(h, prologue)
        h = mix(h, keys.serverPub)

        let eph = Curve25519.KeyAgreement.PrivateKey()
        let epub = eph.publicKey.rawRepresentation
        h = mix(h, epub)

        let shared = try eph.sharedSecretFromKeyAgreement(
            with: Curve25519.KeyAgreement.PublicKey(rawRepresentation: keys.serverPub))
        var dh = Data()
        shared.withUnsafeBytes { dh.append(contentsOf: $0) }
        let step1 = hkdf2(salt: ck, ikm: dh)
        ck = step1.0
        let k = step1.1

        let hello = Data("{\"client\":\"ocnext-android\"}".utf8)
        let ct = try seal(k, counter: 0, plain: hello, aad: h)
        h = mix(h, ct)

        var frame = header(.handshake1, keyID: keys.keyID, sid: Data(), counter: 0)
        frame.append(epub)
        frame.append(ct)

        let resp = try await HTTP.post(base.appendingPathComponent("v3/rpc"), body: frame,
                                       contentType: "application/octet-stream")
        guard resp.count > 74, resp[0] == 1, (resp[1] >> 6) == 2 else {
            let hint = resp.isEmpty ? "空响应" : "\(resp.count) 字节：\(previewText(resp, limit: 120))"
            throw Failure.handshake("不是握手响应帧（\(hint)）")
        }

        let sid = resp.subdata(in: 2..<18)
        let body = resp.subdata(in: 26..<resp.count)
        let serverEph = body.prefix(32)
        h = mix(h, serverEph)

        let shared2 = try eph.sharedSecretFromKeyAgreement(
            with: Curve25519.KeyAgreement.PublicKey(rawRepresentation: serverEph))
        var dh2 = Data()
        shared2.withUnsafeBytes { dh2.append(contentsOf: $0) }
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
        let c2s = pair.0
        let s2c = pair.1

        return Session(keyID: keys.keyID,
                       sid: sid,
                       c2s: c2s,
                       s2c: s2c,
                       ticket: ticket,
                       expiresAt: Date(timeIntervalSince1970: expires / 1000),
                       rekeyAt: Date(timeIntervalSince1970: rekey / 1000),
                       counter: counterStart(),
                       host: base.absoluteString)
    }

    // MARK: - 数据帧

    /// 加密一段 JSON：普通数据帧，或带上 ticket 的恢复帧
    static func sealJSON(_ json: Data, session: inout Session, resume: Bool) throws -> Data {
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
        let body = try seal(session.c2s, counter: counter, plain: json, aad: head)
        return head + body
    }

    /// 解服务端帧：返回 (counter, 明文)
    static func openServerFrame(_ frame: Data, session: Session) throws -> Data {
        guard frame.count > 42, frame[0] == 1, (frame[1] >> 6) == 0 else {
            // 这里最常见的不是「解密坏了」，而是某个代理 / 网关回了明文错误页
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

/// 极简 HTTP：这版只用到 GET / POST 二进制，不需要更多
enum HTTP {
    enum Failure: LocalizedError {
        case status(Int, String)
        case transport(String)

        var errorDescription: String? {
            switch self {
            case .status(let code, let text): return text.isEmpty ? "HTTP \(code)" : text
            case .transport(let m): return m
            }
        }
    }

    static func get(_ url: URL, timeout: TimeInterval = 12) async throws -> Data {
        var req = URLRequest(url: url)
        req.timeoutInterval = timeout
        req.setValue("application/json", forHTTPHeaderField: "Accept")
        return try await run(req)
    }

    static func post(_ url: URL, body: Data, contentType: String, timeout: TimeInterval = 30) async throws -> Data {
        var req = URLRequest(url: url)
        req.httpMethod = "POST"
        req.timeoutInterval = timeout
        req.httpBody = body
        req.setValue(contentType, forHTTPHeaderField: "Content-Type")
        return try await run(req)
    }

    private static func run(_ req: URLRequest) async throws -> Data {
        try await withCheckedThrowingContinuation { cont in
            URLSession.shared.dataTask(with: req) { data, resp, error in
                if let error {
                    cont.resume(throwing: Failure.transport(error.localizedDescription))
                    return
                }
                guard let http = resp as? HTTPURLResponse else {
                    cont.resume(throwing: Failure.transport("没有响应"))
                    return
                }
                let payload = data ?? Data()
                if (200..<300).contains(http.statusCode) {
                    cont.resume(returning: payload)
                } else {
                    // 429 / 401 的错误体是纯文本，原样抛给上层判断
                    let text = String(data: payload, encoding: .utf8)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
                    cont.resume(throwing: Failure.status(http.statusCode, text))
                }
            }.resume()
        }
    }
}
