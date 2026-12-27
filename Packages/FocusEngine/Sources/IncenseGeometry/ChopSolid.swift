import Dispatch
import simd

/// 印章的外形，写成“离表面有多远”的公式。单位毫米，印面在 y = 0，y 向上。
///
/// 写成公式而不是拼几个零件，印钮和印身才能融成一整块；哪里是棱、哪里是凹、哪里薄得透光，也都能从公式里问出来。
public struct ChopSolid: Sendable {
    public enum Form: Sendable {
        /// 方章，顶上一道拱起的瓦。
        case tile
        /// 素方章，没有钮。
        case plain
        /// 圆章，上头两道弦纹。
        case round
        /// 葫芦形章。
        case gourd
        /// 大方章，顶上卧着一只狮子。
        case beast
        /// 装印章的锦盒。
        case casket
        /// 长方章，顶上浮雕一枝桂花。
        case blossom
        /// 随形章。
        case boulder
    }

    public let form: Form
    /// 印面的半宽、半长。
    public let half: SIMD2<Float>
    /// 印身的高度，不算印钮。
    public var body: Float {
        switch form {
        case .tile, .blossom: 25.3
        case .plain: 34
        case .round: 31
        case .gourd: 29
        case .beast: 19
        case .casket: 21
        case .boulder: ChopBoulder.height * 1000
        }
    }
    /// 棱磨圆了多少。
    public static let round: Float = 1.15

    public init(_ form: Form, half: SIMD2<Float>) { (self.form, self.half) = (form, half) }

    // MARK: 形状

    /// 离表面多远，里面是负的。
    public func distance(_ p: SIMD3<Float>) -> Float {
        switch form {
        case .tile: Self.blend(box(p), strap(p), 2.2)
        case .plain: box(p)
        case .round, .gourd: column(p)
        case .beast: Self.blend(box(p), ChopBeast.distance(p - [0, body, 0]), 1.2)
        case .casket: casket(p)
        case .blossom: min(box(p), max((p.y - body - Self.spray([p.x, p.z])) * 0.62, box(SIMD3(p.x, min(p.y, 12), p.z))))
        case .boulder: ChopBoulder.distance(p)
        }
    }

    /// 表面朝哪边。
    public func normal(_ p: SIMD3<Float>, reach e: Float = 0.03) -> SIMD3<Float> {
        let g = SIMD3(distance(p + [e, 0, 0]) - distance(p - [e, 0, 0]),
                      distance(p + [0, e, 0]) - distance(p - [0, e, 0]),
                      distance(p + [0, 0, e]) - distance(p - [0, 0, e]))
        let l = simd_length(g)
        return l > 1e-9 ? g / l : [0, 1, 0]
    }

    /// 方的印身。底面往下延长，印面另外做。
    private func box(_ p: SIMD3<Float>) -> Float {
        let r = Self.round
        let q = SIMD3(abs(p.x) - half.x, p.y - body, abs(p.z) - half.y) + r
        return simd_length(simd_max(q, .zero)) + min(max(q.x, max(q.y, q.z)), 0) - r
    }

    /// 瓦钮：一条弯过来的宽带，两边各刻一道细线。
    private func strap(_ p: SIMD3<Float>) -> Float {
        let foot = body - 0.6, rise = p.y - foot
        let across = rise > 0 ? simd_length(SIMD2(p.x, rise * 0.86)) : abs(p.x)
        var d = abs(across - Self.strapRadius) - 1.75
        // 正中略厚，像瓦脊。
        d -= 0.35 * exp(-p.z * p.z / 14)
        if across > Self.strapRadius {
            let line = abs(abs(p.z) - 5.3)
            d += 0.34 * exp(-line * line / 0.055)
        }
        let q = SIMD2(d, abs(p.z) - 7.3) + 0.9
        return max(simd_length(simd_max(q, .zero)) + min(max(q.x, q.y), 0) - 0.9, foot - 3 - p.y)
    }
    /// 圆章和葫芦章：一个轮廓往上拉，顶上磨圆。
    private func column(_ p: SIMD3<Float>) -> Float {
        let r = Self.crown
        var d = profile([p.x, p.z])
        if form == .round {
            for y in [body - 7.4, body - 8.9] { d += 0.32 * exp(-(p.y - y) * (p.y - y) / 0.06) }
        }
        let q = SIMD2(d, p.y - body) + r
        return simd_length(simd_max(q, .zero)) + min(max(q.x, q.y), 0) - r
    }
    private static let crown: Float = 3.2

