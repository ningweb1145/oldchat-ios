//
//  Crypto12.swift
//  纯 Swift 的密码学原语：SHA-256 / HMAC / HKDF / MD5 / X25519 / ChaCha20-Poly1305。
//
//  为什么不用 CryptoKit：CryptoKit 从 iOS 13 才有，这份代码要跑在 iOS 12 上。
//  为什么不用 CommonCrypto：CommonCrypto 没有 X25519 与 ChaCha20-Poly1305，
//  而且纯 Swift 实现的同一份代码可以在 Linux / macOS 上跑 RFC 标准向量，方便自测。
//

import Foundation

// MARK: - 工具

@inline(__always) func rotl32(_ x: UInt32, _ n: UInt32) -> UInt32 {
    (x << n) | (x >> (32 - n))
}

@inline(__always) func rotr32(_ x: UInt32, _ n: UInt32) -> UInt32 {
    (x >> n) | (x << (32 - n))
}

enum Crypto12 {

    // MARK: SHA-256

    private static let k256: [UInt32] = [
        0x428a2f98, 0x71374491, 0xb5c0fbcf, 0xe9b5dba5, 0x3956c25b, 0x59f111f1, 0x923f82a4, 0xab1c5ed5,
        0xd807aa98, 0x12835b01, 0x243185be, 0x550c7dc3, 0x72be5d74, 0x80deb1fe, 0x9bdc06a7, 0xc19bf174,
        0xe49b69c1, 0xefbe4786, 0x0fc19dc6, 0x240ca1cc, 0x2de92c6f, 0x4a7484aa, 0x5cb0a9dc, 0x76f988da,
        0x983e5152, 0xa831c66d, 0xb00327c8, 0xbf597fc7, 0xc6e00bf3, 0xd5a79147, 0x06ca6351, 0x14292967,
        0x27b70a85, 0x2e1b2138, 0x4d2c6dfc, 0x53380d13, 0x650a7354, 0x766a0abb, 0x81c2c92e, 0x92722c85,
        0xa2bfe8a1, 0xa81a664b, 0xc24b8b70, 0xc76c51a3, 0xd192e819, 0xd6990624, 0xf40e3585, 0x106aa070,
        0x19a4c116, 0x1e376c08, 0x2748774c, 0x34b0bcb5, 0x391c0cb3, 0x4ed8aa4a, 0x5b9cca4f, 0x682e6ff3,
        0x748f82ee, 0x78a5636f, 0x84c87814, 0x8cc70208, 0x90befffa, 0xa4506ceb, 0xbef9a3f7, 0xc67178f2,
    ]

