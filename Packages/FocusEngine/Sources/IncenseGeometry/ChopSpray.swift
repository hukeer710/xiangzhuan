import simd

/// 月令印顶上浮雕的那枝花，每个月一种。
///
/// 一枝花由几样东西叠起来：枝、叶、花苞、花、荷叶。每样都回答“这一点高出印身多少毫米”，取最高的。
/// 坐标是印身顶面，毫米：x 向右，y 朝着看的人。
struct ChopSpray: Sendable {
    /// 1 到 12 月。
    static let months = (1...12).map(ChopSpray.init(month:))
    static func of(_ month: Int) -> ChopSpray { months[(month - 1 + 12) % 12] }

    private struct Part: Sendable {
        var middle: SIMD2<Float>, reach: Float
        var height: @Sendable (SIMD2<Float>) -> Float
    }
    private let parts: [Part]

    /// 顶面能刻的地方，出了边就没有了。
    private static let half = SIMD2<Float>(8.35, 14.85)

    func height(_ p: SIMD2<Float>) -> Float {
        let edge = min(Self.half.x - abs(p.x), Self.half.y - abs(p.y))
        guard edge > 0 else { return 0 }
        var h: Float = 0
        for part in parts where simd_distance_squared(p, part.middle) < part.reach * part.reach { h = max(h, part.height(p)) }
        return h * ChopSolid.smooth(0, 0.7, edge)
    }

    // MARK: - 枝叶

    private enum Blade { case veined, sword, plain }

    /// 一片叶子，从叶柄到叶尖。`bend` 是中间往旁边弯出去多少。
    private static func leaf(_ from: SIMD2<Float>, _ to: SIMD2<Float>, bend: Float = 0, width: Float, _ blade: Blade = .veined, lift: Float = 1) -> Part {
        let axis = to - from, length = simd_length(axis), along = axis / length
        return Part(middle: (from + to) / 2, reach: length / 2 + abs(bend) + width + 0.5) { p in
            let q = p - from, t = simd_dot(q, along) / length
            guard t > -0.05, t < 1.05 else { return 0 }
            let s = min(max(t, 0), 1), side = q.x * along.y - q.y * along.x - bend * 4 * s * (1 - s)
            let shape = blade == .sword ? min(s * 5 + 0.45, 1) * pow(1 - s, 0.55) : pow(max(sin(.pi * pow(s, 0.85)), 0), 0.8)
            let w = width * shape + (blade == .veined ? 0.25 : 0.12), x = abs(side) / w
            guard x < 1.2 else { return 0 }
            // 叶面两边翘起，中间一道主脉。
            var top = 0.78 * (1 - ChopSolid.smooth(0.66, 1.18, x)) * (0.70 + 0.62 * x) * ChopSolid.smooth(-0.03, 0.14, t) * (1 - ChopSolid.smooth(0.90, 1.04, t))
            switch blade {
            case .veined:
                // 斜着几道侧脉。
                let veins = 0.5 + 0.5 * cos((t * length - abs(side) * 0.9) * 4.2)
                top -= 0.24 * exp(-side * side / 0.035) + 0.07 * pow(veins, 6) * (1 - x)
            case .sword:
                // 剑一样的叶子，中间起脊，两边各一道平行的脉。
                top = top * 0.75 + 0.30 * max(1 - x * 1.4, 0) * (1 - ChopSolid.smooth(0.90, 1.0, t))
                let line = abs(side) - w * 0.55
                top -= 0.10 * exp(-line * line / 0.012)
            case .plain: break
            }
            return top * lift
        }
    }

    /// 一根枝：几个点连起来，z 是粗细。老枝疙疙瘩瘩的。
    private static func branch(_ points: [SIMD3<Float>], rough: Float = 0) -> [Part] {
        zip(points, points.dropFirst()).map { a, b in
            let from = SIMD2(a.x, a.y), axis = SIMD2(b.x, b.y) - from, length = simd_length(axis)
            return Part(middle: from + axis / 2, reach: length / 2 + max(a.z, b.z) * 1.3) { p in
                let t = min(max(simd_dot(p - from, axis) / (length * length), 0), 1)
                let bump = rough == 0 ? 0 : Noise.solid([p.x * 0.9, p.y * 0.9, 3], seed: 300) * rough
                let r = (a.z + (b.z - a.z) * t) * (1 + bump), d = simd_distance(p, from + axis * t)
                return d < r ? (r * r - d * d).squareRoot() * 0.95 : 0
            }
        }
    }