    /// 离印面的轮廓多远。葫芦是上小下大两个圆，腰上收一收。
    func profile(_ p: SIMD2<Float>) -> Float {
        guard form == .gourd else { return simd_length(p) - half.x }
        let low = simd_distance(p, [0, half.y - half.x]) - half.x, top = simd_distance(p, [0, -half.y + half.x * 0.74]) - half.x * 0.74
        return Self.blend(low, top, 5)
    }

    /// 轮廓在这个角度上离中心多远，毫米。
    public func reach(_ angle: Float) -> Float {
        if form == .boulder { return ChopBoulder.reach(angle) * 1000 }
        let d = SIMD2(cos(angle), sin(angle))
        var near: Float = 0, far = simd_length(half) * 1.2
        for _ in 0..<22 {
            let middle = (near + far) / 2
            if profile(d * middle) < 0 { near = middle } else { far = middle }
        }
        return near
    }

    /// 锦盒：盒盖和盒身之间一道缝，前面一条带子，别着一根骨签。
    private func casket(_ p: SIMD3<Float>) -> Float {
        var d = box(p)
        let seam = p.y - Self.seam
        d += 0.55 * exp(-seam * seam / 0.09)
        if p.z > half.y - 2 { d -= 0.45 * Self.ribbon(p) }
        return Self.blend(d, Self.pin(p, half.y), 0.3)
    }
    static let seam: Float = 14
    /// 前面的带子：从盒盖垂到骨签下面一点。
    static func ribbon(_ p: SIMD3<Float>) -> Float { smooth(2.5, 2.1, abs(p.x)) * smooth(9.0, 9.4, p.y) }
    /// 锦盒的大小是固定的，织锦的花要对着正中排。
    public static let casketHalf = SIMD2<Float>(15, 12.5)
    static func pin(_ p: SIMD3<Float>, _ front: Float) -> Float {
        let q = p - [min(max(p.x, -4.2), 4.2), seam - 2.4, front + 1.0]
        return simd_length(q) - 0.95 + 0.012 * p.x * p.x
    }

    static let strapRadius: Float = 7.9

    static func blend(_ a: Float, _ b: Float, _ k: Float) -> Float {
        let h = max(k - abs(a - b), 0) / k
        return min(a, b) - h * h * k * 0.25
    }

    // MARK: 桂花

    private struct Flower { var at: SIMD2<Float>, size: Float, turn: Float, lift: Float }
    private struct Leaf { var from: SIMD2<Float>, to: SIMD2<Float>, bend: Float, width: Float }
    private static let flowers = [
        Flower(at: [-2.4, 1.6], size: 3.9, turn: 0.3, lift: 1.0), Flower(at: [3.0, -1.6], size: 3.6, turn: 1.0, lift: 0.85),
        Flower(at: [-2.2, -5.8], size: 3.1, turn: 0.1, lift: 0.7), Flower(at: [2.9, 5.6], size: 2.8, turn: 0.6, lift: 0.6),
    ]
    private static let leaves = [
        Leaf(from: [-1.2, 3.0], to: [-5.6, 12.6], bend: 1.3, width: 2.3), Leaf(from: [1.2, 5.5], to: [5.2, 13.2], bend: -1.0, width: 2.0),
        Leaf(from: [1.8, -4.0], to: [6.2, -12.6], bend: -1.2, width: 2.3), Leaf(from: [-1.8, -7.0], to: [-5.0, -13.4], bend: 1.0, width: 1.9),
        Leaf(from: [-4.6, 0.4], to: [-7.4, -5.2], bend: -0.8, width: 1.5), Leaf(from: [5.2, 0.5], to: [7.5, 6.2], bend: -0.7, width: 1.4),
    ]
    private static let buds: [SIMD3<Float>] = [[0.6, 9.3, 1.05], [-1.0, -10.4, 1.0], [6.0, -4.9, 0.85], [-6.6, 4.3, 0.9]]

