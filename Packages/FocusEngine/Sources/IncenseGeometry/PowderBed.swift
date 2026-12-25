import simd

/// 模具的外形：圆角方块，圆模只是圆角特别大。
public struct MoldOutline: Equatable, Sendable {
    public var half: SIMD2<Float>
    public var corner: Float

    public init(half: SIMD2<Float>, corner: Float) {
        self.half = half
        self.corner = corner
    }

    /// 到边缘的距离，里面为负。
    public func distance(_ p: SIMD2<Float>) -> Float {
        let q = simd_abs(p) - half + corner
        return simd_length(simd_max(q, .zero)) + min(max(q.x, q.y), 0) - corner
    }
}

/// 撒在模具上的香粉。
///
/// 每一格记香粉有多厚。槽里的粉落在灰面上，板上的粉落在模具表面；
/// 香铲把高出板面的粉往前推，经过槽就掉进去，推出边框的收回香盒。
public struct PowderBed: Sendable {
    private enum Ground: UInt8 { case outside, plate, slot }

    public let grid = FieldGrid(size: 184, half: 0.092)
    public let outline: MoldOutline
    /// 板厚，也是槽深。
    public let thickness: Float
    private var ground: [Ground]
    private var depth: [Float]
    private var slotCount = 0
    private var changed: FieldPatch?
    /// 高出板面、该刮掉的粉：板上的全算，槽里的只算冒出来的那点。开始刮之前一共有多少。
    private var spillAtStart: Float = 0
    private var spill: Float = 0
    private var covered = 0
    /// 有粉的槽格达到这个厚度，才算撒到了。
    private var enough: Float { thickness * 0.35 }

    /// 撒到、刮净到这个比例就算做完。
    public static let coveredEnough: Float = 0.95
    public static let clearedEnough: Float = 0.90

    /// 薄于这个就当作没有。
    private static let visible: Float = 0.00012

    /// 粉从边框往里这么远就算推出去了。
    private static let border: Float = 0.0036

    public init(path: IncensePath, slotWidth: Float, outline: MoldOutline, thickness: Float) {
        self.outline = outline
        self.thickness = thickness
        ground = .init(repeating: .outside, count: grid.count)
        depth = .init(repeating: 0, count: grid.count)
        for y in 0..<grid.size {
            for x in 0..<grid.size where outline.distance(grid.position(x, y)) < -Self.border {
                ground[grid.index(x, y)] = .plate
            }
        }
        // 沿路径盖章，标出哪些格子是槽。
        let steps = Int(path.length / 0.0005)
        for s in 0...steps {
            let p = path.point(at: Float(s) / Float(steps))
            let patch = grid.patch(around: p, radius: slotWidth / 2)
            for y in patch.y0...patch.y1 {
                for x in patch.x0...patch.x1 where simd_distance(p, grid.position(x, y)) < slotWidth / 2 {
                    ground[grid.index(x, y)] = .slot
                }
            }
        }
        slotCount = ground.count { $0 == .slot }
        changed = grid.whole
    }

    /// 槽里撒到粉的比例，0...1。
    public var coveredFraction: Float { Float(covered) / Float(max(slotCount, 1)) }
    /// 板面刮干净了多少，0...1。
    public var clearedFraction: Float { spillAtStart > 0 ? 1 - min(spill / spillAtStart, 1) : 1 }
    /// 槽平均填了多满，0...1。
    public var filledFraction: Float {
        var sum: Float = 0
        for i in depth.indices where ground[i] == .slot { sum += min(depth[i] / thickness, 1) }
        return sum / Float(max(slotCount, 1))
    }

    public mutating func takeChanges() -> FieldPatch? {
        defer { changed = nil }
        return changed
    }

    private mutating func touch(_ patch: FieldPatch) { changed = changed.map { $0.union(patch) } ?? patch }

    /// 香粉表面的高度。没有粉的地方沉到板面（或灰面）下面，就看不见了。
    public func surface(_ i: Int) -> Float {
        let base: Float = ground[i] == .plate ? thickness : 0
        if ground[i] != .outside, base + depth[i] < thickness + 0.0010, isSlotEdgeBuried(i) {
            // 粉漫过了槽口：槽边埋在粉里，不能从接缝里露出一线铜。
            return thickness + 0.0010
        }
        if depth[i] >= Self.visible { return base + depth[i] }
        guard ground[i] == .plate else { return -0.0009 }
        // 旁边的槽里有粉时，只沉到板面下一点，粉面才能一直接到槽壁；否则沉到底，免得从槽里露出锯齿。
        let x = i % grid.size, y = i / grid.size
        for ny in max(y - 1, 0)...min(y + 1, grid.size - 1) {
            for nx in max(x - 1, 0)...min(x + 1, grid.size - 1) {
                let n = grid.index(nx, ny)
                if ground[n] == .slot, depth[n] >= Self.visible { return min(depth[n], thickness - 0.0006) }
            }
        }
        return -0.0009
    }

