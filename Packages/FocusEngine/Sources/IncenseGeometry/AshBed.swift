import simd

/// 炉里的香灰：用香箸一道道拨松，再用灰押一下下压平。
///
/// 高度以"压平后的灰面"为 0。压实的格子沉到 `pressedLevel`，画面上就露出下面那层平整的灰。
public struct AshBed: Sendable {
    public static let radius: Float = 0.1025
    /// 算进度时只看这个范围，再往外被炉壁挡着。
    static let workRadius: Float = 0.097
    public static let pressedLevel: Float = -0.0005
    static let highest: Float = 0.0125
    /// 拨松、压平到这个比例就算做完。看着还有没弄到的地方，进度条就不能满；只有零星几格不用抠。
    public static let looseEnough: Float = 0.94
    public static let flatEnough: Float = 0.965

    public let grid = FieldGrid(size: 170, half: AshBed.radius + 0.001)
    public private(set) var heights: [Float]
    private var isStirred: [Bool]
    private var isInside: [Bool]
    private var insideCount = 0
    private var stirredCount = 0
    private var pressedCount = 0
    /// 上次取走之后改过的范围。
    private var changed: FieldPatch?

    /// - Parameter isPressed: true = 上一炉压平的灰面还在；false = 放久了、微微起伏的旧灰。
    public init(isPressed: Bool) {
        let grid = self.grid
        heights = .init(repeating: Self.pressedLevel, count: grid.count)
        isStirred = .init(repeating: false, count: grid.count)
        isInside = .init(repeating: false, count: grid.count)
        for y in 0..<grid.size {
            for x in 0..<grid.size {
                let p = grid.position(x, y), i = grid.index(x, y)
                if !isPressed {
                    let swell = Noise.fractal(p * 26, octaves: 2, seed: 4) * 0.5 + 0.5
                    let clods = Noise.fractal(p * 120, octaves: 3, seed: 11)
                    heights[i] = max(0.0008 + 0.0042 * swell * swell + 0.0011 * clods, 0.0004) + Self.creep(p)
                }
                if simd_length(p) < Self.workRadius { isInside[i] = true; insideCount += 1 }
            }
        }
        pressedCount = isPressed ? insideCount : 0
        changed = grid.whole
    }

    /// 靠近炉壁的一圈灰微微爬高。
    public static func creep(_ p: SIMD2<Float>) -> Float {
        let t = min(max((simd_length(p) - 0.086) / 0.015, 0), 1)
        return 0.0024 * t * t
    }

    /// 拨松的面积占多少，0...1。
    public var stirredFraction: Float { Float(stirredCount) / Float(insideCount) }
    /// 压平的面积占多少，0...1。
    public var pressedFraction: Float { Float(pressedCount) / Float(insideCount) }
    /// 整个灰面都压平了，不用再画松灰。
    public var isFlat: Bool { !heights.contains { $0 > Self.pressedLevel } }

    /// 取走改动过的范围，画面只更新这一块。
    public mutating func takeChanges() -> FieldPatch? {
        defer { changed = nil }
        // 边界上的格子要看邻居，所以多带一圈。
        return changed.map { $0.grown(by: 1, in: grid) }
    }

    /// 画面上灰面的高度。压平和没压平的交界处取邻近几格的平均，边才是圆滑的，不会一格一格地出锯齿。
    public func surface(_ i: Int) -> Float {
        let x = i % grid.size, y = i / grid.size
        guard x > 0, y > 0, x < grid.size - 1, y < grid.size - 1 else { return heights[i] }
        var sum: Float = 0, pressed = 0
        for dy in -1...1 {
            for dx in -1...1 {
                let h = heights[i + dy * grid.size + dx]
                if h <= Self.pressedLevel { pressed += 1 }
                let weight: Float = (dx == 0 ? 2 : 1) * (dy == 0 ? 2 : 1)
                sum += weight * (h <= Self.pressedLevel ? -0.0016 : min(h, 0.0022))
            }
        }
        return pressed == 0 || pressed == 9 ? heights[i] : sum / 16
    }

