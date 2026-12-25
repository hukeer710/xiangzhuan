import simd

/// 俯视的方格网，每一格记一个高度。灰面、香粉都用它：手碰到哪里，就只改哪里的格子。
public struct FieldGrid: Equatable, Sendable {
    /// 每边多少个点。
    public let size: Int
    /// 方格网半边长（米），中心在原点。
    public let half: Float
    public var cell: Float { 2 * half / Float(size - 1) }
    public var count: Int { size * size }

    public init(size: Int, half: Float) {
        self.size = size
        self.half = half
    }

    @inline(__always) public func index(_ x: Int, _ y: Int) -> Int { y * size + x }
    /// 格点的位置：(x, z)。
    @inline(__always) public func position(_ x: Int, _ y: Int) -> SIMD2<Float> {
        SIMD2(Float(x), Float(y)) * cell - half
    }

    /// 以 `p` 为中心、`radius` 范围内的格子。
    public func patch(around p: SIMD2<Float>, radius: Float) -> FieldPatch {
        let lo = (p - radius + half) / cell, hi = (p + radius + half) / cell
        let limit = Float(size - 1)
        func clamp(_ v: Float) -> Int { Int(min(max(v, 0), limit)) }
        return FieldPatch(x0: clamp(lo.x.rounded(.down)), y0: clamp(lo.y.rounded(.down)),
                          x1: clamp(hi.x.rounded(.up)), y1: clamp(hi.y.rounded(.up)))
    }

    public var whole: FieldPatch { FieldPatch(x0: 0, y0: 0, x1: size - 1, y1: size - 1) }

    /// 离 `p` 最近的格子；在网外返回 nil。
    func nearest(_ p: SIMD2<Float>) -> Int? {
        let q = ((p + half) / cell).rounded(.toNearestOrEven)
        guard q.x >= 0, q.y >= 0, q.x <= Float(size - 1), q.y <= Float(size - 1) else { return nil }
        return index(Int(q.x), Int(q.y))
    }
}

/// 一块矩形的格子，两端都包含。
public struct FieldPatch: Equatable, Sendable {
    public var x0, y0, x1, y1: Int

    func union(_ o: FieldPatch) -> FieldPatch {
        FieldPatch(x0: min(x0, o.x0), y0: min(y0, o.y0), x1: max(x1, o.x1), y1: max(y1, o.y1))
    }
    func grown(by n: Int, in grid: FieldGrid) -> FieldPatch {
        FieldPatch(x0: max(x0 - n, 0), y0: max(y0 - n, 0), x1: min(x1 + n, grid.size - 1), y1: min(y1 + n, grid.size - 1))
    }
}

/// 直接写进显存的顶点。
public struct FieldVertex: Sendable {
    public var position, normal, tangent, bitangent: (Float, Float, Float)
    public var uv: (Float, Float)

    public init(
        position: (Float, Float, Float), normal: (Float, Float, Float),
        tangent: (Float, Float, Float), bitangent: (Float, Float, Float), uv: (Float, Float)
    ) {
        self.position = position
        self.normal = normal
        self.tangent = tangent
        self.bitangent = bitangent
        self.uv = uv
    }
}

extension FieldGrid {
    /// 把 `patch` 里的高度写成顶点，法线由相邻格子的高低算出来。
    /// - Parameter radius: 贴图按俯视投影，这个半径对应 0...1 的一半。
    public func write(_ patch: FieldPatch, radius: Float, to out: UnsafeMutableBufferPointer<FieldVertex>, height: (Int) -> Float) {
        // 改了一格，旁边格子的法线也要跟着变。
        let p = patch.grown(by: 1, in: self)
        for y in p.y0...p.y1 {
            for x in p.x0...p.x1 {
                let i = index(x, y), q = position(x, y)
                let left = height(index(max(x - 1, 0), y)), right = height(index(min(x + 1, size - 1), y))
                let back = height(index(x, max(y - 1, 0))), front = height(index(x, min(y + 1, size - 1)))
                let dx = (right - left) / (2 * cell), dz = (front - back) / (2 * cell)
                let n = simd_normalize(SIMD3<Float>(-dx, 1, -dz))
                let t = simd_normalize(SIMD3<Float>(1, dx, 0)), b = simd_normalize(SIMD3<Float>(0, -dz, -1))
                out[i] = FieldVertex(
                    position: (q.x, height(i), q.y), normal: (n.x, n.y, n.z),
                    tangent: (t.x, t.y, t.z), bitangent: (b.x, b.y, b.z),
                    // 直接写显存时 v 从图片顶端算起。
                    uv: (q.x / radius / 2 + 0.5, 0.5 + q.y / radius / 2)
                )
            }
        }
    }

    /// 满足条件的方格拆成三角形，法线朝上。
    public func triangles(where isInside: (SIMD2<Float>) -> Bool) -> [UInt32] {
        var result: [UInt32] = []
        for y in 0..<(size - 1) {
            for x in 0..<(size - 1) where isInside(position(x, y) + cell / 2) {
                let a = UInt32(index(x, y)), b = a + 1, c = UInt32(index(x, y + 1)), d = c + 1
                result += [a, c, b, b, c, d]
            }
        }
        return result
    }
}
