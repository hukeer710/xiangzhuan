import simd

/// 香粉压成的粉脊：沿香篆路径的一条细长土埂，两侧是松散的斜坡，脚下掉着零星粉粒。
///
/// 三角形按路径顺序排列，`indexOffsets[k]` 是第 k 个截面之前的索引数，
/// 所以"只画进度 a 到 b 之间的一段"只需要换索引范围，不用重建网格。
public struct RidgeMesh: Sendable {
    public struct Shape: Sendable {
        public var width: Float
        public var height: Float
        /// 边缘有多不整齐，0 = 笔直。
        public var roughness: Float
        /// 每个截面掉落的粉粒数（平均）。
        public var crumbs: Float
        public var seed: Int
        /// 细做：截面更密，顶面刮平，肩上一粒粒地掉渣；大小和模具的槽一样，起篆前后图案不变。
        public var isFine: Bool
        /// 塌了多少：0 = 刚起篆，顶是平的；1 = 烧成灰，塌成圆圆的一条。只有细做时有用。
        public var slump: Float

        public init(width: Float, height: Float, roughness: Float, crumbs: Float, seed: Int = 1, isFine: Bool = false, slump: Float = 0) {
            self.width = width
            self.height = height
            self.roughness = roughness
            self.crumbs = crumbs
            self.seed = seed
            self.isFine = isFine
            self.slump = slump
        }
    }

    public private(set) var surface = SurfaceMesh()
    /// 长度 = 截面数。最后一个等于索引总数。
    public private(set) var indexOffsets: [Int] = []
    public var stations: Int { indexOffsets.count }

    /// 截面形状：(横向位置 -1...1, 高度 0...1)。粉是从模具里脱出来的：顶面刮平，两壁陡，肩上塌掉一点，脚下散开薄薄一层。
    private static let section: [SIMD2<Float>] = [
        [-1.34, -0.03], [-1.10, 0.06], [-0.98, 0.26], [-0.91, 0.68], [-0.78, 0.92], [-0.36, 0.98],
        [0.36, 0.98], [0.78, 0.92], [0.91, 0.68], [0.98, 0.26], [1.10, 0.06], [1.34, -0.03],
    ]

    /// 细做的截面：顶上是平的，肩塌圆了，边坡一路斜到灰面。脚不能宽过模具的槽，不然一起篆图案就散开了。
    private static let fineSection: [SIMD2<Float>] = {
        let left: [SIMD2<Float>] = [
            [-1.10, -0.03], [-1.05, 0.03], [-1.00, 0.11], [-0.95, 0.24], [-0.90, 0.41], [-0.845, 0.60],
            [-0.785, 0.78], [-0.715, 0.91], [-0.63, 0.98], [-0.50, 1.0], [-0.34, 1.0], [-0.17, 1.0],
        ]
        return left + [[0, 1]] + left.reversed().map { [-$0.x, $0.y] }
    }()