    /// 浮雕在这一点高出多少。
    static func spray(_ p: SIMD2<Float>) -> Float {
        var h: Float = 0
        for leaf in leaves {
            let axis = leaf.to - leaf.from, length = simd_length(axis), along = axis / length
            let q = p - leaf.from, t = simd_dot(q, along) / length
            guard t > -0.05, t < 1.05 else { continue }
            let s = min(max(t, 0), 1), side = q.x * along.y - q.y * along.x - leaf.bend * 4 * s * (1 - s)
            let w = leaf.width * pow(max(sin(.pi * pow(s, 0.85)), 0), 0.8) + 0.25
            let x = abs(side) / w
            guard x < 1.2 else { continue }
            // 叶面两边翘起，中间一道主脉，斜着几道侧脉。
            let veins = 0.5 + 0.5 * cos((t * length - abs(side) * 0.9) * 4.2)
            var top = 0.78 * (1 - smooth(0.66, 1.18, x)) * (0.70 + 0.62 * x) * smooth(-0.03, 0.14, t) * (1 - smooth(0.90, 1.04, t))
            top -= 0.24 * exp(-side * side / 0.035) + 0.07 * pow(veins, 6) * (1 - x)
            h = max(h, top)
        }
        for bud in buds {
            let d = simd_distance(p, [bud.x, bud.y]) / bud.z
            if d < 1 { h = max(h, 0.95 * bud.z * (1 - d * d).squareRoot()) }
        }
        for flower in flowers {
            let q = p - flower.at, r = simd_length(q) / flower.size
            guard r < 1.1 else { continue }
            let a = atan2(q.y, q.x) - flower.turn, petal = abs(cos(2 * a))
            let edge = 0.50 + 0.50 * pow(petal, 0.55), s = r / edge
            // 花瓣往上兜，瓣与瓣之间有一道沟，正中一簇花蕊。
            let cup = 0.55 + 0.75 * s * s
            var top = (1 - smooth(0.70, 1.06, s)) * cup * (0.55 + 0.45 * smooth(0, 0.45, petal)) + 0.18
            top -= 0.10 * exp(-pow(a - (a / (.pi / 2)).rounded() * (.pi / 2), 2) * 90) * smooth(0.2, 0.5, r)
            top = max(top, 1.05 * max(1 - r * r / 0.040, 0).squareRoot())
            h = max(h, top * flower.lift * (1 - smooth(0.90, 1.10, s)))
        }
        return h
    }

    // MARK: 展开

    /// 表面上的一块，展开成一张贴图。
    public struct Chart: Sendable {
        /// 三角形的格数。
        var columns: Int, rows: Int
        /// 贴图的像素。
        var width: Int, height: Int
        var point: @Sendable (Float, Float) -> SIMD3<Float>
        /// 刻着边款的那一面。
        var isFront = false
        /// 表面本来就是公式给的，法线直接从公式量。
        var isSculpted = false
    }

