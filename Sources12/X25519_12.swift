//
//  X25519_12.swift
//  RFC 7748 X25519，纯 Swift 实现（5 × 51 位肢体，128 位中间量）。
//  iOS 12 没有 CryptoKit，CommonCrypto 也不提供 Curve25519，只能自己算。
//

import Foundation

enum X25519Debug {
    static var x2: [UInt8] = []
    static var z2: [UInt8] = []
    static var invZ: [UInt8] = []
}

enum X25519_12 {

    typealias U128 = (hi: UInt64, lo: UInt64)

    static let mask51: UInt64 = (UInt64(1) << 51) - 1

    // 2p 的五个肢体：用来把减法救回非负
    static let twoP: [UInt64] = [0x000fffffffffffda, 0x000ffffffffffffe,
                                 0x000ffffffffffffe, 0x000ffffffffffffe,
                                 0x000ffffffffffffe]

    // MARK: 128 位小工具

    @inline(__always) static func mul128(_ a: UInt64, _ b: UInt64) -> U128 {
        let p = a.multipliedFullWidth(by: b)
        return (p.high, p.low)
    }

    @inline(__always) static func add128(_ a: U128, _ b: U128) -> U128 {
        let (lo, overflow) = a.lo.addingReportingOverflow(b.lo)
        return (a.hi &+ b.hi &+ (overflow ? 1 : 0), lo)
    }

    @inline(__always) static func shl128(_ a: U128, _ n: UInt8) -> U128 {
        guard n > 0 else { return a }
        return ((a.hi << n) | (a.lo >> (64 - n)), a.lo << n)
    }

    @inline(__always) static func shr128(_ a: U128, _ n: UInt8) -> U128 {
        guard n > 0 else { return a }
        return (a.hi >> n, (a.lo >> n) | (a.hi << (64 - n)))
    }

    @inline(__always) static func mulSmall(_ a: U128, _ k: UInt8) -> U128 {
        // k 只有 19，拆成 16k + 2k + k，避免 128 位整体乘法
        add128(add128(shl128(a, 4), shl128(a, 1)), a)
    }

    // MARK: 编码 / 解码

    @inline(__always) static func load64(_ b: [UInt8], _ i: Int) -> UInt64 {
        var v: UInt64 = 0
        for k in 0..<8 { v |= UInt64(b[i + k]) << (UInt64(k) * 8) }
        return v
    }

    static func decode(_ bytes: [UInt8]) -> [UInt64] {
        var b = bytes
        b[31] &= 0x7f
        return [
            load64(b, 0) & mask51,
            (load64(b, 6) >> 3) & mask51,
            (load64(b, 12) >> 6) & mask51,
            (load64(b, 19) >> 1) & mask51,
            (load64(b, 24) >> 12) & mask51,
        ]
    }

    static func encode(_ h: [UInt64]) -> [UInt8] {
        var t = h
        // 先规约到 [0, 2^255-19)
        var c = t[0] >> 51; t[0] &= mask51; t[1] += c
        c = t[1] >> 51; t[1] &= mask51; t[2] += c
        c = t[2] >> 51; t[2] &= mask51; t[3] += c
        c = t[3] >> 51; t[3] &= mask51; t[4] += c
        c = t[4] >> 51; t[4] &= mask51; t[0] += c * 19
        c = t[0] >> 51; t[0] &= mask51; t[1] += c

        // 再判一次是否 >= p，是则减 p
        var q = (19 &+ t[0]) >> 51
        q = (t[1] &+ q) >> 51
        q = (t[2] &+ q) >> 51
        q = (t[3] &+ q) >> 51
        q = (t[4] &+ q) >> 51
        t[0] = t[0] &+ 19 &* q
        c = t[0] >> 51; t[0] &= mask51; t[1] += c
        c = t[1] >> 51; t[1] &= mask51; t[2] += c
        c = t[2] >> 51; t[2] &= mask51; t[3] += c
        c = t[3] >> 51; t[3] &= mask51; t[4] += c
        t[4] &= mask51

        var out = [UInt8](repeating: 0, count: 32)
        var limbs = [UInt64](repeating: 0, count: 4)
        limbs[0] = t[0] | (t[1] << 51)
        limbs[1] = (t[1] >> 13) | (t[2] << 38)
        limbs[2] = (t[2] >> 26) | (t[3] << 25)
        limbs[3] = (t[3] >> 39) | (t[4] << 12)
        for i in 0..<4 {
            for k in 0..<8 { out[i * 8 + k] = UInt8((limbs[i] >> (UInt64(k) * 8)) & 0xff) }
        }
        return out
    }

