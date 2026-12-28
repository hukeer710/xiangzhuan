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
        /// 细做：截面更密，顶面刮平，肩上一粒粒地掉渣，脚下散得更开。
        public var isFine: Bool

        public init(width: Float, height: Float, roughness: Float, crumbs: Float, seed: Int = 1, isFine: Bool = false) {
            self.width = width
            self.height = height
            self.roughness = roughness
            self.crumbs = crumbs
            self.seed = seed
            self.isFine = isFine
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

    /// 细做的截面：顶上是平的，肩是一道棱，脚下拖着一层薄薄的散粉。
    private static let fineSection: [SIMD2<Float>] = {
        let left: [SIMD2<Float>] = [
            [-1.56, -0.04], [-1.36, 0.02], [-1.20, 0.06], [-1.09, 0.15], [-1.03, 0.36], [-0.99, 0.62],
            [-0.955, 0.86], [-0.925, 0.955], [-0.87, 0.995], [-0.66, 1.0], [-0.42, 1.0], [-0.20, 1.0],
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

            // 整条路径的两头收成圆头。
            let edge = min(s, path.length - s) / (shape.width * 0.5)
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
                    let shoulder = max(1 - abs(reach - 0.93) / 0.12, 0)
                    let foot = max((reach - 1.0) / 0.62, 0)
                    y = c.y * shape.height * (1 + (0.012 * n1 + 0.012 * grain) * shape.roughness) * taper
                    y -= shoulder * max(bite - 0.15, 0) * 0.30 * shape.height * shape.roughness * taper
                    across = c.x * shape.width * 0.5 * (1 + (0.030 * n1 + 0.016 * n2 + 0.010 * grain) * shape.roughness) * taper
                    across *= 1 + foot * (0.26 * slow + 0.10 * n2 + 0.12 * bite)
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

    /// 进度 `fraction`（按整条路径算）对应的索引位置。
    /// - Parameter rule: 落在两个截面之间时往哪边取。要和相邻的一段接上时，取多一点，宁可重叠也不留缝。
    public func indexOffset(at fraction: Float, rounding rule: FloatingPointRoundingRule = .toNearestOrEven) -> Int {
        let i = Int((min(max(fraction, 0), 1) * Float(stations - 1)).rounded(rule))
        return indexOffsets[i]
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
        let reach = shape.width * (shape.isFine ? 0.50 + 0.85 * r(1) * r(2) * r(7) + 0.16 * r(8) : 0.52 + 0.42 * r(1) * r(2))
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