    private mutating func touch(_ patch: FieldPatch) { changed = changed.map { $0.union(patch) } ?? patch }

    // MARK: 拨灰

    /// 两根香箸的尖端离握持点多远。
    public static let chopstickTips: [SIMD2<Float>] = [[-0.0042, 0.0012], [0.0042, -0.0012]]

    /// 香箸从 `a` 划到 `b`：尖端犁出沟，灰翻到两边，没拨过的地方变得蓬松。
    /// - Parameter spread: 两根箸张得多开，1 = 平常。
    public mutating func stir(from a: SIMD2<Float>, to b: SIMD2<Float>, spread: Float = 1) {
        let distance = simd_distance(a, b)
        let steps = max(Int((distance / 0.002).rounded(.up)), 1)
        for s in 1...steps {
            let p = simd_mix(a, b, SIMD2(repeating: Float(s) / Float(steps)))
            for tip in Self.chopstickTips { plough(p + tip * spread) }
        }
        let middle = (a + b) / 2
        slump(grid.patch(around: middle, radius: distance / 2 + 0.014 + 0.004 * spread), passes: 2)
    }

    private mutating func plough(_ p: SIMD2<Float>) {
        let groove: Float = 0.0024, reach: Float = 0.0095
        let patch = grid.patch(around: p, radius: reach)
        var removed: Float = 0, weight: Float = 0
        for y in patch.y0...patch.y1 {
            for x in patch.x0...patch.x1 {
                let q = grid.position(x, y), i = grid.index(x, y), d = simd_distance(p, q)
                guard d < reach, simd_length(q) < Self.radius else { continue }
                if !isStirred[i] {
                    // 第一次拨到：板结的灰散开，体积变大。
                    isStirred[i] = true
                    if isInside[i] {
                        stirredCount += 1
                        if heights[i] <= Self.pressedLevel { pressedCount -= 1 }
                    }
                    let clods = Noise.fractal(q * 210, octaves: 3, seed: 21)
                    let lumps = Noise.value(q * 75, seed: 8)
                    heights[i] = max(heights[i], 0) + max(0.0036 + 0.0030 * clods + 0.0016 * lumps, 0.0009)
                }
                if d < groove {
                    let floor = 0.0010 + 0.0005 * Noise.value(q * 400, seed: 5) + Self.creep(q)
                    let depth = 1 - (d / groove) * (d / groove)
                    let next = min(heights[i], simd_mix(heights[i], floor, 0.75 * depth))
                    removed += heights[i] - next
                    heights[i] = next
                } else {
                    weight += side(d, groove, reach)
                }
            }
        }
        guard removed > 0, weight > 0 else { touch(patch); return }
        for y in patch.y0...patch.y1 {
            for x in patch.x0...patch.x1 {
                let q = grid.position(x, y), i = grid.index(x, y), d = simd_distance(p, q)
                guard d >= groove, d < reach, simd_length(q) < Self.radius else { continue }
                heights[i] = min(heights[i] + removed * side(d, groove, reach) / weight, Self.highest)
            }
        }
        touch(patch)
    }

    /// 翻出来的灰离沟越近堆得越高。
    @inline(__always) private func side(_ d: Float, _ inner: Float, _ outer: Float) -> Float {
        let t = 1 - (d - inner) / (outer - inner)
        return t * t * t
    }

    /// 太陡的地方会塌下来。压实的格子不接灰：落上去的薄薄一点当场就压进去了。
    private mutating func slump(_ patch: FieldPatch, passes: Int) {
        let steepest = grid.cell * 0.95
        let p = patch.grown(by: 1, in: grid)
        for _ in 0..<passes {
            for y in p.y0...p.y1 {
                for x in p.x0...p.x1 {
                    let i = grid.index(x, y)
                    if x < p.x1 { level(i, i + 1, steepest) }
                    if y < p.y1 { level(i, i + grid.size, steepest) }
                }
            }
        }
        touch(p)
    }