    // MARK: 四则

    static func add(_ a: [UInt64], _ b: [UInt64]) -> [UInt64] {
        var r = [UInt64](repeating: 0, count: 5)
        var carry: UInt64 = 0
        for i in 0..<5 {
            let t = a[i] &+ b[i] &+ carry
            r[i] = t & mask51
            carry = t >> 51
        }
        r[0] += carry * 19
        carry = r[0] >> 51
        r[0] &= mask51
        r[1] += carry
        return r
    }

    static func sub(_ a: [UInt64], _ b: [UInt64]) -> [UInt64] {
        // 一次算完 a + 2p - b：2p 的每个肢体都大于 b 的肢体，不会出现负数。
        var r = [UInt64](repeating: 0, count: 5)
        var carry: Int64 = 0
        for i in 0..<5 {
            let t = Int64(a[i]) + Int64(twoP[i]) - Int64(b[i]) + carry
            r[i] = UInt64(t) & mask51
            carry = t >> 51
        }
        // 越过 2^255 的部分按 2^255 ≡ 19 折回来
        while carry > 0 {
            r[0] += UInt64(carry) * 19
            carry = Int64(r[0] >> 51)
            r[0] &= mask51
            var i = 1
            while carry > 0 && i < 5 {
                r[i] += UInt64(carry)
                carry = Int64(r[i] >> 51)
                r[i] &= mask51
                i += 1
            }
        }
        return r
    }

    static func mul(_ a: [UInt64], _ b: [UInt64]) -> [UInt64] {
        let a0 = a[0], a1 = a[1], a2 = a[2], a3 = a[3], a4 = a[4]
        let b0 = b[0], b1 = b[1], b2 = b[2], b3 = b[3], b4 = b[4]

        let t0 = mul128(a0, b0)
        let t1 = add128(mul128(a0, b1), mul128(a1, b0))
        let t2 = add128(add128(mul128(a0, b2), mul128(a1, b1)), mul128(a2, b0))
        let t3 = add128(add128(mul128(a0, b3), mul128(a1, b2)),
                        add128(mul128(a2, b1), mul128(a3, b0)))
        let t4 = add128(add128(add128(mul128(a0, b4), mul128(a1, b3)),
                               add128(mul128(a2, b2), mul128(a3, b1))),
                        mul128(a4, b0))
        let t5 = add128(add128(mul128(a1, b4), mul128(a2, b3)),
                        add128(mul128(a3, b2), mul128(a4, b1)))
        let t6 = add128(add128(mul128(a2, b4), mul128(a3, b3)), mul128(a4, b2))
        let t7 = add128(mul128(a3, b4), mul128(a4, b3))
        let t8 = mul128(a4, b4)

        let s = [add128(t0, mulSmall(t5, 19)),
                 add128(t1, mulSmall(t6, 19)),
                 add128(t2, mulSmall(t7, 19)),
                 add128(t3, mulSmall(t8, 19)),
                 t4]

        var r = [UInt64](repeating: 0, count: 5)
        var carry: U128 = (0, 0)
        for i in 0..<5 {
            let v = add128(s[i], carry)
            r[i] = v.lo & mask51
            carry = shr128(v, 51)
        }
        r[0] += carry.lo * 19
        var c = r[0] >> 51; r[0] &= mask51; r[1] += c
        c = r[1] >> 51; r[1] &= mask51; r[2] += c
        c = r[2] >> 51; r[2] &= mask51; r[3] += c
        c = r[3] >> 51; r[3] &= mask51; r[4] += c
        c = r[4] >> 51; r[4] &= mask51; r[0] += c * 19
        c = r[0] >> 51; r[0] &= mask51; r[1] += c
        return r
    }