    static func sha256(_ input: Data) -> Data {
        var h: [UInt32] = [0x6a09e667, 0xbb67ae85, 0x3c6ef372, 0xa54ff53a,
                           0x510e527f, 0x9b05688c, 0x1f83d9ab, 0x5be0cd19]
        var msg = [UInt8](input)
        let bitLen = UInt64(msg.count) * 8
        msg.append(0x80)
        while msg.count % 64 != 56 { msg.append(0) }
        for i in (0..<8).reversed() { msg.append(UInt8((bitLen >> (UInt64(i) * 8)) & 0xFF)) }

        var w = [UInt32](repeating: 0, count: 64)
        var offset = 0
        while offset < msg.count {
            for i in 0..<16 {
                let b = offset + i * 4
                w[i] = (UInt32(msg[b]) << 24) | (UInt32(msg[b + 1]) << 16)
                    | (UInt32(msg[b + 2]) << 8) | UInt32(msg[b + 3])
            }
            for i in 16..<64 {
                let s0 = rotr32(w[i - 15], 7) ^ rotr32(w[i - 15], 18) ^ (w[i - 15] >> 3)
                let s1 = rotr32(w[i - 2], 17) ^ rotr32(w[i - 2], 19) ^ (w[i - 2] >> 10)
                w[i] = w[i - 16] &+ s0 &+ w[i - 7] &+ s1
            }
            var a = h[0], b = h[1], c = h[2], d = h[3]
            var e = h[4], f = h[5], g = h[6], hh = h[7]
            for i in 0..<64 {
                let s1 = rotr32(e, 6) ^ rotr32(e, 11) ^ rotr32(e, 25)
                let ch = (e & f) ^ (~e & g)
                let t1 = hh &+ s1 &+ ch &+ k256[i] &+ w[i]
                let s0 = rotr32(a, 2) ^ rotr32(a, 13) ^ rotr32(a, 22)
                let maj = (a & b) ^ (a & c) ^ (b & c)
                let t2 = s0 &+ maj
                hh = g; g = f; f = e; e = d &+ t1
                d = c; c = b; b = a; a = t1 &+ t2
            }
            h[0] = h[0] &+ a; h[1] = h[1] &+ b; h[2] = h[2] &+ c; h[3] = h[3] &+ d
            h[4] = h[4] &+ e; h[5] = h[5] &+ f; h[6] = h[6] &+ g; h[7] = h[7] &+ hh
            offset += 64
        }

        var out = Data()
        for v in h {
            out.append(UInt8((v >> 24) & 0xFF))
            out.append(UInt8((v >> 16) & 0xFF))
            out.append(UInt8((v >> 8) & 0xFF))
            out.append(UInt8(v & 0xFF))
        }
        return out
    }

    // MARK: HMAC / HKDF

    static func hmacSHA256(key: Data, message: Data) -> Data {
        var k = [UInt8](key.count > 64 ? sha256(key) : key)
        if k.count < 64 { k.append(contentsOf: [UInt8](repeating: 0, count: 64 - k.count)) }

        var ipad = [UInt8](repeating: 0x36, count: 64)
        var opad = [UInt8](repeating: 0x5c, count: 64)
        for i in 0..<64 {
            ipad[i] ^= k[i]
            opad[i] ^= k[i]
        }
        let inner = sha256(Data(ipad) + message)
        return sha256(Data(opad) + inner)
    }

    /// Noise 里用的两段式 HKDF：prk = HMAC(salt, ikm)，再各取一段
    static func hkdf2(salt: Data, ikm: Data) -> (Data, Data) {
        let prk = hmacSHA256(key: salt, message: ikm)
        let one = hmacSHA256(key: prk, message: Data([1]))
        let two = hmacSHA256(key: prk, message: one + Data([2]))
        return (one, two)
    }

    // MARK: MD5（服务端 media.check 要）

    private static let md5Shift: [UInt32] = [
        7, 12, 17, 22, 7, 12, 17, 22, 7, 12, 17, 22, 7, 12, 17, 22,
        5, 9, 14, 20, 5, 9, 14, 20, 5, 9, 14, 20, 5, 9, 14, 20,
        4, 11, 16, 23, 4, 11, 16, 23, 4, 11, 16, 23, 4, 11, 16, 23,
        6, 10, 15, 21, 6, 10, 15, 21, 6, 10, 15, 21, 6, 10, 15, 21,
    ]

    private static let md5K: [UInt32] = [
        0xd76aa478, 0xe8c7b756, 0x242070db, 0xc1bdceee, 0xf57c0faf, 0x4787c62a, 0xa8304613, 0xfd469501,
        0x698098d8, 0x8b44f7af, 0xffff5bb1, 0x895cd7be, 0x6b901122, 0xfd987193, 0xa679438e, 0x49b40821,
        0xf61e2562, 0xc040b340, 0x265e5a51, 0xe9b6c7aa, 0xd62f105d, 0x02441453, 0xd8a1e681, 0xe7d3fbc8,
        0x21e1cde6, 0xc33707d6, 0xf4d50d87, 0x455a14ed, 0xa9e3e905, 0xfcefa3f8, 0x676f02d9, 0x8d2a4c8a,
        0xfffa3942, 0x8771f681, 0x6d9d6122, 0xfde5380c, 0xa4beea44, 0x4bdecfa9, 0xf6bb4b60, 0xbebfbc70,
        0x289b7ec6, 0xeaa127fa, 0xd4ef3085, 0x04881d05, 0xd9d4d039, 0xe6db99e5, 0x1fa27cf8, 0xc4ac5665,
        0xf4292244, 0x432aff97, 0xab9423a7, 0xfc93a039, 0x655b59c3, 0x8f0ccc92, 0xffeff47d, 0x85845dd1,
        0x6fa87e4f, 0xfe2ce6e0, 0xa3014314, 0x4e0811a1, 0xf7537e82, 0xbd3af235, 0x2ad7d2bb, 0xeb86d391,
    ]

