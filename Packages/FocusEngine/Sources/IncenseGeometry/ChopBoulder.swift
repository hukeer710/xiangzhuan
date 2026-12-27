import simd

/// 随形章：一块保留原样的石头。底面磨平了刻字，往上微微收，顶上圆。单位米。
///
/// 每一块的轮廓、斜面、歪向哪边都不一样，由编号决定。
public struct ChopBoulder: Sendable {
    public static let height: Float = 0.034
    static let half = SIMD2<Float>(0.0168, 0.0142)

    /// 轮廓高低的起点和多少，三圈粗细不同的起伏。
    private let phase: SIMD3<Float>, swell: SIMD3<Float>
    /// 顶上往哪边歪，从多高开始收，收得多快。
    private let lean: SIMD2<Float>, shoulder: Float, dome: Float
    /// 敲出来的斜面：(法线, 离中心多远)。
    private let cuts: [SIMD4<Float>]

    public init(_ piece: Int) {
        func pick(_ k: Int, _ low: Float, _ high: Float) -> Float { low + (high - low) * (Noise.solid([Float(piece) * 7.31 + 0.5, Float(k) * 3.77 + 0.5, 0.5], seed: 900) * 0.62 + 0.5) }
        guard piece > 0 else {
            (phase, swell, lean, shoulder, dome) = ([0.7, 2.1, 0.4], [0.045, 0.030, 0.014], [-0.0034, 0.0012], 0.42, 2.3)
            cuts = [SIMD4(0.80, 0.55, 0.24, 0.0228), SIMD4(-0.62, 0.62, 0.48, 0.0230), SIMD4(-0.55, 0.50, -0.67, 0.0205), SIMD4(0.30, 0.64, -0.71, 0.0236), SIMD4(0.24, 0.42, 0.88, 0.0195)]
            return
        }
        phase = [pick(1, 0, 6.28), pick(2, 0, 6.28), pick(3, 0, 6.28)]
        swell = [pick(4, 0.015, 0.05), pick(5, 0.012, 0.035), pick(6, 0.006, 0.016)]
        lean = [pick(7, -0.0048, 0.0048), pick(8, -0.002, 0.002)]
        (shoulder, dome) = (pick(9, 0.28, 0.55), pick(10, 1.8, 3.2))
        // 斜面大致围着石头分开，前面那一面总要有，边款刻在上面。
        let start = pick(11, 0, 1.2)
        cuts = (0..<5).map { i in
            let a = start + Float(i) * 1.257 + pick(12 + i, -0.4, 0.4), up = pick(20 + i, 0.36, 0.70), flat = (1 - up * up).squareRoot()
            return SIMD4(cos(a) * flat, up, sin(a) * flat, pick(30 + i, 0.0212, 0.0248))
        }
    }

    /// 底面轮廓在这个角度上离中心多远。
    public func reach(_ angle: Float) -> Float {
        let d = SIMD2(cos(angle), sin(angle))
        // 比椭圆方一点，再加几处高低。
        let q = pow(pow(abs(d.x) / Self.half.x, 2.6) + pow(abs(d.y) / Self.half.y, 2.6), -1 / 2.6)
        return q * (1 + swell.x * sin(angle * 2 + phase.x) + swell.y * sin(angle * 3 + phase.y) + swell.z * sin(angle * 5 + phase.z))
    }

    /// 高度 0...1 处收了多少。
    func girth(_ t: Float) -> Float {
        let top = max(1 - pow(max((t - shoulder) / (1 - shoulder), 0), dome), 0).squareRoot()
        return (1 + 0.035 * sin(.pi * min(t * 1.6, 1))) * top
    }

    /// 石头表面上的一点。顶上往一边歪。
    public func point(angle: Float, t: Float) -> SIMD3<Float> {
        let lean = lean * t * t
        let d = SIMD2(cos(angle), sin(angle)), y = t * Self.height
        var r = reach(angle) * girth(t)
        // 石头是从矿里敲下来的，有几个大的斜面，棱角磨圆了。
        // 除以差不多大的长度再乘方，免得数字大到溢出。
        let unit: Float = 0.016
        var sum = pow(max(r / unit, 0.02), -Self.sharpness)
        for cut in cuts {
            let facing = d.x * cut.x + d.y * cut.z
            guard facing > 0.05 else { continue }
            sum += pow(max((cut.w - cut.y * y) / facing / unit, 0.02), -Self.sharpness)
        }
        r += (min(pow(sum, -1 / Self.sharpness) * unit, r) - r) * simd_smoothstep(0, 0.12, t)
        return [cos(angle) * r + lean.x, y, sin(angle) * r + lean.y]
    }

    /// 离石头表面大约多远，毫米。只用来看哪里挡光、哪里薄，不用很准。
    func distance(_ p: SIMD3<Float>) -> Float {
        let height = Self.height, t = p.y / 1000 / height
        guard t < 0.985 else { return max(p.y - height * 1000 * 0.985, simd_length(SIMD2(p.x, p.z)) - 4) }
        let level = max(t, 0), lean = lean * 1000 * level * level
        let q = SIMD2(p.x, p.z) - lean, angle = atan2(q.y, q.x), edge = point(angle: angle, t: level) * 1000
        return (simd_length(q) - simd_distance(SIMD2(edge.x, edge.z), lean)) * 0.8
    }

    private static let sharpness: Float = 16
}