    /// 这一格挨着槽口，槽里有粉，板面这边也洒了粉。
    private func isSlotEdgeBuried(_ i: Int) -> Bool {
        let x = i % grid.size, y = i / grid.size
        var isSpilled = false, isFilled = false
        for ny in max(y - 1, 0)...min(y + 1, grid.size - 1) {
            for nx in max(x - 1, 0)...min(x + 1, grid.size - 1) {
                let n = grid.index(nx, ny)
                if ground[n] == .plate { isSpilled = isSpilled || depth[n] >= Self.visible * 2 }
                if ground[n] == .slot { isFilled = isFilled || depth[n] >= enough }
            }
        }
        return isSpilled && isFilled
    }

    @inline(__always) private func top(_ i: Int) -> Float { (ground[i] == .plate ? thickness : 0) + depth[i] }

    @inline(__always) private mutating func add(_ i: Int, _ amount: Float) {
        let before = depth[i], after = max(before + amount, 0)
        depth[i] = after
        switch ground[i] {
        case .slot:
            spill += max(after - thickness, 0) - max(before - thickness, 0)
            if before < enough, after >= enough { covered += 1 } else if before >= enough, after < enough { covered -= 1 }
        case .plate: spill += after - before
        case .outside: depth[i] = 0
        }
    }

    // MARK: 撒粉

    /// 香匙从 `a` 移到 `b`，边走边撒。
    /// - Parameters:
    ///   - amount: 这一段一共撒多少，见 `flow`。不给就按走的距离算，一趟正好填满。
    ///   - radius: 粉落下来散得多开。匙头越窄，落得越准。
    public mutating func pour(from a: SIMD2<Float>, to b: SIMD2<Float>, amount: Float? = nil, radius: Float = 0.0064) {
        let distance = simd_distance(a, b)
        let steps = max(Int((distance / 0.0015).rounded(.up)), 1)
        for s in 1...steps {
            let p = simd_mix(a, b, SIMD2(repeating: Float(s) / Float(steps)))
            sprinkle(at: p, amount: (amount ?? distance) / Float(steps), radius: radius)
        }
        slump(grid.patch(around: (a + b) / 2, radius: distance / 2 + radius * 1.9 + 0.002), passes: 4)
    }

    /// 香匙每秒撒下多少。出粉的快慢是一定的，厚薄看手：慢慢走就厚，走快了只有薄薄一层，要再补。
    public static let flow: Float = 0.040

    /// 粉多半落进槽里：落在板上的顺着光滑的铜面滑下去，只留薄薄一层。
    /// 已经堆起来的地方留不住更多，后来的粉往外散。
    private mutating func sprinkle(at p: SIMD2<Float>, amount: Float, radius: Float) {
        // 匙口越窄，一样多的粉落得越集中。
        let layer = 0.62 * amount * max(0.0064 / radius, 1)
        var extra: Float = 0
        for (i, d, clumps) in cells(around: p, radius: radius) {
            let wanted = layer * (ground[i] == .slot ? 1 : 0.22) * (1 - d * d) * clumps
            let kept = min(wanted, max(room(i, clumps) * 0.5, 0))
            add(i, kept)
            extra += wanted - kept
        }
        guard extra > 0 else { return }
        // 放不下的滑到外圈，粉堆只会越摊越大，不会越堆越高。
        let around = cells(around: p, radius: radius * 1.9).filter { room($0.0, $0.2) > 0 }
        for (i, _, clumps) in around { add(i, min(extra / Float(around.count), room(i, clumps) * 0.5)) }
    }

    /// 这一格还能留住多少粉。
    @inline(__always) private func room(_ i: Int, _ clumps: Float) -> Float {
        (ground[i] == .slot ? thickness + Self.slotCrown : Self.plateCrown * clumps) - depth[i]
    }

    /// `p` 周围的格子：第几格、离中心多远（0...1）、这里的粉有多疏密不匀。
    private func cells(around p: SIMD2<Float>, radius: Float) -> [(Int, Float, Float)] {
        let patch = grid.patch(around: p, radius: radius)
        var found: [(Int, Float, Float)] = []
        for y in patch.y0...patch.y1 {
            for x in patch.x0...patch.x1 {
                let i = grid.index(x, y), q = grid.position(x, y), d = simd_distance(p, q) / radius
                guard d < 1, ground[i] != .outside else { continue }
                found.append((i, d, max(0.75 + 0.9 * Noise.fractal(q * 520, octaves: 2, seed: 31), 0.35)))
            }
        }
        return found
    }

