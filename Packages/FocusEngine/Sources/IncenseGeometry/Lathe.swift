import simd

/// 旋转体网格：把一条侧面轮廓线绕 y 轴转一圈，用来生成香炉这类圆形器物。
public struct LatheMesh: Sendable {
    public var positions: [SIMD3<Float>]
    public var normals: [SIMD3<Float>]
    public var indices: [UInt32]

    /// - Parameters:
    ///   - profile: 侧面轮廓，每个点是 (半径, 高度)，单位米。
    ///     沿着器物外表面走：外侧向上、内侧向下，法线就会朝外。
    ///     想要硬边（比如底面和侧面的交界）就把那个点重复一次。
    ///   - segments: 绕一圈分成多少份，越多越圆。
    public init(profile: [SIMD2<Float>], segments: Int) {
        precondition(profile.count >= 2 && segments >= 3)
        let rings = profile.count
        let columns = segments + 1  // 接缝处多一列，方便以后加贴图坐标

        // 轮廓上每个点的二维法线：切线顺时针转 90°。重复的点各自取相邻那一段的方向，形成硬边。
        var profileNormals: [SIMD2<Float>] = []
        for i in 0..<rings {
            let prev = i > 0 ? profile[i - 1] : profile[i]
            let next = i < rings - 1 ? profile[i + 1] : profile[i]
            var tangent = next - prev
            if i > 0, simd_length(profile[i] - prev) < 1e-7 { tangent = next - profile[i] }
            if i < rings - 1, simd_length(next - profile[i]) < 1e-7 { tangent = profile[i] - prev }
            let n = SIMD2(tangent.y, -tangent.x)
            profileNormals.append(simd_length(n) > 0 ? simd_normalize(n) : [0, 1])
        }

        positions = []
        normals = []
        positions.reserveCapacity(rings * columns)
        for i in 0..<rings {
            let (r, y) = (profile[i].x, profile[i].y)
            let (nr, ny) = (profileNormals[i].x, profileNormals[i].y)
            for j in 0..<columns {
                let angle = Float(j) / Float(segments) * 2 * .pi
                let (c, s) = (cos(angle), sin(angle))
                positions.append([r * c, y, r * s])
                normals.append(simd_normalize(SIMD3(nr * c, ny, nr * s)))
            }
        }

        indices = []
        for i in 0..<(rings - 1) {
            for j in 0..<segments {
                let a = UInt32(i * columns + j), b = a + 1
                let c = UInt32((i + 1) * columns + j), d = c + 1
                // 按顶点法线决定三角形朝向，逆时针为正面。
                let pa = positions[Int(a)], pb = positions[Int(b)], pc = positions[Int(c)], pd = positions[Int(d)]
                var face = simd_cross(pc - pa, pb - pa)
                // 轮廓点在轴上时 a、b 重合，改用另一个三角形 (b, c, d) 判断，它和 (a, c, b) 朝向一致。
                if simd_length(face) < 1e-12 { face = simd_cross(pc - pb, pd - pb) }
                let n = normals[Int(a)] + normals[Int(b)] + normals[Int(c)] + normals[Int(d)]
                if simd_dot(face, n) >= 0 {
                    indices += [a, c, b, b, c, d]
                } else {
                    indices += [a, b, c, b, d, c]
                }
            }
        }
    }
}