    @inline(__always) private mutating func level(_ i: Int, _ j: Int, _ steepest: Float) {
        let gap = heights[i] - heights[j]
        guard abs(gap) > steepest else { return }
        let (high, low) = gap > 0 ? (i, j) : (j, i)
        let move = (abs(gap) - steepest) * 0.4
        guard heights[high] > Self.pressedLevel else { return }
        heights[high] = max(heights[high] - move, 0.0003)
        if heights[low] > Self.pressedLevel { heights[low] += move }
    }

    // MARK: 压灰

    /// 灰押压在灰上的那一面。
    public enum Blade: Equatable, Sendable {
        /// 圆片。
        case disc(radius: Float)
        /// 扇面：离扇心 `inner...outer`，左右各张开 `halfAngle`。
        case fan(inner: Float, outer: Float, halfAngle: Float)

        /// 从炉心往外最多能送到哪里，再远就碰到炉壁。
        public var farthest: Float {
            switch self {
            case let .disc(radius): AshBed.radius - 0.002 - radius
            case let .fan(_, outer, _): AshBed.radius - 0.002 - outer
            }
        }

        /// 炉子每转一圈，往外送多远：圈和圈之间压着一点边。
        var pitch: Float {
            switch self {
            case let .disc(radius): radius * 1.8
            case .fan: 0.016
            }
        }

        /// 整个灰面大约要转几圈。
        public var turns: Float {
            // 圆片最后要贴着炉壁再走一圈；扇面到头了还要收回来补中间。
            let extra: Float = if case .fan = self { 2.3 } else { 1.95 }
            return farthest / pitch + extra
        }
    }

    /// 灰押压一下。`angle` 是手在灰面上的方向（从 +x 转向 +z），`reach` 是手离炉心多远：
    /// 圆片压在那一点上，扇面从那一点往外张开。
    /// - Parameter force: 这一下压掉多少，0...1。
    public mutating func press(_ blade: Blade, angle: Float, reach: Float, force: Float) {
        let axis = SIMD2(cos(angle), sin(angle)), hand = axis * reach
        let patch: FieldPatch
        switch blade {
        case let .disc(radius): patch = grid.patch(around: hand, radius: radius + 0.010)
        case let .fan(inner, outer, _): patch = grid.patch(around: hand + axis * (inner + outer) / 2, radius: (outer - inner) / 2 + 0.012)
        }
        for y in patch.y0...patch.y1 {
            for x in patch.x0...patch.x1 {
                let i = grid.index(x, y)
                guard heights[i] > Self.pressedLevel else { continue }
                let p = grid.position(x, y), q = p - hand
                let along = simd_dot(q, axis), across = abs(q.y * axis.x - q.x * axis.y)
                // 靠炉壁的最外一圈，压到边上时一带也就实了。
                let atWall = simd_length(p) > Self.workRadius
                switch blade {
                case let .disc(radius):
                    guard simd_length(q) < radius || (atWall && reach + radius > Self.workRadius - 0.002 && along > 0 && across < radius * 0.7) else { continue }
                case let .fan(inner, outer, halfAngle):
                    guard along > 0, across < along * tan(halfAngle), simd_length(q) > inner, simd_length(q) < outer || atWall else { continue }
                }
                flatten(i, force)
            }
        }
        slump(patch, passes: 1)
    }

