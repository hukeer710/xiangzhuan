import simd

/// 一块带法线、切线和贴图坐标的三角网格。切线给法线贴图用。
public struct SurfaceMesh: Sendable {
    public var positions: [SIMD3<Float>] = []
    public var normals: [SIMD3<Float>] = []
    /// 贴图 u 增大的方向。
    public var tangents: [SIMD3<Float>] = []
    /// 贴图 v 增大的方向。
    public var bitangents: [SIMD3<Float>] = []
    public var uvs: [SIMD2<Float>] = []
    public var indices: [UInt32] = []

    public init() {}

    /// 接上另一块网格，可以先做一次变换（旋转、平移、等比缩放）。
    public mutating func append(_ other: SurfaceMesh, transform m: simd_float4x4 = matrix_identity_float4x4) {
        let base = UInt32(positions.count)
        func direction(_ v: SIMD3<Float>) -> SIMD3<Float> {
            let r = m * SIMD4(v, 0)
            return simd_normalize(SIMD3(r.x, r.y, r.z))
        }
        positions += other.positions.map { let r = m * SIMD4($0, 1); return SIMD3(r.x, r.y, r.z) }
        normals += other.normals.map(direction)
        tangents += other.tangents.map(direction)
        bitangents += other.bitangents.map(direction)
        uvs += other.uvs
        indices += other.indices.map { $0 + base }
    }

    /// 加一个四边形（四个已有顶点，按环绕顺序），朝向跟着顶点法线走，逆时针为正面。
    public mutating func addQuad(_ a: UInt32, _ b: UInt32, _ c: UInt32, _ d: UInt32) {
        let (pa, pb, pc, pd) = (positions[Int(a)], positions[Int(b)], positions[Int(c)], positions[Int(d)])
        let face = simd_cross(pc - pa, pd - pb)
        let n = normals[Int(a)] + normals[Int(b)] + normals[Int(c)] + normals[Int(d)]
        if simd_dot(face, n) >= 0 {
            indices += [a, b, c, a, c, d]
        } else {
            indices += [a, c, b, a, d, c]
        }
    }
}

extension SurfaceMesh {
    /// 挪动过顶点以后，按现在的形状重新算法线和切线。位置相同的顶点（接缝）算在一起，不会露出一道缝。
    public mutating func relight() {
        func key(_ p: SIMD3<Float>) -> SIMD3<Int32> { SIMD3<Int32>((p * 1e6).rounded(.toNearestOrAwayFromZero)) }
        var sums: [SIMD3<Int32>: SIMD3<Float>] = [:]
        for t in stride(from: 0, to: indices.count, by: 3) {
            let (a, b, c) = (positions[Int(indices[t])], positions[Int(indices[t + 1])], positions[Int(indices[t + 2])])
            let face = simd_cross(b - a, c - a)
            for p in [a, b, c] { sums[key(p), default: .zero] += face }
        }
        for i in positions.indices {
            guard let sum = sums[key(positions[i])], simd_length(sum) > 1e-14 else { continue }
            let n = simd_normalize(sum)
            normals[i] = n
            let t = tangents[i] - n * simd_dot(tangents[i], n)
            guard simd_length(t) > 1e-6 else { continue }
            tangents[i] = simd_normalize(t)
            let b = simd_cross(n, tangents[i])
            bitangents[i] = simd_dot(b, bitangents[i]) < 0 ? -b : b
        }
    }
}

// MARK: - 旋转体

extension SurfaceMesh {
    /// 旋转体。轮廓的约定和 `LatheMesh` 一样：外侧向上走、内侧向下走，重复一个点就是硬边。
    ///
    /// 贴图横向绕一圈，纵向按轮廓的长度从 0 到 1。
    /// - Parameter lobes: 花口：在某个高度、某个角度上半径乘多少。只应随高度缓慢变化。
    public static func lathe(
        profile: [SIMD2<Float>],
        segments: Int,
        lobes: ((_ angle: Float, _ height: Float) -> Float)? = nil
    ) -> SurfaceMesh {
        let base = LatheMesh(profile: profile, segments: segments)
        var arc: [Float] = [0]
        for i in 1..<profile.count { arc.append(arc[i - 1] + simd_distance(profile[i - 1], profile[i])) }
        let total = max(arc.last!, 1e-9)

        var mesh = SurfaceMesh()
        mesh.positions = base.positions
        mesh.normals = base.normals
        mesh.indices = base.indices
        for i in profile.indices {
            for j in 0...segments {
                let k = i * (segments + 1) + j
                let angle = Float(j) / Float(segments) * 2 * .pi
                let (c, s) = (cos(angle), sin(angle))
                let around = SIMD3<Float>(-s, 0, c)
                var tangent = around
                if let lobes {
                    let y = profile[i].y
                    let m = lobes(angle, y)
                    let slope = (lobes(angle + 0.002, y) - lobes(angle - 0.002, y)) / 0.004 / m
                    mesh.positions[k].x *= m
                    mesh.positions[k].z *= m
                    // 半径随角度变化时，表面沿圆周方向倾斜，法线也要跟着偏。
                    let outward = SIMD3<Float>(c, 0, s)
                    tangent = simd_normalize(around + outward * slope)
                    let n = mesh.normals[k]
                    mesh.normals[k] = simd_normalize(n - around * slope * simd_dot(n, outward))
                }
                mesh.tangents.append(tangent)
                mesh.uvs.append([Float(j) / Float(segments), arc[i] / total])
            }
        }
        // 纵向 = 顺着轮廓走的方向：既垂直于法线，又垂直于横向。轮廓外侧向上走时它朝上。
        mesh.bitangents = zip(mesh.normals, mesh.tangents).map { simd_normalize(simd_cross($1, $0)) }
        return mesh
    }

