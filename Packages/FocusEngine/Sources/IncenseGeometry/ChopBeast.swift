import simd

/// 兽钮：一只伏在印台上的小狮子，脸朝正面。单位毫米，脚下是 y = 0，左右对称。
enum ChopBeast {
    private static func oval(_ p: SIMD3<Float>, _ c: SIMD3<Float>, _ r: SIMD3<Float>) -> Float {
        let q = p - c, a = simd_length(q / r), b = simd_length(q / (r * r))
        return b > 1e-6 ? a * (a - 1) / b : -min(r.x, min(r.y, r.z))
    }
    private static func limb(_ p: SIMD3<Float>, _ a: SIMD3<Float>, _ b: SIMD3<Float>, _ ra: Float, _ rb: Float) -> Float {
        let ab = b - a, t = min(max(simd_dot(p - a, ab) / simd_dot(ab, ab), 0), 1)
        return simd_distance(p, a + ab * t) - (ra + (rb - ra) * t)
    }

    /// 头后面一圈卷毛：(位置, 大小)。
    private static let curls: [SIMD4<Float>] = {
        var list: [SIMD4<Float>] = []
        for (count, radius, z, size) in [(5, Float(6.0), Float(6.3), Float(1.75)), (5, 6.6, 3.6, 1.95), (4, 5.7, 0.9, 1.8)] {
            for i in 0..<count {
                // 从头顶绕到腮边。
                let a = (Float(i) + (count == 5 && z < 5 ? 0.5 : 0)) / Float(count) * 2.35
                list.append(SIMD4(sin(a) * radius, 9.6 + cos(a) * radius * 0.88, z - (1 - cos(a)) * 0.3, size))
            }
        }
        return list
    }()