    /// 槽里的粉最多冒出板面多高，板面上最多积多厚。
    private static let slotCrown: Float = 0.0011
    private static let plateCrown: Float = 0.0008

    /// 粉面最高的地方比板面高出多少。
    public var peak: Float { depth.indices.reduce(0) { max($0, top($1) - thickness) } }

    /// 堆太陡就往低处滑，槽边的粉会自己掉进槽里。香粉细，坡度只留得住二十几度。
    private mutating func slump(_ patch: FieldPatch, passes: Int) {
        let steepest = grid.cell * 0.45
        for _ in 0..<passes {
            for y in patch.y0...patch.y1 {
                for x in patch.x0...patch.x1 {
                    let i = grid.index(x, y)
                    if x < patch.x1 { level(i, i + 1, steepest) }
                    if y < patch.y1 { level(i, i + grid.size, steepest) }
                }
            }
        }
        touch(patch)
    }

    @inline(__always) private mutating func level(_ i: Int, _ j: Int, _ steepest: Float) {
        let gap = top(i) - top(j)
        guard abs(gap) > steepest else { return }
        let (high, low) = gap > 0 ? (i, j) : (j, i)
        guard ground[low] != .outside else { return }
        let move = min((abs(gap) - steepest) * 0.4, depth[high])
        guard move > 0 else { return }
        add(high, -move)
        add(low, move)
    }

    // MARK: 刮平

    /// 撒完了，开始刮。
    public mutating func beginLeveling() { spillAtStart = max(spill, 1e-6) }

    /// 香铲从 `a` 推到 `b`，铲口和推的方向垂直。
    public mutating func scrape(from a: SIMD2<Float>, to b: SIMD2<Float>, halfWidth: Float) {
        let distance = simd_distance(a, b)
        guard distance > 1e-5 else { return }
        let forward = (b - a) / distance, across = SIMD2(-forward.y, forward.x)
        let step = grid.cell * 0.8
        let steps = max(Int((distance / step).rounded(.up)), 1)
        for s in 1...steps {
            let p = simd_mix(a, b, SIMD2(repeating: Float(s) / Float(steps)))
            let patch = grid.patch(around: p, radius: halfWidth + 0.002)
            for y in patch.y0...patch.y1 {
                for x in patch.x0...patch.x1 {
                    let q = grid.position(x, y) - p, i = grid.index(x, y)
                    guard abs(simd_dot(q, forward)) < grid.cell * 1.3, abs(simd_dot(q, across)) < halfWidth else { continue }
                    let extra = top(i) - thickness
                    guard extra > 0, depth[i] > 0 else { continue }
                    var moved = min(extra, depth[i])
                    add(i, -moved)
                    // 推到铲口前面，先填槽，再铺成一道矮矮的粉浪，一层层往前翻。
                    for reach in Self.wave where moved > 0 {
                        guard let ahead = grid.nearest(grid.position(x, y) + forward * grid.cell * reach) else { break }
                        // 出了边框就收走。
                        if ground[ahead] == .outside { moved = 0; break }
                        let share = min(moved, max(thickness + Self.waveHeight - top(ahead), 0))
                        add(ahead, share)
                        moved -= share
                    }
                    // 浪前也放不下的，铲在铲面上带走。
                }
            }
        }
        slump(grid.patch(around: (a + b) / 2, radius: distance / 2 + halfWidth + 0.006), passes: 3)
    }

    /// 粉浪铺在铲口前面多远（格），最高多高。
    private static let wave: [Float] = [2.8, 4.2, 5.6, 7.0, 8.4]
    private static let waveHeight: Float = 0.0016

    /// 收尾：没填满的槽补平，板面残粉扫净。返回是不是都好了。
    @discardableResult
    public mutating func levelRest(force: Float) -> Bool {
        var worst: Float = 0
        for i in depth.indices {
            switch ground[i] {
            case .slot:
                add(i, (thickness - depth[i]) * force)
                worst = max(worst, abs(thickness - depth[i]))
            case .plate:
                add(i, -depth[i] * force)
                if depth[i] < Self.visible { add(i, -depth[i]) }
                worst = max(worst, depth[i])
            case .outside: break
            }
        }
        touch(grid.whole)
        return worst < 0.00005
    }
}