    /// 花苞或小粒：一头略尖的椭圆，`crease` 是上面的一道缝。
    private static func bud(_ at: SIMD2<Float>, toward angle: Float = 0, _ long: Float, _ wide: Float, crease: Bool = false, base: Float = 0) -> Part {
        let d = SIMD2(cos(angle), sin(angle))
        return Part(middle: at, reach: max(long, wide) + 0.1) { p in
            let q = p - at, x = simd_dot(q, d) / long, y = (q.x * d.y - q.y * d.x) / (wide * (1 - 0.28 * x))
            let r = x * x + y * y
            guard r < 1 else { return 0 }
            return base + wide * (1 - r).squareRoot() - (crease ? 0.16 * exp(-y * y / 0.03) * (1 - r) : 0)
        }
    }

    /// 一张荷叶，叶脉从叶心往外散开，边上起伏。
    private static func pad(_ at: SIMD2<Float>, _ radius: Float, turn: Float) -> Part {
        Part(middle: at, reach: radius * 1.12) { p in
            let q = p - at, a = atan2(q.y, q.x) - turn, r = simd_length(q) / (radius * (1 + 0.045 * sin(a * 5) + 0.025 * sin(a * 8 + 1)))
            guard r < 1.05 else { return 0 }
            let step = 2 * Float.pi / 13, vein = (a - (a / step).rounded() * step) * r * radius
            let wave = 0.10 * sin(a * 13) * r * r
            return (0.30 + 0.48 * r * r + wave + 0.16 * exp(-vein * vein / 0.022) - 0.25 * exp(-r * r / 0.008)) * (1 - ChopSolid.smooth(0.94, 1.03, r))
        }
    }

    // MARK: - 花

    /// 花瓣的样子：圆头、尖头、长条、圆头带缺口、皱边。
    private enum Petal { case round, pointed, strap, notched, ruffled }
    private enum Heart { case stamens(Int, Float), pod, eye, none }
    /// 一圈花瓣：几瓣，多长（和花的大小比），多宽（和长度比），转开几分之一瓣，垫高多少。
    private struct Ring { var count: Int, size: Float = 1, wide: Float, shift: Float = 0, base: Float = 0.15 }

    private static func bloom(_ at: SIMD2<Float>, _ size: Float, turn: Float = 0, lift: Float = 1, _ petal: Petal, _ rings: [Ring], _ heart: Heart) -> Part {
        Part(middle: at, reach: size * 1.1) { p in
            let q = p - at, r = simd_length(q), a = atan2(q.y, q.x)
            guard r < size * 1.08 else { return 0 }
            var h: Float = 0
            for ring in rings {
                let step = 2 * .pi / Float(ring.count), long = size * ring.size, phase = turn + ring.shift * step
                let near = ((a - phase) / step).rounded()
                for k in [near - 1, near, near + 1] {
                    let c = phase + k * step, t = (q.x * cos(c) + q.y * sin(c)) / long, y = q.y * cos(c) - q.x * sin(c)
                    guard t > 0, t < 1 else { continue }
                    var shape: Float = switch petal {
                    case .round, .notched, .ruffled: 2 * (pow(t, 1.45) * (1 - pow(t, 1.45))).squareRoot()
                    case .pointed: pow(sin(.pi * pow(t, 1.15)), 0.85)
                    case .strap: min(0.35 + t * 1.6, 1) * (1 - pow(t, 7)).squareRoot()
                    }
                    if petal == .ruffled { shape *= 1 + 0.07 * sin(t * 26 + k * 2) }
                    let w = max(ring.wide * long * shape, 0.02), x = y / w
                    guard abs(x) < 1.12 else { continue }
                    // 边上留一点斜坡，太陡了会有锯齿。
                    var inside = (1 - ChopSolid.smooth(0.74, 1.10, abs(x))) * (1 - ChopSolid.smooth(1 - 0.32 / long, 1, t))
                    if petal == .notched { inside *= 1 - ChopSolid.smooth(0.82, 0.93, t + 0.13 * exp(-y * y / (0.02 * long * long))) }
                    // 花瓣往上兜；一边压着旁边的那一瓣，叠在一起的边才看得清。
                    var top = ring.base + 0.30 + 0.34 * t + 0.22 * x * x + 0.17 * x
                    top -= petal == .strap ? 0.16 * exp(-x * x / 0.10) : 0.10 * exp(-y * y / 0.03) * (1 - t)
                    if petal == .ruffled { top += 0.07 * sin(x * 9) * t }
                    h = max(h, top * inside)
                }
            }
            let s = r / size
            switch heart {
            case let .stamens(count, long):
                // 一根根花蕊，头上一粒花药。
                let step = 2 * .pi / Float(count), k = ((a - turn) / step).rounded(), c = turn + k * step
                let reach = long * size * (Int(k) % 2 == 0 ? 1 : 0.76), x = q.x * cos(c) + q.y * sin(c), y = q.y * cos(c) - q.x * sin(c)
                if x > 0, x < reach { h = max(h, h + 0.20 * exp(-y * y / 0.012)) }
                let dot = simd_length(SIMD2(x - reach, y)) / 0.30
                if dot < 1 { h = max(h, 0.85 + 0.42 * (1 - dot * dot).squareRoot()) }
                let core = s / 0.11
                if core < 1 { h = max(h, 0.75 + 0.45 * (1 - core * core).squareRoot()) }
            case .pod:
                // 莲蓬：平的顶，一个个莲子孔。
                let pod = s / 0.24
                if pod < 1.05 {
                    var top = 1.45 * (1 - ChopSolid.smooth(0.88, 1.03, pod))
                    for i in 0..<7 {
                        let b = Float(i) * 2 * .pi / 6, hole = i == 6 ? .zero : SIMD2(cos(b), sin(b)) * size * 0.15
                        let d = simd_distance(q, hole)
                        top -= 0.34 * exp(-d * d / 0.05)
                    }
                    h = max(h, top)
                }
            case .eye:
                let core = s / 0.17
                if core < 1 { h = max(h, 0.95 + 0.40 * (1 - core * core).squareRoot() + 0.10 * Noise.solid([q.x * 4, q.y * 4, 0], seed: 310)) }
            case .none: break
            }
            return h * lift
        }
    }