    /// - Parameters:
    ///   - range: 只生成路径上这一段（进度 0...1）。
    ///   - step: 截面间距（米）。
    ///   - textureLength: 贴图沿路径方向一格多长；nil = 整段正好铺一次 0...1（横向也铺 0...1）。
    ///   - blend: 每个截面可以换一种宽高和粗糙度，用于燃烧前沿从灰过渡到粉。参数是段内 0...1。
    public init(
        path: IncensePath, range: ClosedRange<Float> = 0...1, shape: Shape,
        step: Float = 0.0006, textureLength: Float? = 0.04,
        blend: ((Float) -> Shape)? = nil
    ) {
        let start = range.lowerBound * path.length, end = range.upperBound * path.length
        let span = max(end - start, 1e-5)
        let count = max(Int((span / step).rounded(.up)) + 1, 2)
        let isFine = shape.isFine
        let section = isFine ? Self.fineSection : Self.section
        let k = section.count
        columns = k

        for i in 0..<count {
            let t = Float(i) / Float(count - 1)
            let s = start + span * t
            let shape = blend?(t) ?? shape
            // 细做时拐角放圆一点：粉堆不出刀口一样的尖角，截面也不会挤在一起。
            let d: Float = isFine ? 0.0013 : 0.0004
            let ahead = path.point(at: min((s + d) / path.length, 1)), behind = path.point(at: max((s - d) / path.length, 0))
            var center = path.point(at: s / path.length)
            if isFine, s > d, s < path.length - d { center = center * 0.5 + (ahead + behind) * 0.25 }
            let forward = isFine ? Self.easedDirection(path, at: s, window: 0.0016) : simd_normalize(ahead - behind)
            let side = SIMD2(-forward.y, forward.x)

            // 整条路径的两头收成圆头。细做时圆头伸到路径外面，和模具的槽一样长。
            var edge = min(s, path.length - s) / (shape.width * 0.5)
            if isFine {
                edge *= 2
                if edge < 1 {
                    let out = (1 - edge) * shape.width * 0.5
                    center = s < path.length / 2 ? path.point(at: 0) - forward * out : path.point(at: 1) + forward * out
                }
            }
            let taper = edge >= 1 ? 1 : max(1 - (1 - edge) * (1 - edge), 0).squareRoot()

            var unrolled: Float = 0
            for (j, c) in section.enumerated() {
                // 噪声按路径上的绝对位置取，切成几段后仍然对得上。
                let n1 = Noise.value([s / 0.0022, Float(j) * 0.55], seed: shape.seed)
                let n2 = Noise.value([s / 0.0009, Float(j) * 1.3], seed: shape.seed + 9)
                let slow = Noise.value([s / 0.009, c.x > 0 ? 7 : 3], seed: shape.seed + 5)
                let wobble = (0.5 * n1 + 0.35 * n2 + 0.3 * slow) * shape.roughness
                var across = c.x * shape.width * 0.5 * (1 + wobble * 0.13) * taper
                var y = c.y * shape.height * (1 + (0.45 * n1 + 0.55 * n2) * shape.roughness * 0.11) * taper
                if isFine {
                    let grain = Noise.value([s / 0.00042, Float(j) * 0.9], seed: shape.seed + 21)
                    let bite = Noise.value([s / 0.0016, c.x > 0 ? 31 : 13], seed: shape.seed + 33)
                    let reach = abs(c.x)
                    // 顶面是铲平的，只有粉粒的起伏；肩上缺一块少一块；脚下时远时近。
                    let shoulder = max(1 - abs(reach - 0.74) / 0.14, 0)
                    let foot = max((reach - 0.90) / 0.20, 0)
                    let dome = max(1 - pow(min(reach / 1.10, 1), 2.2), min(c.y, 0))
                    let profile = c.y + (min(dome, c.y + 0.12) - c.y) * shape.slump
                    y = profile * shape.height * (1 + (0.012 * n1 + 0.012 * grain) * shape.roughness) * taper
                    y -= shoulder * max(bite - 0.15, 0) * 0.22 * shape.height * shape.roughness * taper
                    across = c.x * shape.width * 0.5 * (1 + (0.030 * n1 + 0.016 * n2 + 0.010 * grain) * shape.roughness) * taper
                    across *= 1 + foot * (0.020 * slow + 0.025 * n2 + 0.020 * bite) * shape.roughness
                }
                let p = center + side * across
                let p3 = SIMD3(p.x, y, p.y)
                surface.positions.append(p3)
                if let textureLength {
                    // 沿截面展开着铺，侧面的颗粒才不会被拉长。
                    if j > 0 { unrolled += simd_distance(p3, surface.positions[surface.positions.count - 2]) }
                    surface.uvs.append([s / textureLength, unrolled / textureLength])
                } else {
                    surface.uvs.append([t, Float(j) / Float(k - 1)])
                }
            }
        }
        computeNormals(stations: count, columns: k)

        for i in 0..<count {
            indexOffsets.append(surface.indices.count)
            guard i < count - 1 else { break }
            for j in 0..<(k - 1) {
                let a = UInt32(i * k + j), c = UInt32((i + 1) * k + j)
                surface.addQuad(a, a + 1, c + 1, c)
            }
            guard textureLength != nil else { continue }
            let s = start + span * Float(i) / Float(count - 1)
            if isFine {
                let scattered = Int(shape.crumbs * 3 + Noise.hash(i, 3, seed: shape.seed))
                for n in 0..<scattered { addCrumb(station: i, path: path, s: s, shape: shape, piece: n) }
            } else if Noise.hash(i, 3, seed: shape.seed) < shape.crumbs {
                addCrumb(station: i, path: path, s: s, shape: shape)
            }
        }
    }