    static func md5(_ input: Data) -> Data {
        var a0: UInt32 = 0x67452301, b0: UInt32 = 0xefcdab89
        var c0: UInt32 = 0x98badcfe, d0: UInt32 = 0x10325476

        var msg = [UInt8](input)
        let bitLen = UInt64(msg.count) * 8
        msg.append(0x80)
        while msg.count % 64 != 56 { msg.append(0) }
        for i in 0..<8 { msg.append(UInt8((bitLen >> (UInt64(i) * 8)) & 0xFF)) }

        var offset = 0
        while offset < msg.count {
            var m = [UInt32](repeating: 0, count: 16)
            for i in 0..<16 {
                let b = offset + i * 4
                m[i] = UInt32(msg[b]) | (UInt32(msg[b + 1]) << 8)
                    | (UInt32(msg[b + 2]) << 16) | (UInt32(msg[b + 3]) << 24)
            }
            var a = a0, b = b0, c = c0, d = d0
            for i in 0..<64 {
                var f: UInt32
                var g: Int
                switch i {
                case 0..<16: f = (b & c) | (~b & d); g = i
                case 16..<32: f = (d & b) | (~d & c); g = (5 * i + 1) % 16
                case 32..<48: f = b ^ c ^ d; g = (3 * i + 5) % 16
                default: f = c ^ (b | ~d); g = (7 * i) % 16
                }
                f = f &+ a &+ md5K[i] &+ m[g]
                a = d
                d = c
                c = b
                b = b &+ rotl32(f, md5Shift[i])
            }
            a0 = a0 &+ a; b0 = b0 &+ b; c0 = c0 &+ c; d0 = d0 &+ d
            offset += 64
        }

        var out = Data()
        for v in [a0, b0, c0, d0] {
            out.append(UInt8(v & 0xFF))
            out.append(UInt8((v >> 8) & 0xFF))
            out.append(UInt8((v >> 16) & 0xFF))
            out.append(UInt8((v >> 24) & 0xFF))
        }
        return out
    }

    static func hex(_ data: Data) -> String {
        data.map { String(format: "%02x", $0) }.joined()
    }
}

// MARK: - ChaCha20 + Poly1305

enum ChaCha12 {

    @inline(__always) static func quarterRound(_ s: inout [UInt32], _ a: Int, _ b: Int, _ c: Int, _ d: Int) {
        s[a] = s[a] &+ s[b]; s[d] = rotl32(s[d] ^ s[a], 16)
        s[c] = s[c] &+ s[d]; s[b] = rotl32(s[b] ^ s[c], 12)
        s[a] = s[a] &+ s[b]; s[d] = rotl32(s[d] ^ s[a], 8)
        s[c] = s[c] &+ s[d]; s[b] = rotl32(s[b] ^ s[c], 7)
    }