    static func sqr(_ a: [UInt64]) -> [UInt64] { mul(a, a) }

    static func mul121665(_ a: [UInt64]) -> [UInt64] {
        mul(a, [121665, 0, 0, 0, 0])
    }

    /// a^(p-2)，用固定指数做平方-乘
    static func invert(_ a: [UInt64]) -> [UInt64] {
        // p-2 = 2^255 - 21，小端字节
        var e = [UInt8](repeating: 0xff, count: 32)
        e[0] = 0xeb
        e[31] = 0x7f
        var result: [UInt64] = [1, 0, 0, 0, 0]
        var started = false
        for byteIndex in (0..<32).reversed() {
            let byte = e[byteIndex]
            for bit in (0..<8).reversed() {
                if started { result = sqr(result) }
                let b = (byte >> UInt8(bit)) & 1
                if b == 1 {
                    result = started ? mul(result, a) : a
                    started = true
                }
            }
        }
        return result
    }

    @inline(__always) static func cswap(_ swap: UInt64, _ a: inout [UInt64], _ b: inout [UInt64]) {
        guard swap == 1 else { return }
        for i in 0..<5 {
            let t = a[i]
            a[i] = b[i]
            b[i] = t
        }
    }

    // MARK: 公开接口

    static func clamp(_ scalar: [UInt8]) -> [UInt8] {
        var k = scalar
        k[0] &= 248
        k[31] &= 127
        k[31] |= 64
        return k
    }

    /// 由 32 字节私钥推出公钥
    static func publicKey(privateKey: Data) -> Data {
        var base = [UInt8](repeating: 0, count: 32)
        base[0] = 9
        return Data(agree(privateKey: privateKey, publicKey: Data(base)))
    }

    /// X25519(k, u)
    static func agree(privateKey: Data, publicKey: Data) -> [UInt8] {
        var k = Array(privateKey)
        while k.count < 32 { k.append(0) }
        k = clamp(k)
        var u = Array(publicKey)
        while u.count < 32 { u.append(0) }

        let x1 = decode(u)
        var x2: [UInt64] = [1, 0, 0, 0, 0]
        var z2: [UInt64] = [0, 0, 0, 0, 0]
        var x3 = x1
        var z3: [UInt64] = [1, 0, 0, 0, 0]
        var swap: UInt64 = 0

        for t in (0...254).reversed() {
            let kt = UInt64((k[t >> 3] >> UInt8(t & 7)) & 1)
            swap ^= kt
            cswap(swap, &x2, &x3)
            cswap(swap, &z2, &z3)
            swap = kt

            let a = add(x2, z2)
            let aa = sqr(a)
            let b = sub(x2, z2)
            let bb = sqr(b)
            let e = sub(aa, bb)
            let c = add(x3, z3)
            let d = sub(x3, z3)
            let da = mul(d, a)
            let cb = mul(c, b)
            x3 = sqr(add(da, cb))
            z3 = mul(x1, sqr(sub(da, cb)))
            x2 = mul(aa, bb)
            z2 = mul(e, add(aa, mul121665(e)))
        }
        cswap(swap, &x2, &x3)
        cswap(swap, &z2, &z3)

        let result = encode(mul(x2, invert(z2)))
        X25519Debug.x2 = encode(x2)
        X25519Debug.z2 = encode(z2)
        X25519Debug.invZ = encode(invert(z2))
        return result
    }
}