    /// 用几个控制点画出圆顺的轮廓（Catmull-Rom 曲线，经过每个点）。重复的点仍然是硬边。
    public static func smoothProfile(_ points: [SIMD2<Float>], subdivisions: Int = 6) -> [SIMD2<Float>] {
        var runs: [[SIMD2<Float>]] = [[]]
        for p in points {
            if let last = runs.last!.last, simd_distance(last, p) < 1e-7 { runs.append([p]) } else { runs[runs.count - 1].append(p) }
        }
        var result: [SIMD2<Float>] = []
        for run in runs {
            guard run.count > 2 else { result += run; continue }
            for i in 0..<(run.count - 1) {
                let p1 = run[i], p2 = run[i + 1]
                let p0 = i > 0 ? run[i - 1] : 2 * p1 - p2
                let p3 = i + 2 < run.count ? run[i + 2] : 2 * p2 - p1
                for k in 0..<subdivisions {
                    let t = Float(k) / Float(subdivisions)
                    let a = 2 * p1, b = (p2 - p0) * t
                    let c = (2 * p0 - 5 * p1 + 4 * p2 - p3) * (t * t)
                    let d = (3 * p1 - p0 - 3 * p2 + p3) * (t * t * t)
                    result.append(0.5 * (a + b + c + d))
                }
            }
            result.append(run.last!)
        }
        return result
    }
}

// MARK: - 弯管

extension SurfaceMesh {
    /// 沿一条空间曲线扫出的椭圆截面管子，用来做炉耳、灰押的柄。两端收圆。
    /// - Parameters:
    ///   - side: 截面的横向参考方向，不能和曲线平行。
    ///   - radii: 曲线上某处（0...1）截面的两个半径：(沿 side, 垂直 side)。
    public static func tube(
        along points: [SIMD3<Float>],
        side: SIMD3<Float>,
        segments: Int = 20,
        radii: (Float) -> SIMD2<Float>
    ) -> SurfaceMesh {
        precondition(points.count >= 2 && segments >= 3)
        var lengths: [Float] = [0]
        for i in 1..<points.count { lengths.append(lengths[i - 1] + simd_distance(points[i - 1], points[i])) }
        let total = lengths.last!

        // 两端各加几圈半球状收口。
        struct Ring { var center, forward: SIMD3<Float>; var radii: SIMD2<Float>; var tilt, along: Float }
        var rings: [Ring] = []
        let capSteps = 5
        func direction(_ i: Int) -> SIMD3<Float> {
            simd_normalize(points[min(i + 1, points.count - 1)] - points[max(i - 1, 0)])
        }
        let startRadii = radii(0), endRadii = radii(1)
        for k in 0..<capSteps {
            let a = Float(k) / Float(capSteps) * .pi / 2
            rings.append(Ring(center: points[0] - direction(0) * min(startRadii.x, startRadii.y) * cos(a),
                              forward: direction(0), radii: startRadii * max(sin(a), 0.001), tilt: -cos(a), along: 0))
        }
        for i in points.indices {
            rings.append(Ring(center: points[i], forward: direction(i), radii: radii(lengths[i] / total), tilt: 0, along: lengths[i]))
        }
        for k in (0..<capSteps).reversed() {
            let a = Float(k) / Float(capSteps) * .pi / 2
            let last = points.count - 1
            rings.append(Ring(center: points[last] + direction(last) * min(endRadii.x, endRadii.y) * cos(a),
                              forward: direction(last), radii: endRadii * max(sin(a), 0.001), tilt: cos(a), along: total))
        }

        var mesh = SurfaceMesh()
        for ring in rings {
            let across = simd_normalize(side - ring.forward * simd_dot(side, ring.forward))
            let up = simd_cross(ring.forward, across)
            for j in 0...segments {
                let angle = Float(j) / Float(segments) * 2 * .pi
                let (c, s) = (cos(angle), sin(angle))
                mesh.positions.append(ring.center + across * ring.radii.x * c + up * ring.radii.y * s)
                let radial = simd_normalize(across * c * ring.radii.y + up * s * ring.radii.x)
                let flat = max(1 - ring.tilt * ring.tilt, 0).squareRoot()
                let n = simd_normalize(radial * flat + ring.forward * ring.tilt)
                mesh.normals.append(n)
                let t = simd_normalize(-across * s * ring.radii.x + up * c * ring.radii.y)
                mesh.tangents.append(t)
                mesh.bitangents.append(simd_normalize(simd_cross(n, t)))
                mesh.uvs.append([Float(j) / Float(segments), ring.along / 0.1])
            }
        }
        let columns = UInt32(segments + 1)
        for i in 0..<UInt32(rings.count - 1) {
            for j in 0..<UInt32(segments) {
                mesh.addQuad(i * columns + j, i * columns + j + 1, (i + 1) * columns + j + 1, (i + 1) * columns + j)
            }
        }
        return mesh
    }
}