    /// 贴图改成按俯视铺一整张，图边离正中 `half` 米。侧面照样展开着铺，颗粒不会拉成一条条的。
    public func spread(over half: Float) -> SurfaceMesh {
        var flat = surface
        func uv(_ p: SIMD2<Float>) -> SIMD2<Float> { [0.5 + p.x / half / 2, 0.5 - p.y / half / 2] }
        // 脊上的一排排截面在前，散落的碎粒在后。
        let k = columns
        for i in 0..<stations {
            let row = i * k..<(i + 1) * k
            let a = surface.positions[row.lowerBound], b = surface.positions[row.upperBound - 1]
            let center = SIMD2(a.x + b.x, a.z + b.z) / 2, wide = SIMD2(b.x - a.x, b.z - a.z)
            let side = simd_length(wide) > 1e-9 ? simd_normalize(wide) : [1, 0], forward = SIMD2(side.y, -side.x)
            var reached: [Float] = [0]
            for j in row.dropFirst() { reached.append(reached[reached.count - 1] + simd_distance(surface.positions[j], surface.positions[j - 1])) }
            // 侧面展开比粉脊宽，往回收一些：不收会取到旁边那条线的颜色，收足了颗粒会拉成条纹。
            let middle = reached[k - 1] / 2, shrink = middle > 1e-9 ? (simd_length(wide) / 2 / middle).squareRoot() : 1
            for (j, v) in row.enumerated() {
                flat.uvs[v] = uv(center + side * (reached[j] - middle) * shrink)
                let along = surface.tangents[v], across = surface.bitangents[v]
                flat.tangents[v] = along * forward.x + across * side.x
                flat.bitangents[v] = -(along * forward.y + across * side.y)
            }
        }
        for v in stations * k..<surface.positions.count { flat.uvs[v] = uv([surface.positions[v].x, surface.positions[v].z]) }
        return flat
    }

    /// 进度 `fraction`（按整条路径算）对应的索引位置。
    /// - Parameter rule: 落在两个截面之间时往哪边取。要和相邻的一段接上时，取多一点，宁可重叠也不留缝。
    public func indexOffset(at fraction: Float, rounding rule: FloatingPointRoundingRule = .toNearestOrEven) -> Int {
        let f = fraction <= 0 ? 0 : fraction >= 1 ? 1 : (fraction + overhang) / (1 + 2 * overhang)
        return indexOffsets[Int((f * Float(stations - 1)).rounded(rule))]
    }

    /// 两头各伸出路径多远，按路径长度的几成算。
    private var overhang: Float = 0

    /// 一排截面有几个点。
    private var columns = 0

    /// 贴在灰面上的一条带子，比粉脊宽，给脚下的细粉和贴地的暗影用。
    /// 贴图上 0.5 是正中，1 是离路径 `reach` 的地方，两边、两头都按这个距离算；沿路径一格是 8 个 `reach`。
    public init(skirtAlong path: IncensePath, reach: Float, height: Float, step: Float = 0.0006) {
        overhang = reach / path.length
        let count = Int(((path.length + 2 * reach) / step).rounded(.up)) + 1, k = 13
        for i in 0..<count {
            let s = -reach + (path.length + 2 * reach) * Float(i) / Float(count - 1)
            let beyond = max(-s, s - path.length, 0)
            let forward = Self.easedDirection(path, at: min(max(s, 0), path.length), window: 0.0016), side = SIMD2(-forward.y, forward.x)
            let center = path.point(at: min(max(s / path.length, 0), 1)) + forward * (s < 0 ? s : beyond)
            for j in 0..<k {
                let x = Float(j) / Float(k - 1) * 2 - 1
                let p = center + side * x * reach
                let away = min((x * x + (beyond / reach) * (beyond / reach)).squareRoot(), 1)
                surface.positions.append([p.x, height, p.y])
                surface.normals.append([0, 1, 0])
                surface.tangents.append([forward.x, 0, forward.y])
                surface.bitangents.append([side.x, 0, side.y])
                surface.uvs.append([s / (8 * reach), 0.5 + away / 2])
            }
        }
        for i in 0..<count {
            indexOffsets.append(surface.indices.count)
            guard i < count - 1 else { break }
            for j in 0..<(k - 1) {
                let a = UInt32(i * k + j), c = UInt32((i + 1) * k + j)
                surface.addQuad(a, a + 1, c + 1, c)
            }
        }
    }