    /// 生成一个 64 字节块
    static func block(key: Data, counter: UInt32, nonce: Data) -> [UInt8] {
        let k = [UInt8](key)
        let n = [UInt8](nonce)
        var s = [UInt32](repeating: 0, count: 16)
        s[0] = 0x61707865; s[1] = 0x3320646e; s[2] = 0x79622d32; s[3] = 0x6b206574
        for i in 0..<8 {
            let b = i * 4
            s[4 + i] = UInt32(k[b]) | (UInt32(k[b + 1]) << 8)
                | (UInt32(k[b + 2]) << 16) | (UInt32(k[b + 3]) << 24)
        }
        s[12] = counter
        for i in 0..<3 {
            let b = i * 4
            s[13 + i] = UInt32(n[b]) | (UInt32(n[b + 1]) << 8)
                | (UInt32(n[b + 2]) << 16) | (UInt32(n[b + 3]) << 24)
        }

        var x = s
        for _ in 0..<10 {
            quarterRound(&x, 0, 4, 8, 12)
            quarterRound(&x, 1, 5, 9, 13)
            quarterRound(&x, 2, 6, 10, 14)
            quarterRound(&x, 3, 7, 11, 15)
            quarterRound(&x, 0, 5, 10, 15)
            quarterRound(&x, 1, 6, 11, 12)
            quarterRound(&x, 2, 7, 8, 13)
            quarterRound(&x, 3, 4, 9, 14)
        }
        var out = [UInt8](repeating: 0, count: 64)
        for i in 0..<16 {
            let v = x[i] &+ s[i]
            out[i * 4] = UInt8(v & 0xFF)
            out[i * 4 + 1] = UInt8((v >> 8) & 0xFF)
            out[i * 4 + 2] = UInt8((v >> 16) & 0xFF)
            out[i * 4 + 3] = UInt8((v >> 24) & 0xFF)
        }
        return out
    }

    static func xor(key: Data, counter: UInt32, nonce: Data, input: Data) -> Data {
        var out = Data()
        out.reserveCapacity(input.count)
        let bytes = [UInt8](input)
        var offset = 0
        var ctr = counter
        while offset < bytes.count {
            let ks = block(key: key, counter: ctr, nonce: nonce)
            let n = min(64, bytes.count - offset)
            for i in 0..<n { out.append(bytes[offset + i] ^ ks[i]) }
            offset += n
            ctr &+= 1
        }
        return out
    }
}

enum Poly1305_12 {

    @inline(__always) static func load32(_ b: [UInt8], _ i: Int) -> UInt32 {
        UInt32(b[i]) | (UInt32(b[i + 1]) << 8) | (UInt32(b[i + 2]) << 16) | (UInt32(b[i + 3]) << 24)
    }