    // MARK: - 十二个月

    private init(month: Int) {
        var list: [Part] = []
        let pi = Float.pi
        switch month {
        case 1:
            // 梅：老枝横斜，没有叶子。
            list += Self.branch([[6.5, 14.8, 1.15], [3.2, 9.0, 1.0], [4.6, 3.0, 0.85], [0.6, -3.4, 0.72], [1.6, -9.0, 0.5], [-1.2, -13.6, 0.3]], rough: 0.4)
            list += Self.branch([[3.4, 8.6, 0.7], [-2.4, 6.4, 0.5], [-5.6, 9.8, 0.28]], rough: 0.3) + Self.branch([[0.8, -3.6, 0.5], [-4.6, -6.6, 0.3], [-6.4, -10.6, 0.2]])
            for (at, size, turn, lift) in [(SIMD2<Float>(-2.6, 4.6), Float(4.1), Float(0.3), Float(1.08)), ([3.4, -1.2], 3.7, 1.0, 1), ([-3.4, -6.4], 3.4, 0.1, 0.95), ([3.6, -10.0], 2.7, 0.7, 0.85)] {
                list.append(Self.bloom(at, size, turn: turn, lift: lift, .round, [Ring(count: 5, wide: 0.52)], .stamens(12, 0.52)))
            }
            for (at, a) in [(SIMD2<Float>(-5.8, 10.4), Float(2)), ([-6.6, -11.6], -2.2), ([-1.6, -14.0], -1.8), ([5.6, 6.2], 0.2)] { list.append(Self.bud(at, toward: a, 1.15, 0.98, crease: true)) }
        case 2:
            // 杏：一簇挤在一起，花瓣头上有个小缺口，刚冒出嫩叶。
            list += Self.branch([[-6.6, 14.6, 0.95], [-3.4, 8.0, 0.8], [-3.8, 0, 0.65], [0.4, -7.6, 0.5], [0, -13.8, 0.28]], rough: 0.3)
            for (at, size, turn, lift) in [(SIMD2<Float>(-3.4, 5.0), Float(4.0), Float(0.2), Float(0.95)), ([3.3, 3.2], 4.2, 0.9, 1.08), ([-2.8, -3.0], 3.9, 0.5, 1.0), ([3.4, -4.8], 3.7, 0.1, 0.95), ([-1.6, -10.0], 3.2, 0.8, 0.9)] {
                list.append(Self.bloom(at, size, turn: turn, lift: lift, .notched, [Ring(count: 5, wide: 0.50)], .stamens(10, 0.40)))
            }
            list += [Self.leaf([2.4, 8.0], [6.6, 13.2], bend: 0.7, width: 1.5), Self.leaf([-0.4, 9.0], [0.8, 14.2], bend: -0.5, width: 1.3), Self.leaf([1.6, -9.0], [6.4, -13.0], bend: -0.8, width: 1.4)]
            list += [Self.bud([5.0, -9.4], toward: -0.6, 1.1, 0.9, crease: true), Self.bud([-6.2, 0.9], toward: 3, 1.1, 0.9, crease: true)]
        case 3:
            // 桃：花瓣尖一点，叶子细长。
            list += Self.branch([[1.0, 14.8, 0.95], [-1.0, 8.0, 0.8], [1.2, 0.5, 0.65], [-0.8, -7.0, 0.5], [1.4, -14.0, 0.28]], rough: 0.25)
            for (a, b, bend) in [(SIMD2<Float>(-1, 8.6), SIMD2<Float>(-7.2, 13.8), Float(1.2)), ([0.8, 9.6], [6.8, 13.6], -1.2), ([2, 1], [7.6, 7.6], -1.0), ([-1.6, -3.4], [-7.6, 1.6], -1.1), ([1.0, -7.4], [7.2, -12.6], 1.2), ([-1, -9.4], [-6.0, -14.2], -1.0)] {
                list.append(Self.leaf(a, b, bend: bend, width: 1.45))
            }
            for (at, size, turn, lift) in [(SIMD2<Float>(-2.2, 5.0), Float(4.5), Float(0.5), Float(1.08)), ([3.2, -2.4], 4.4, 0.0, 1.05), ([-2.6, -7.2], 3.8, 0.9, 0.95)] {
                list.append(Self.bloom(at, size, turn: turn, lift: lift, .pointed, [Ring(count: 5, wide: 0.46)], .stamens(14, 0.44)))
            }
            list += [Self.bud([2.2, -11.0], toward: -1.2, 1.4, 1.0, crease: true), Self.bud([4.4, 5.0], toward: 0.6, 1.3, 0.95, crease: true)]
        case 4:
            // 槐：一串串垂下来的小花，叶子一对一对。
            list += Self.branch([[-7.6, -13.6, 0.9], [-1.0, -11.0, 0.75], [7.6, -12.6, 0.5]], rough: 0.25)
            for (top, end, sway) in [(SIMD2<Float>(-5.0, -11.6), SIMD2<Float>(-5.2, 7.6), Float(-0.5)), ([-0.8, -10.6], [-0.4, 13.2], 0.7)] {
                let n = 15, axis = end - top
                func spine(_ t: Float) -> SIMD2<Float> { top + axis * t + [sway * sin(t * pi), 0] }
                list += Self.branch((0...6).map { let p = spine(Float($0) / 6); return [p.x, p.y, 0.24] })
                for i in 0..<n {
                    let t = 0.08 + 0.92 * Float(i) / Float(n - 1), side: Float = i % 2 == 0 ? 1 : -1, big = 1.62 - 0.95 * t
                    let p = spine(t) + [side * big * 0.78, 0]
                    // 蝶形的小花：两片合着的瓣。
                    list.append(Self.bud(p, toward: pi / 2 - side * 0.75, big, big * 0.70, crease: true, base: 0.12))
                    if i % 3 == 0, i < 11 { list.append(Self.bud(spine(t) + [0, 0.5], toward: pi / 2, big * 0.85, big * 0.62, crease: true, base: 0.35)) }
                }
            }
            // 羽状的复叶，小叶一对一对。
            list += Self.branch([[5.2, -12.0, 0.26], [6.0, -2.0, 0.22], [4.9, 8.6, 0.16]])
            for i in 0..<6 {
                let y = -9.6 + Float(i) * 3.1, x = 5.35 + 0.65 * sin((y + 12) / 20 * pi) - (y > 2 ? (y - 2) * 0.08 : 0)
                list += [Self.leaf([x, y], [x - 2.5, y + 2.3], bend: 0.25, width: 0.95, lift: 0.95), Self.leaf([x, y - 0.3], [min(x + 2.4, 8.2), y + 2.0], bend: -0.25, width: 0.90, lift: 0.95)]
            }
            list.append(Self.leaf([4.9, 8.4], [4.3, 11.8], width: 0.95, lift: 0.95))
        case 5:
            // 蒲：剑叶一丛，中间两支蒲棒。
            for (a, b, bend, w, lift) in [(SIMD2<Float>(-2.2, 14.8), SIMD2<Float>(-7.2, -8.0), Float(-1.6), Float(1.25), Float(0.8)), ([2.4, 14.8], [7.4, -5.0], 1.6, 1.25, 0.8), ([-0.8, 14.8], [-3.6, -14.0], -0.8, 1.35, 1.0),
                                          ([1.4, 14.8], [4.6, -12.6], 0.9, 1.30, 1.0), ([-3.4, 14.8], [-7.6, 2.0], -1.0, 1.05, 1.0), ([3.6, 14.8], [7.6, 4.0], 0.9, 1.0, 1.0)] {
                list.append(Self.leaf(a, b, bend: bend, width: w, .sword, lift: lift * 1.1))
            }
            for (x, y, long) in [(Float(0.5), Float(-6.6), Float(4.2)), (-1.6, 2.4, 3.4)] {
                list += Self.branch([[0.2, 14.8, 0.34], [x, y + long, 0.30]]) + Self.branch([[x, y - long, 0.26], [x + 0.2, y - long - 2.6, 0.12]])
                list.append(Part(middle: [x, y], reach: long + 0.2) { p in
                    // 绒绒的蒲棒，两头圆。
                    let d = SIMD2(p.x - x, max(abs(p.y - y) - long + 1.15, 0)), r = simd_length(d) / 1.15
                    return r < 1 ? 1.35 * (1 - r * r).squareRoot() + 0.05 * Noise.solid([p.x * 5, p.y * 5, 0], seed: 320) : 0
                })
            }
        case 6:
            // 荷：一朵开足的，一张叶，一支箭。
            list += Self.branch([[2.0, 14.8, 0.45], [1.2, 6.0, 0.42], [0.4, 0, 0.4]]) + Self.branch([[-5.0, 14.8, 0.38], [-5.8, 2.0, 0.34], [-5.0, -8.6, 0.32]])
            list += [Self.pad([-1.6, 9.2], 5.7, turn: 0.4), Self.pad([5.0, -11.4], 3.6, turn: 1.3)]
            list.append(Self.bloom([1.0, -1.6], 6.9, turn: 0.2, lift: 1.05, .pointed, [Ring(count: 9, wide: 0.30, base: 0.10), Ring(count: 8, size: 0.78, wide: 0.34, shift: 0.5, base: 0.38), Ring(count: 6, size: 0.54, wide: 0.42, base: 0.62)], .pod))
            list += [Self.bud([-5.0, -10.6], toward: -pi / 2, 2.6, 1.35, crease: true)]
        case 7:
            // 兰：几笔长叶，两朵花。
            for (a, b, bend, w) in [(SIMD2<Float>(0, 14.8), SIMD2<Float>(-7.8, -3.4), Float(-3.4), Float(0.95)), ([0.6, 14.8], [7.8, -0.4], 3.2, 0.95), ([-0.4, 14.8], [-4.4, -13.6], -2.8, 0.9), ([1.0, 14.8], [7.2, -12.6], 2.2, 0.9), ([-1.0, 14.8], [-7.6, 6.8], -1.4, 0.8), ([1.4, 14.8], [7.8, 9.4], 1.0, 0.8)] {
                list.append(Self.leaf(a, b, bend: bend, width: w, .sword))
            }
            list += Self.branch([[0.2, 14.6, 0.32], [-0.6, 5.0, 0.30], [0.6, -8.6, 0.24], [0.2, -12.6, 0.16]])
            for (at, size, lean) in [(SIMD2<Float>(-0.8, 1.6), Float(4.9), Float(0.12)), ([1.2, -7.4], 4.3, -0.2)] {
                // 三片外瓣张开，两片里瓣合着，下面一片唇。
                list.append(Self.bloom(at, size, turn: -pi / 2 + lean, lift: 0.95, .pointed, [Ring(count: 3, wide: 0.24)], .none))
                for side in [Float(-1), 1] {
                    let a = -pi / 2 + lean + side * 0.55
                    list.append(Self.leaf(at, at + SIMD2(cos(a), sin(a)) * size * 0.62, bend: side * 0.35, width: size * 0.17, .plain, lift: 1.45))
                }
                list.append(Self.bud(at + [lean, size * 0.30], toward: pi / 2, size * 0.32, size * 0.21, crease: true, base: 0.35))
            }
            list += [Self.bud([0.1, -13.2], toward: -1.7, 1.3, 0.62), Self.bud([-1.4, -11.4], toward: -2.3, 1.2, 0.58)]
        case 8:
            // 桂：小花四瓣，叶子厚。
            for (a, b, bend, w) in [(SIMD2<Float>(-1.2, 3.0), SIMD2<Float>(-5.6, 12.6), Float(1.3), Float(2.3)), ([1.2, 5.5], [5.2, 13.2], -1.0, 2.0), ([1.8, -4.0], [6.2, -12.6], -1.2, 2.3), ([-1.8, -7.0], [-5.0, -13.4], 1.0, 1.9), ([-4.6, 0.4], [-7.4, -5.2], -0.8, 1.5), ([5.2, 0.5], [7.5, 6.2], -0.7, 1.4)] {
                list.append(Self.leaf(a, b, bend: bend, width: w))
            }
            for (at, size, turn, lift) in [(SIMD2<Float>(-2.4, 1.6), Float(3.9), Float(0.3), Float(1.05)), ([3.0, -1.6], 3.6, 1.0, 0.95), ([-2.2, -5.8], 3.1, 0.1, 0.85), ([2.9, 5.6], 2.8, 0.6, 0.8)] {
                list.append(Self.bloom(at, size, turn: turn, lift: lift, .round, [Ring(count: 4, wide: 0.50)], .eye))
            }
            for b: SIMD3<Float> in [[0.6, 9.3, 1.05], [-1.0, -10.4, 1.0], [6.0, -4.9, 0.85], [-6.6, 4.3, 0.9]] { list.append(Self.bud([b.x, b.y], b.z, b.z)) }
        case 9:
            // 菊：细长的花瓣一层压一层。
            list += Self.branch([[1.6, 14.8, 0.5], [0.4, 6.0, 0.45], [-1.2, -2.0, 0.4]]) + Self.branch([[0.6, 7.0, 0.36], [4.4, 1.0, 0.3], [3.8, -9.0, 0.28]])
            for (a, b, bend, w) in [(SIMD2<Float>(0.6, 8.0), SIMD2<Float>(-6.8, 13.4), Float(0.8), Float(2.3)), ([1.2, 9.4], [7.4, 13.0], -0.6, 1.9), ([4.4, 2.4], [7.8, 7.4], 0.5, 1.6), ([2.0, -8.0], [-5.8, -13.2], 0.7, 2.0)] {
                list.append(Self.leaf(a, b, bend: bend, width: w))
            }
            list.append(Self.bloom([-1.2, 0.8], 6.6, turn: 0.1, lift: 1.02, .strap, [Ring(count: 19, wide: 0.125, base: 0.05), Ring(count: 16, size: 0.78, wide: 0.145, shift: 0.5, base: 0.30), Ring(count: 12, size: 0.56, wide: 0.18, base: 0.55), Ring(count: 8, size: 0.34, wide: 0.27, shift: 0.5, base: 0.78)], .none))
            list.append(Self.bloom([3.9, -9.4], 4.1, turn: 0.4, lift: 0.95, .strap, [Ring(count: 15, wide: 0.15, base: 0.05), Ring(count: 11, size: 0.72, wide: 0.19, shift: 0.5, base: 0.32), Ring(count: 7, size: 0.44, wide: 0.28, base: 0.58)], .none))
        case 10:
            // 芙蓉：大朵重瓣，边是皱的。
            list += Self.branch([[-2.0, 14.8, 0.6], [-0.6, 6.0, 0.5], [2.0, -7.0, 0.42], [3.2, -12.0, 0.3]])
            for (a, b, bend, w) in [(SIMD2<Float>(-1.0, 8.4), SIMD2<Float>(-7.4, 13.6), Float(-0.6), Float(2.4)), ([-0.8, 8.6], [2.0, 14.6], 0.4, 2.1), ([1.0, 7.6], [7.6, 11.6], 0.6, 2.2), ([1.8, -6.8], [-6.6, -10.2], 0.8, 2.3), ([2.2, -8.0], [-1.8, -14.2], 0.5, 1.8)] {
                list.append(Self.leaf(a, b, bend: bend, width: w))
            }
            list.append(Self.bloom([-0.2, 0.8], 7.2, turn: 0.4, lift: 1.05, .ruffled, [Ring(count: 6, wide: 0.52, base: 0.05), Ring(count: 5, size: 0.72, wide: 0.55, shift: 0.5, base: 0.32), Ring(count: 4, size: 0.46, wide: 0.62, base: 0.62)], .eye))
            list += [Self.bud([4.6, -11.0], toward: -0.9, 2.5, 1.7, crease: true, base: 0.1), Self.bud([6.6, -6.0], toward: -0.4, 1.5, 1.1, crease: true)]
        case 11:
            // 葭：芦苇，花穗被风吹向一边。
            for (a, b, bend, w) in [(SIMD2<Float>(-3.0, 14.8), SIMD2<Float>(-7.8, 0.6), Float(-0.8), Float(1.0)), ([-1.6, 9.0], [6.8, 1.4], 1.6, 1.0), ([-2.0, 14.8], [7.4, 8.6], 1.4, 1.05), ([1.4, 14.8], [7.8, 13.0], 0.4, 0.8), ([-2.0, 3.0], [-7.6, -5.6], -0.9, 0.85)] {
                list.append(Self.leaf(a, b, bend: bend, width: w, .sword))
            }
            for (foot, neck, tip) in [(SIMD2<Float>(-2.4, 14.8), SIMD2<Float>(-2.0, -1.0), SIMD2<Float>(3.4, -14.0)), ([0.4, 14.8], [2.6, 3.0], [7.2, -6.0])] {
                list += Self.branch([[foot.x, foot.y, 0.36], [neck.x, neck.y, 0.28]])
                // 花穗：沿着弯下去的梗，一撮撮细穗。
                func spine(_ t: Float) -> SIMD2<Float> { neck + (tip - neck) * SIMD2(t * t * 0.55 + t * 0.45, 1 - (1 - t) * (1 - t) * 0.55 - (1 - t) * 0.45) }
                list += Self.branch((0...5).map { let p = spine(Float($0) / 5); return [p.x, p.y, 0.28 - 0.03 * Float($0)] })
                for i in 0..<26 {
                    let t = Float(i) / 26, side: Float = i % 2 == 0 ? 1 : -1, p = spine(t), ahead = simd_normalize(spine(t + 0.03) - p)
                    let out = SIMD2(-ahead.y, ahead.x) * side, long = (3.6 - 1.9 * t) * (side > 0 ? 1 : 0.8)
                    list.append(Self.leaf(p, p + simd_normalize(ahead + out * (0.62 - 0.2 * t)) * long, bend: 0.25 * side, width: 0.42, .plain, lift: 1.05 + 0.25 * Float(i % 3) / 2))
                }
            }
        default:
            // 腊梅：蜡一样的小花，花瓣尖而多，枝上没有叶子。
            list += Self.branch([[-6.0, 14.8, 1.1], [-3.0, 8.4, 0.95], [-4.4, 1.4, 0.8], [-0.4, -5.0, 0.65], [-1.8, -11.0, 0.45], [0.4, -14.4, 0.25]], rough: 0.4)
            list += Self.branch([[-3.0, 8.0, 0.65], [2.6, 5.0, 0.5], [6.4, 7.6, 0.28]], rough: 0.3) + Self.branch([[-0.6, -5.2, 0.5], [4.6, -7.6, 0.32], [6.2, -12.0, 0.2]])
            for (at, size, turn, lift) in [(SIMD2<Float>(1.8, 3.6), Float(3.9), Float(0.2), Float(1.05)), ([-4.0, 0.4], 3.6, 0.7, 1), ([3.6, -7.0], 3.6, 0.4, 1), ([-3.2, -8.6], 3.2, 0.1, 0.95), ([-0.6, 10.4], 3.1, 0.5, 0.95)] {
                list.append(Self.bloom(at, size, turn: turn, lift: lift, .pointed, [Ring(count: 8, wide: 0.30, base: 0.05), Ring(count: 6, size: 0.60, wide: 0.42, shift: 0.5, base: 0.32)], .eye))
            }
            for (at, a) in [(SIMD2<Float>(6.6, 8.4), Float(1.0)), ([6.4, -12.8], -1.3), ([0.8, -13.6], -1.4), ([1.4, -2.2], -0.4), ([5.6, 11.6], 0.9)] { list.append(Self.bud(at, toward: a, 1.15, 1.0, crease: true)) }
        }
        parts = list
    }
}