    /// 前后 `window` 米里走向的平均。遇到尖角时一点点匀着转过去，外沿就是一段圆弧，不会切成一刀平的。
    private static func easedDirection(_ path: IncensePath, at s: Float, window: Float) -> SIMD2<Float> {
        let samples = 9, e: Float = 0.0001
        var first: Float = 0, sum: Float = 0, previous: Float = 0
        for i in 0..<samples {
            let x = min(max(s + window * (Float(i) / Float(samples - 1) * 2 - 1), e), path.length - e)
            let d = path.point(at: (x + e) / path.length) - path.point(at: (x - e) / path.length)
            var angle = atan2(d.y, d.x)
            if i == 0 { first = angle } else {
                while angle - previous > .pi { angle -= 2 * .pi }
                while angle - previous < -.pi { angle += 2 * .pi }
            }
            previous = angle
            sum += angle - first
        }
        let mean = first + sum / Float(samples)
        return [cos(mean), sin(mean)]
    }

    /// 由相邻顶点算出平滑的法线和切线。
    private mutating func computeNormals(stations: Int, columns k: Int) {
        for i in 0..<stations {
            for j in 0..<k {
                func at(_ i: Int, _ j: Int) -> SIMD3<Float> {
                    surface.positions[min(max(i, 0), stations - 1) * k + min(max(j, 0), k - 1)]
                }
                let along = at(i + 1, j) - at(i - 1, j), across = at(i, j + 1) - at(i, j - 1)
                var n = simd_cross(along, across)
                if n.y < 0 { n = -n }
                n = simd_length(n) > 1e-14 ? simd_normalize(n) : [0, 1, 0]
                let t = simd_length(along) > 1e-9 ? simd_normalize(along - n * simd_dot(along, n)) : [1, 0, 0]
                surface.normals.append(n)
                surface.tangents.append(t)
                let b = simd_cross(n, t)
                surface.bitangents.append(simd_dot(b, across) >= 0 ? b : -b)
            }
        }
    }

    /// 落在脚边的一粒粉：一个压扁的小八面体。
    private mutating func addCrumb(station i: Int, path: IncensePath, s: Float, shape: Shape, piece: Int = 0) {
        func r(_ k: Int) -> Float { Noise.hash(i, 20 + k + piece * 11, seed: shape.seed) }
        let forward = simd_normalize(path.point(at: (s + 0.0004) / path.length) - path.point(at: (s - 0.0004) / path.length))
        let sign: Float = r(0) < 0.5 ? -1 : 1
        // 细做时大多落在脚边，零星几粒滚得远。
        let reach = shape.width * (shape.isFine ? 0.50 + 0.45 * r(1) * r(2) * r(7) + 0.08 * r(8) : 0.52 + 0.42 * r(1) * r(2))
        let c = path.point(at: s / path.length) + SIMD2(-forward.y, forward.x) * sign * reach
        let size = shape.isFine ? 0.00010 + 0.00026 * r(3) * r(4) : 0.00016 + 0.00030 * r(3) * r(4)
        let center = SIMD3(c.x, size * 0.35, c.y)
        let spin = r(5) * .pi
        let (cs, sn) = (cos(spin), sin(spin))
        let corners: [SIMD3<Float>] = [[1, 0, 0], [0, 0, 1], [-0.8, 0, 0], [0, 0, -0.9], [0, 0.8, 0]]
        let base = UInt32(surface.positions.count)
        for q in corners {
            let v = SIMD3(q.x * cs - q.z * sn, q.y, q.x * sn + q.z * cs)
            surface.positions.append(center + v * size)
            surface.normals.append(simd_normalize(v + [0, 0.45, 0]))
            surface.tangents.append([1, 0, 0])
            surface.bitangents.append([0, 0, -1])
            surface.uvs.append([s / 0.04 + q.x * 0.01, r(6) + q.z * 0.01])
        }
        for a in 0..<UInt32(4) {
            surface.indices += [base + a, base + 4, base + (a + 1) % 4]
        }
    }
}