    /// 返回 16 字节 tag
    static func tag(key: Data, message: Data) -> Data {
        let kb = [UInt8](key)
        let t0 = load32(kb, 0), t1 = load32(kb, 4)
        let t2 = load32(kb, 8), t3 = load32(kb, 12)
        // 后 16 字节是最后要加的 s，别和前 16 字节的 r 混用
        let s0 = load32(kb, 16), s1w = load32(kb, 20)
        let s2w = load32(kb, 24), s3w = load32(kb, 28)

        var r0 = t0 & 0x3ffffff
        var r1 = ((t0 >> 26) | (t1 << 6)) & 0x3ffff03
        var r2 = ((t1 >> 20) | (t2 << 12)) & 0x3ffc0ff
        var r3 = ((t2 >> 14) | (t3 << 18)) & 0x3f03fff
        var r4 = (t3 >> 8) & 0x00fffff

        let s1 = r1 &* 5, s2 = r2 &* 5, s3 = r3 &* 5, s4 = r4 &* 5

        var h0: UInt32 = 0, h1: UInt32 = 0, h2: UInt32 = 0, h3: UInt32 = 0, h4: UInt32 = 0
        let bytes = [UInt8](message)
        var offset = 0
        while offset < bytes.count {
            var block = [UInt8](repeating: 0, count: 16)
            let n = min(16, bytes.count - offset)
            for i in 0..<n { block[i] = bytes[offset + i] }
            // 不足 16 字节的尾块：数据后面紧跟一个 0x01 字节（Poly1305 的“1 位填充”）
            if n < 16 { block[n] = 0x01 }
            let hibit: UInt32 = n == 16 ? (1 << 24) : 0

            h0 = h0 &+ (load32(block, 0) & 0x3ffffff)
            h1 = h1 &+ ((load32(block, 3) >> 2) & 0x3ffffff)
            h2 = h2 &+ ((load32(block, 6) >> 4) & 0x3ffffff)
            h3 = h3 &+ ((load32(block, 9) >> 6) & 0x3ffffff)
            h4 = h4 &+ ((load32(block, 12) >> 8) | hibit)

            let d0 = UInt64(h0) &* UInt64(r0) &+ UInt64(h1) &* UInt64(s4)
                &+ UInt64(h2) &* UInt64(s3) &+ UInt64(h3) &* UInt64(s2) &+ UInt64(h4) &* UInt64(s1)
            let d1 = UInt64(h0) &* UInt64(r1) &+ UInt64(h1) &* UInt64(r0)
                &+ UInt64(h2) &* UInt64(s4) &+ UInt64(h3) &* UInt64(s3) &+ UInt64(h4) &* UInt64(s2)
            let d2 = UInt64(h0) &* UInt64(r2) &+ UInt64(h1) &* UInt64(r1) &+ UInt64(h2) &* UInt64(r0)
                &+ UInt64(h3) &* UInt64(s4) &+ UInt64(h4) &* UInt64(s3)
            let d3 = UInt64(h0) &* UInt64(r3) &+ UInt64(h1) &* UInt64(r2) &+ UInt64(h2) &* UInt64(r1)
                &+ UInt64(h3) &* UInt64(r0) &+ UInt64(h4) &* UInt64(s4)
            let d4 = UInt64(h0) &* UInt64(r4) &+ UInt64(h1) &* UInt64(r3) &+ UInt64(h2) &* UInt64(r2)
                &+ UInt64(h3) &* UInt64(r1) &+ UInt64(h4) &* UInt64(r0)

            var c = d0 >> 26
            h0 = UInt32(d0 & 0x3ffffff)
            var d = d1 &+ c
            c = d >> 26
            h1 = UInt32(d & 0x3ffffff)
            d = d2 &+ c
            c = d >> 26
            h2 = UInt32(d & 0x3ffffff)
            d = d3 &+ c
            c = d >> 26
            h3 = UInt32(d & 0x3ffffff)
            d = d4 &+ c
            c = d >> 26
            h4 = UInt32(d & 0x3ffffff)
            h0 = h0 &+ UInt32(c &* 5)
            c = UInt64(h0 >> 26)
            h0 &= 0x3ffffff
            h1 = h1 &+ UInt32(c)

            offset += 16
        }

        // 收尾进位
        var c = UInt64(h1 >> 26); h1 &= 0x3ffffff
        var dd = UInt64(h2) &+ c
        c = dd >> 26; h2 = UInt32(dd & 0x3ffffff)
        dd = UInt64(h3) &+ c
        c = dd >> 26; h3 = UInt32(dd & 0x3ffffff)
        dd = UInt64(h4) &+ c
        c = dd >> 26; h4 = UInt32(dd & 0x3ffffff)
        h0 = h0 &+ UInt32(c &* 5)
        c = UInt64(h0 >> 26); h0 &= 0x3ffffff
        h1 = h1 &+ UInt32(c)

        // 计算 h + -p，若没下溢则取模结果
        var g0 = h0 &+ 5
        c = UInt64(g0 >> 26); g0 &= 0x3ffffff
        var g1 = h1 &+ UInt32(c)
        c = UInt64(g1 >> 26); g1 &= 0x3ffffff
        var g2 = h2 &+ UInt32(c)
        c = UInt64(g2 >> 26); g2 &= 0x3ffffff
        var g3 = h3 &+ UInt32(c)
        c = UInt64(g3 >> 26); g3 &= 0x3ffffff
        var g4 = h4 &+ UInt32(c) &- (1 << 26)

        let mask: UInt32 = (g4 >> 31) &- 1   // g4 未借位 → 0xffffffff
        g0 &= mask; g1 &= mask; g2 &= mask; g3 &= mask; g4 &= mask
        let nmask = ~mask
        h0 = (h0 & nmask) | g0
        h1 = (h1 & nmask) | g1
        h2 = (h2 & nmask) | g2
        h3 = (h3 & nmask) | g3
        h4 = (h4 & nmask) | g4

        // 把 5×26 位肢体拼成小端字节，再和 s 做一次 128 位加法。
        // 直接按 32 位字打包容易在进位边界上出错，这里用字节累加，逻辑一目了然。
        var acc = [UInt8](repeating: 0, count: 24)
        let limbValues = [h0, h1, h2, h3, h4]
        for i in 0..<5 {
            let bitShift = 26 * i
            let byteOff = bitShift / 8
            let bitOff = UInt64(bitShift % 8)
            var v = UInt64(limbValues[i]) << bitOff
            var carry: UInt16 = 0
            var k = byteOff
            for _ in 0..<9 {
                let add = UInt16(acc[k]) + UInt16(v & 0xff) + carry
                acc[k] = UInt8(add & 0xff)
                carry = add >> 8
                v >>= 8
                k += 1
            }
        }

        // 加 s（低 128 位），溢出丢弃
        let sWords = [s0, s1w, s2w, s3w]
        var carry: UInt16 = 0
        for i in 0..<16 {
            let sByte = UInt8((sWords[i / 4] >> (UInt32(i % 4) * 8)) & 0xff)
            let add = UInt16(acc[i]) + UInt16(sByte) + carry
            acc[i] = UInt8(add & 0xff)
            carry = add >> 8
        }

        var out = Data()
        for i in 0..<16 { out.append(acc[i]) }
        return out
    }
}

