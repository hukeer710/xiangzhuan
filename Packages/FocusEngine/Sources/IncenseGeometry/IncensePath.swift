import simd

/// 一条香篆：香灰表面上一条连续不断的折线（俯视的 x-z 平面，单位米）。
///
/// 燃烧进度 0...1 对应"沿路径走过的长度 / 总长度"。
/// 同一条路径以后会同时用来生成模具、香粉模型和燃烧贴图。
public struct IncensePath: Equatable, Sendable {
    public let points: [SIMD2<Float>]
    /// 每个点距起点的路径长度。
    public let cumulativeLengths: [Float]

    public var length: Float { cumulativeLengths.last ?? 0 }

    public init(points: [SIMD2<Float>]) {
        precondition(points.count >= 2, "路径至少需要两个点")
        self.points = points
        var lengths: [Float] = [0]
        lengths.reserveCapacity(points.count)
        for i in 1..<points.count {
            lengths.append(lengths[i - 1] + simd_distance(points[i - 1], points[i]))
        }
        cumulativeLengths = lengths
    }

    /// 进度对应的路径上的点。
    public func point(at fraction: Float) -> SIMD2<Float> {
        let (index, t) = locate(fraction)
        return simd_mix(points[index], points[index + 1], SIMD2(repeating: t))
    }

    /// 进度 `from` 到 `to` 之间的那段折线，两端是插值出来的精确位置。
    /// 区间为空时返回空数组。
    public func polyline(from: Float, to: Float) -> [SIMD2<Float>] {
        let lo = clamp(from), hi = clamp(to)
        guard hi > lo else { return [] }
        let (i0, _) = locate(lo)
        let (i1, _) = locate(hi)
        var result = [point(at: lo)]
        if i1 > i0 {
            result.append(contentsOf: points[(i0 + 1)...i1])
        }
        let end = point(at: hi)
        if result.last != end { result.append(end) }
        return result
    }

    /// 把整条路径向一侧平移 `distance`（沿前进方向的左侧为正），用于生成模具两边的壁。
    ///
    /// 拐角处用斜接，保证平移后的线和原路径处处保持同样的距离。
    public func offset(by distance: Float) -> [SIMD2<Float>] {
        func normal(_ a: SIMD2<Float>, _ b: SIMD2<Float>) -> SIMD2<Float> {
            let d = simd_normalize(b - a)
            return SIMD2(-d.y, d.x)
        }
        var result: [SIMD2<Float>] = []
        result.reserveCapacity(points.count)
        for i in points.indices {
            let n: SIMD2<Float>
            if i == 0 {
                n = normal(points[0], points[1])
            } else if i == points.count - 1 {
                n = normal(points[i - 1], points[i])
            } else {
                let n0 = normal(points[i - 1], points[i]), n1 = normal(points[i], points[i + 1])
                let mid = simd_normalize(n0 + n1)
                // 斜接长度 = 距离 / cos(半个拐角)。
                n = mid / max(simd_dot(mid, n0), 0.2)
            }
            result.append(points[i] + n * distance)
        }
        return result
    }

    /// 找到进度所在的线段：返回线段起点下标和线段内的插值比例。
    private func locate(_ fraction: Float) -> (index: Int, t: Float) {
        let target = clamp(fraction) * length
        // 二分查找第一个累计长度 >= target 的点。
        var lo = 1, hi = cumulativeLengths.count - 1
        while lo < hi {
            let mid = (lo + hi) / 2
            if cumulativeLengths[mid] < target { lo = mid + 1 } else { hi = mid }
        }
        let start = cumulativeLengths[lo - 1]
        let segment = cumulativeLengths[lo] - start
        let t = segment > 0 ? (target - start) / segment : 0
        return (lo - 1, min(max(t, 0), 1))
    }

    private func clamp(_ x: Float) -> Float { min(max(x, 0), 1) }
}