    public func charts() -> [Chart] {
        let solid = self
        switch form {
        case .tile, .blossom, .plain, .beast, .casket:
            let r = Self.round, h = half
            // 从右前方的棱上开始，绕印身一圈；前面单独一张，边款要更清楚。
            let straight = SIMD2(h.x - r, h.y - r) * 2, arc = Float.pi / 2 * r
            let around = 2 * (straight.x + straight.y) + 4 * arc
            let up = body - r, tall = up + arc
            let face: @Sendable (Float, Float) -> SIMD3<Float> = { s, v in
                let (edge, out) = Self.outline(s, straight, r)
                let y = v * tall
                guard y > up else { return [edge.x, y, edge.y] }
                let a = min((y - up) / r, .pi / 2)
                return [edge.x - out.x * r * (1 - cos(a)), up + r * sin(a), edge.y - out.y * r * (1 - cos(a))]
            }
            // 锦盒的面上有带子和骨签，贴上去。
            let isDressed = form == .casket
            let wall: @Sendable (Float, Float) -> SIMD3<Float> = { s, v in
                let p = face(s, v)
                guard isDressed else { return p }
                guard p.z > h.y - 0.01 else { return solid.settle(p, 6) }
                // 正面从外往里找，骨签的边才齐。
                var q = p + [0, 0, 2.6]
                for _ in 0..<40 { q.z -= solid.distance(q) * 0.8 }
                return q
            }
            let front = straight.x + arc
            var list = [
                Chart(columns: isDressed ? 220 : 96, rows: isDressed ? 170 : 72, width: 1024, height: 1024, point: { u, v in wall(-arc / 2 + (1 - u) * front, v) }, isFront: true),
                Chart(columns: 200, rows: isDressed ? 170 : 56, width: 1792, height: 640, point: { u, v in wall(front - arc / 2 + (1 - u) * (around - front), v) }),
            ]
            let flat = SIMD2(h.x - r, h.y - r)
            if form == .blossom {
                list.append(Chart(columns: 190, rows: 320, width: 704, height: 1216) { u, v in
                    let p = SIMD2((u * 2 - 1) * flat.x, (1 - v * 2) * flat.y)
                    return [p.x, solid.body + Self.spray(p), p.y]
                })
            } else if form == .plain || form == .casket {
                list.append(Chart(columns: 40, rows: 40, width: 512, height: 512) { u, v in [(u * 2 - 1) * flat.x, solid.body, (1 - v * 2) * flat.y] })
            } else {
                list.append(Chart(columns: 110, rows: 110, width: 768, height: 768) { u, v in
                    var p = SIMD3((u * 2 - 1) * flat.x, solid.body, (1 - v * 2) * flat.y)
                    // 印钮的脚边慢慢升上去。
                    for _ in 0..<8 { p.y = min(max(p.y - solid.distance(p) * 0.8, solid.body), solid.body + 1.5) }
                    return p
                })
                if form == .beast {
                    list.append(Chart(columns: 260, rows: 280, width: 1536, height: 1536) { u, v in
                        let p = ChopBeast.point(u, v) + [0, solid.body, 0]
                        return p.y > solid.body + 0.05 ? solid.settle(p, 3) : p
                    })
                } else {
                    list.append(Chart(columns: 120, rows: 150, width: 768, height: 1024) { u, v in solid.settle(solid.strapPoint(u, v), 7) })
                }
            }
            return list
        case .round, .gourd:
            // 从印面往上，绕过磨圆的边，一直收到顶上正中。接缝放在背后。
            let r = Self.crown, up = body - r, arc = Float.pi / 2 * r, top = min(half.x, half.y) - r, whole = up + arc + top
            return [Chart(columns: 240, rows: 140, width: 2048, height: 1024, point: { u, v in
                let a = -.pi / 2 - u * 2 * .pi, edge = solid.reach(a), s = v * whole, d = SIMD2(cos(a), sin(a))
                if s <= up { return solid.settle([d.x * edge, s, d.y * edge], 2) }
                if s <= up + arc {
                    let t = (s - up) / r, out = edge - r * (1 - cos(t))
                    return solid.settle([d.x * out, up + r * sin(t), d.y * out], 4)
                }
                let out = (edge - r) * (1 - (s - up - arc) / top)
                return [d.x * out, solid.body, d.y * out]
            }, isFront: true)]
        case .boulder:
            // 接缝放在背后。
            return [Chart(columns: 240, rows: 130, width: 2048, height: 1024, point: { u, v in
                ChopBoulder.point(angle: -.pi / 2 - u * 2 * .pi, t: 1 - (1 - v) * (1 - v) * (1 - v * 0.2)) * 1000
            }, isFront: true, isSculpted: true)]
        }
    }

    /// 把差不多在表面上的点挪到表面上。
    private func settle(_ p: SIMD3<Float>, _ times: Int) -> SIMD3<Float> {
        var q = p
        for _ in 0..<times { q -= normal(q) * distance(q) }
        return q
    }

    /// 圆角方框走到 s 处的位置和朝外的方向。从 +x+z 角的末尾沿 +z 边往 -x 走。
    private static func outline(_ s: Float, _ straight: SIMD2<Float>, _ r: Float) -> (SIMD2<Float>, SIMD2<Float>) {
        let arc = Float.pi / 2 * r, total = 2 * (straight.x + straight.y) + 4 * arc, c = straight / 2
        var s = s.truncatingRemainder(dividingBy: total)
        if s < 0 { s += total }
        let sides: [(Float, SIMD2<Float>, SIMD2<Float>)] = [
            (straight.x, SIMD2(c.x, c.y), SIMD2(0, 1)), (straight.y, SIMD2(-c.x, c.y), SIMD2(-1, 0)),
            (straight.x, SIMD2(-c.x, -c.y), SIMD2(0, -1)), (straight.y, SIMD2(c.x, -c.y), SIMD2(1, 0)),
        ]
        for (length, corner, out) in sides {
            // 朝外的方向转 90° 就是往前走的方向。
            let ahead = SIMD2(-out.y, out.x)
            if s <= length { return (corner + ahead * s + out * r, out) }
            s -= length
            let next = corner + ahead * length
            if s <= arc {
                let a = s / r, d = out * cos(a) + ahead * sin(a)
                return (next + d * r, d)
            }
            s -= arc
        }
        return (sides[0].1 + sides[0].2 * r, sides[0].2)
    }