    /// 灰押架在底下那些灰的尖上：取高的那几处，灰才不会从盘面里戳出来。
    public func height(under blade: Blade, angle: Float, reach: Float) -> Float {
        var found: [Float] = []
        found.reserveCapacity(25)
        let hand = SIMD2(cos(angle), sin(angle)) * reach
        for i in 0..<5 {
            for j in 0..<5 {
                let u = (Float(i) + 0.5) / 5, v = (Float(j) + 0.5) / 5
                let p: SIMD2<Float>
                switch blade {
                case let .disc(radius):
                    p = hand + SIMD2(cos(v * 2 * .pi), sin(v * 2 * .pi)) * radius * u.squareRoot()
                case let .fan(inner, outer, halfAngle):
                    let a = angle + halfAngle * (v * 2 - 1)
                    p = hand + SIMD2(cos(a), sin(a)) * simd_mix(inner, outer, u)
                }
                if let k = grid.nearest(p) { found.append(max(heights[k], 0)) }
            }
        }
        guard !found.isEmpty else { return 0 }
        found.sort()
        return found[found.count * 9 / 10]
    }

    /// 从炉心往外数，第一圈还没压平的灰在多远。全平了返回 nil。
    public func nearestLooseRing() -> Float? {
        let width: Float = 0.006
        let bins = Int((Self.workRadius / width).rounded(.up))
        var total = [Int](repeating: 0, count: bins), loose = total
        for y in 0..<grid.size {
            for x in 0..<grid.size {
                let i = grid.index(x, y)
                guard isInside[i] else { continue }
                let k = min(Int(simd_length(grid.position(x, y)) / width), bins - 1)
                total[k] += 1
                if heights[i] > Self.pressedLevel { loose[k] += 1 }
            }
        }
        return (0..<bins).first { Float(loose[$0]) > Float(total[$0]) * 0.08 }.map { (Float($0) + 0.5) * width }
    }

    /// 收尾：剩下的零星松灰一起慢慢压平。返回是不是全平了。
    @discardableResult
    public mutating func pressRest(force: Float) -> Bool {
        for i in heights.indices where heights[i] > Self.pressedLevel { flatten(i, force) }
        touch(grid.whole)
        return isFlat
    }

    @inline(__always) private mutating func flatten(_ i: Int, _ force: Float) {
        heights[i] -= heights[i] * force
        if heights[i] < 0.00045 {
            heights[i] = Self.pressedLevel
            if isInside[i] { pressedCount += 1 }
        }
    }
}

/// 拿灰押的那只手：炉子在底下转，手自己不动，只在一圈压实后慢慢往外送。
public struct PressingHand: Sendable {
    /// 手离炉心多远。
    public private(set) var reach: Float = 0
    /// 最里面还松着的一圈在哪儿；隔一会儿才重新找一次。
    private var target: Float = 0
    private var untilLook: Float = 0
    /// 扇面送到炉壁了，正往回收，补中间漏掉的。
    private var isReturning = false

    public init() {}

    /// 炉子转过 `turn`（弧度，正负都行）时压下去的灰。`angle` 是手此刻对着灰面的哪个方向。
    public mutating func turn(_ turn: Float, blade: AshBed.Blade, ash: inout AshBed, angle: Float) {
        let steps = max(Int((abs(turn) / 0.06).rounded(.up)), 1), each = turn / Float(steps)
        let force = 1 - pow(1 - 0.38, abs(each) / 0.06)
        for k in 0..<steps {
            untilLook -= abs(each)
            if untilLook <= 0 {
                untilLook = 0.35
                target = ash.nearestLooseRing() ?? blade.farthest
            }
            // 里圈还松着就回头补，否则跟着转动往外送。
            let lead: Float = if case let .disc(radius) = blade { radius * 0.55 } else { 0 }
            let goal: Float
            if case .fan = blade {
                if reach >= blade.farthest { isReturning = true } else if reach <= 0 { isReturning = false }
                goal = isReturning ? 0 : blade.farthest
            } else { goal = target + lead }
            let pace = blade.pitch / (2 * .pi) * abs(each)
            reach += min(max(goal - reach, -pace * 2), pace)
            reach = min(max(reach, 0), blade.farthest)
            ash.press(blade, angle: angle + each * Float(k + 1), reach: reach, force: force)
        }
    }
}