    static func distance(_ point: SIMD3<Float>) -> Float {
        let p = SIMD3(abs(point.x), point.y, point.z)
        // 离得远就不细算。
        let rough = oval(p, [0, 6, 0], [11, 12, 17])
        if rough > 6 { return rough - 1 }
        let blend = ChopSolid.blend
        // 身子、后腿、肩、前爪。
        var d = oval(p, [0, 5.6, -4.2], [6.6, 6.0, 9.0])
        d = blend(d, oval(p, [0, 6.6, 4.0], [6.0, 6.4, 5.4]), 2.5)
        d = blend(d, oval(p, [5.6, 4.0, -7.6], [3.6, 4.6, 5.0]), 1.1)
        d = blend(d, limb(p, [7.0, 1.4, -8.5], [7.0, 1.3, -1.6], 1.7, 1.75), 0.9)
        d = blend(d, limb(p, [5.6, 5.2, 4.0], [5.0, 1.8, 8.0], 2.7, 2.0), 1.2)
        d = blend(d, limb(p, [4.8, 1.5, 7.0], [4.6, 1.4, 11.4], 1.9, 2.05), 0.8)
        // 胸口和后颈填实，不留掏空的地方，表面才展得开。
        d = blend(d, oval(p, [0, 4.6, 8.2], [4.6, 5.0, 4.2]), 1.6)
        d = blend(d, oval(p, [0, 9.4, 0.6], [5.4, 5.0, 5.6]), 2.0)
        // 脚趾缝。
        for z in [Float(12.6), -0.6] {
            let x = z > 0 ? p.x - 4.6 : p.x - 7.0, w = abs(abs(x) - 0.62)
            if abs(p.z - z) < 2.2, abs(x) < 2 { d += 0.42 * exp(-w * w / 0.05) * ChopSolid.smooth(2.2, 0.6, abs(p.z - z)) * ChopSolid.smooth(3.4, 1.8, p.y) }
        }
        // 背脊上一串珠子。
        let bead = (p.z / 2.3).rounded() * 2.3
        if bead < -0.5, bead > -11.6 {
            let t = (bead + 4.2) / 9.0, y = 5.6 + 6.0 * max(1 - t * t, 0).squareRoot()
            d = blend(d, simd_distance(p, [0, y, bead]) - 1.05, 0.35)
        }
        // 尾巴贴着后背往上翘，分三缕。
        d = blend(d, limb(p, [0, 5.0, -12.6], [0, 11.6, -10.6], 1.9, 1.5), 0.8)
        d = blend(d, limb(p, [0.6, 8.0, -12.2], [2.8, 11.6, -9.8], 1.4, 0.8), 0.5)

        // 头。
        var head = oval(p, [0, 10.2, 8.4], [5.3, 5.1, 5.0])
        head = blend(head, oval(p, [2.5, 8.6, 11.0], [2.4, 2.0, 2.4]), 1.0)
        head = blend(head, oval(p, [0, 8.6, 12.0], [2.7, 2.1, 2.5]), 1.0)
        // 下巴，中间咧着一道嘴。
        head = blend(head, oval(p, [0, 6.5, 11.0], [2.9, 1.6, 2.6]), 0.5)
        let mouth = p.y - 7.25 - 0.10 * p.x * p.x * 0.6
        if p.z > 9.5 { head += 0.75 * exp(-mouth * mouth / 0.10) * ChopSolid.smooth(9.5, 11, p.z) * ChopSolid.smooth(4.0, 2.6, p.x) }
        // 蒜头鼻、眉弓、眼。
        head = blend(head, oval(p, [0, 10.0, 13.9], [1.45, 1.05, 1.1]), 0.5)
        head = blend(head, oval(p, [1.15, 9.7, 13.6], [0.75, 0.65, 0.8]), 0.3)
        head = max(head, -(simd_distance(p, [2.35, 11.4, 13.3]) - 1.55))
        head = blend(head, simd_distance(p, [2.25, 11.3, 11.9]) - 1.25, 0.12)
        let pupil = simd_distance(p, [2.35, 11.25, 13.15])
        head += 0.35 * exp(-pupil * pupil / 0.10)
        head = blend(head, limb(p, [0.75, 12.4, 12.9], [3.9, 13.3, 10.9], 0.95, 0.75), 0.35)
        head = blend(head, limb(p, [3.9, 13.3, 10.9], [4.6, 12.3, 10.2], 0.75, 0.5), 0.3)
        // 耳朵。
        var ear = oval(p, [4.9, 13.4, 7.9], [1.5, 1.7, 1.0])
        ear = max(ear, -oval(p, [5.1, 13.4, 8.9], [0.8, 1.0, 0.8]))
        head = blend(head, ear, 0.4)

        // 卷毛，每个上面刻一圈旋纹。
        var mane = Float.infinity
        for curl in curls {
            let q = p - SIMD3(curl.x, curl.y, curl.z), r = simd_length(q)
            guard r < curl.w + 1.6 else { mane = min(mane, r - curl.w); continue }
            // 绕着朝外的方向转的螺旋。
            let out = simd_normalize(SIMD3(curl.x + 0.01, curl.y - 7.5, 1.2)), side = simd_normalize(simd_cross(out, [0, 0, 1]) + [0.001, 0, 0]), up = simd_cross(out, side)
            let a = atan2(simd_dot(q, up), simd_dot(q, side)), off = simd_length(q - out * simd_dot(q, out))
            let groove = 0.5 + 0.5 * cos(off * 5.4 - a)
            mane = blend(mane, r - curl.w + 0.26 * groove * groove * groove, 0.3)
        }
        return blend(blend(d, head, 0.8), mane, 0.45)
    }

    /// 表面上的一点：沿着从尾到头的一条脊，朝四面八方从外往里找。u 绕一圈，v 从尾到头。
    static func point(_ u: Float, _ v: Float) -> SIMD3<Float> {
        let tilt = v * .pi, s = ChopSolid.smooth(0.08, 0.92, v), around = u * 2 * .pi
        let from = SIMD3<Float>(0, 5.2 + 4.0 * s, -7.0 + 15.0 * s)
        // 接缝在肚子底下。
        let ray = SIMD3(-sin(around) * sin(tilt), -cos(around) * sin(tilt), -cos(tilt))
        var t: Float = 22
        // 朝下的走到印台里面就停。
        if ray.y < -1e-4 { t = min(t, (from.y + 0.7) / -ray.y) }
        for _ in 0..<60 {
            let d = distance(from + ray * t)
            if d < 0.004 { break }
            t -= d * 0.7
            if t < 0.2 { break }
        }
        return from + ray * max(t, 0.2)
    }
}