    /// 印钮还没融进印身之前的样子：u 绕截面一圈，v 从一只脚走到另一只脚。
    private func strapPoint(_ u: Float, _ v: Float) -> SIMD3<Float> {
        let foot = body - 0.6, wide: Float = 7.3, thick: Float = 1.9
        let loop = 4 * (wide + thick)
        // 从里侧正中开始绕，接缝藏在下面。
        var s = u * loop
        let section: SIMD2<Float>
        if s < wide { section = [-thick, s] } else if s < wide + 2 * thick { s -= wide; section = [-thick + s, wide] } else if s < 3 * wide + 2 * thick { s -= wide + 2 * thick; section = [thick, wide - s] } else if s < 3 * wide + 4 * thick { s -= 3 * wide + 2 * thick; section = [thick - s, -wide] } else { s -= 3 * wide + 4 * thick; section = [-thick, -wide + s] }
        let a = (1 - v) * .pi, r = Self.strapRadius + section.x
        return [cos(a) * r, foot + max(sin(a) * r / 0.86, 0), section.y]
    }

    static func smooth(_ a: Float, _ b: Float, _ x: Float) -> Float {
        let t = min(max((x - a) / (b - a), 0), 1)
        return t * t * (3 - 2 * t)
    }

    // MARK: 形状带来的光影

    /// 被周围挡住了多少光：1 是敞开的。
    func openness(_ p: SIMD3<Float>, _ n: SIMD3<Float>) -> Float {
        var shut: Float = 0, weight: Float = 1
        for h in [Float(0.35), 0.8, 1.6, 3.0, 5.2] {
            shut += max(h - distance(p + n * h), 0) / h * weight
            weight *= 0.72
        }
        return max(1 - shut * 0.42, 0)
    }

    /// 棱是正的，凹是负的，约 -1...1。
    func bend(_ p: SIMD3<Float>, _ n: SIMD3<Float>) -> Float {
        let e: Float = 0.7
        let t = simd_normalize(abs(n.y) < 0.8 ? simd_cross(n, [0, 1, 0]) : simd_cross(n, [1, 0, 0])), b = simd_cross(n, t)
        let sum = distance(p + t * e) + distance(p - t * e) + distance(p + b * e) + distance(p - b * e) - 4 * distance(p)
        return min(max(sum / (e * 0.95), -1), 1)
    }

    /// 从这里往里走多久会穿出去：薄的地方透光，1 是最薄。
    func thinness(_ p: SIMD3<Float>, _ n: SIMD3<Float>) -> Float {
        var open: Float = 0
        for h in [Float(2), 4, 7, 11] { open += min(max(1 + distance(p - n * h) / h, 0), 1) }
        return open / 4
    }
}

extension Noise {
    /// 三维平滑噪声，约 -1...1。
    @inline(__always) public static func solid(_ p: SIMD3<Float>, seed: Int = 0) -> Float {
        let f = SIMD3(p.x.rounded(.down), p.y.rounded(.down), p.z.rounded(.down))
        let x = Int32(f.x), y = Int32(f.y), z = Int32(f.z), s = Int32(truncatingIfNeeded: seed)
        var t = p - f
        t = t * t * (3 - 2 * t)
        @inline(__always) func h(_ x: Int32, _ y: Int32, _ z: Int32) -> Float {
            var h = UInt32(bitPattern: x &* 374_761_393 &+ y &* 668_265_263 &+ z &* 1_274_126_177 &+ s &* 1_442_695_041)
            h = (h ^ (h >> 15)) &* 0x85EB_CA77
            h = (h ^ (h >> 13)) &* 0xC2B2_AE3D
            h ^= h >> 16
            return Float(h >> 8) / Float(1 << 24)
        }
        let a = SIMD4(h(x, y, z), h(x, y + 1, z), h(x, y, z + 1), h(x, y + 1, z + 1))
        let b = SIMD4(h(x + 1, y, z), h(x + 1, y + 1, z), h(x + 1, y, z + 1), h(x + 1, y + 1, z + 1))
        let c = a + (b - a) * t.x
        let low = c.x + (c.y - c.x) * t.y, high = c.z + (c.w - c.z) * t.y
        return (low + (high - low) * t.z) * 2 - 1
    }

    public static func solidFractal(_ p: SIMD3<Float>, octaves: Int, seed: Int = 0) -> Float {
        var sum: Float = 0, amplitude: Float = 0.5, q = p
        for i in 0..<octaves {
            sum += solid(q, seed: seed + i) * amplitude
            // 转一个角度再加密，格子才看不出来。
            q = SIMD3(q.x * 1.62 - q.y * 1.17, q.x * 1.17 + q.y * 1.62 + 3.1, q.z * 2.0 + 1.7)
            q = SIMD3(q.x, q.y * 0.86 - q.z * 0.51, q.y * 0.51 + q.z * 0.86)
            amplitude *= 0.5
        }
        return sum
    }
}