// MARK: - 灰面

extension SurfaceMesh {
    /// 圆形的灰面：俯视的极坐标网格，高度由函数给出。贴图按俯视投影，直径对应 0...1。
    ///
    /// 三角形按角度从 0 到 360° 排列，所以只画后面一部分就等于"前面这个扇形已经抹平了"。
    public static func disc(
        radius: Float, rings: Int, segments: Int,
        height: (SIMD2<Float>) -> Float
    ) -> SurfaceMesh {
        var mesh = SurfaceMesh()
        let e: Float = radius / Float(rings) * 0.5
        for j in 0...segments {
            let angle = Float(j) / Float(segments) * 2 * .pi
            let dir = SIMD2(cos(angle), sin(angle))
            for i in 0...rings {
                let p = dir * radius * Float(i) / Float(rings)
                mesh.positions.append([p.x, height(p), p.y])
                let dx = (height(p + [e, 0]) - height(p - [e, 0])) / (2 * e)
                let dz = (height(p + [0, e]) - height(p - [0, e])) / (2 * e)
                mesh.normals.append(simd_normalize([-dx, 1, -dz]))
                mesh.tangents.append(simd_normalize([1, dx, 0]))
                mesh.bitangents.append(simd_normalize([0, -dz, -1]))
                mesh.uvs.append([p.x / radius / 2 + 0.5, 0.5 - p.y / radius / 2])
            }
        }
        let columns = UInt32(rings + 1)
        for j in 0..<UInt32(segments) {
            for i in 0..<UInt32(rings) {
                mesh.addQuad(j * columns + i, j * columns + i + 1, (j + 1) * columns + i + 1, (j + 1) * columns + i)
            }
        }
        return mesh
    }
}

// MARK: - 噪声

/// 固定的平滑噪声，同样的输入永远得到同样的结果。
public enum Noise {
    /// 0...1 的伪随机数。
    public static func hash(_ x: Int, _ y: Int = 0, seed: Int = 0) -> Float {
        var h = UInt64(bitPattern: Int64(x &* 374_761_393 &+ y &* 668_265_263 &+ seed &* 1_442_695_041))
        h = (h ^ (h >> 30)) &* 0xBF58_476D_1CE4_E5B9
        h = (h ^ (h >> 27)) &* 0x94D0_49BB_1331_11EB
        h ^= h >> 31
        return Float(h >> 40) / Float(1 << 24)
    }

    /// 二维平滑噪声，约 -1...1。
    public static func value(_ p: SIMD2<Float>, seed: Int = 0) -> Float {
        let f = SIMD2(p.x.rounded(.down), p.y.rounded(.down))
        let (x, y) = (Int(f.x), Int(f.y))
        var t = p - f
        t = t * t * (3 - 2 * t)
        let a = simd_mix(hash(x, y, seed: seed), hash(x + 1, y, seed: seed), t.x)
        let b = simd_mix(hash(x, y + 1, seed: seed), hash(x + 1, y + 1, seed: seed), t.x)
        return simd_mix(a, b, t.y) * 2 - 1
    }

    /// 几层噪声叠加，层层变细。
    public static func fractal(_ p: SIMD2<Float>, octaves: Int, seed: Int = 0) -> Float {
        var sum: Float = 0, amplitude: Float = 0.5, q = p
        for i in 0..<octaves {
            sum += value(q, seed: seed + i) * amplitude
            q = SIMD2(q.x * 1.7 - q.y * 1.1, q.x * 1.1 + q.y * 1.7)
            amplitude *= 0.5
        }
        return sum
    }
}