enum Poly1305Debug {
    static var limbs: [UInt32] = []
    static var s: [UInt32] = []
}

enum AEAD12 {

    static func pad(_ n: Int) -> Int { (16 - n % 16) % 16 }

    static func polyInput(aad: Data, cipher: Data) -> Data {
        var out = Data()
        out.append(aad)
        out.append(Data(repeating: 0, count: pad(aad.count)))
        out.append(cipher)
        out.append(Data(repeating: 0, count: pad(cipher.count)))
        var aadLen = UInt64(aad.count).littleEndian
        var ctLen = UInt64(cipher.count).littleEndian
        withUnsafeBytes(of: &aadLen) { out.append(contentsOf: $0) }
        withUnsafeBytes(of: &ctLen) { out.append(contentsOf: $0) }
        return out
    }

    /// 返回 ciphertext || tag(16)
    static func seal(key: Data, nonce: Data, plain: Data, aad: Data) -> Data {
        let otk = Data(ChaCha12.block(key: key, counter: 0, nonce: nonce).prefix(32))
        let ct = ChaCha12.xor(key: key, counter: 1, nonce: nonce, input: plain)
        let tag = Poly1305_12.tag(key: otk, message: polyInput(aad: aad, cipher: ct))
        return ct + tag
    }

    static func open(key: Data, nonce: Data, sealed: Data, aad: Data) -> Data? {
        guard sealed.count >= 16 else { return nil }
        let ct = sealed.prefix(sealed.count - 16)
        let tag = sealed.suffix(16)
        let otk = Data(ChaCha12.block(key: key, counter: 0, nonce: nonce).prefix(32))
        let expect = Poly1305_12.tag(key: otk, message: polyInput(aad: aad, cipher: Data(ct)))
        // 常数时间比较
        var diff: UInt8 = 0
        let a = [UInt8](expect), b = [UInt8](tag)
        guard a.count == b.count else { return nil }
        for i in 0..<a.count { diff |= a[i] ^ b[i] }
        guard diff == 0 else { return nil }
        return ChaCha12.xor(key: key, counter: 1, nonce: nonce, input: Data(ct))
    }
}
