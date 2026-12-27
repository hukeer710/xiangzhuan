import simd

/// 印章上的篆字。系统没有篆书字体，所以按汉印的写法一笔笔画：横平竖直，转角略圆，把格子填满。
///
/// 坐标在 0...1 的格子里，x 向右、y 向下，是盖在纸上看到的方向。首尾相同的笔画是封闭的框。
/// 代码里印章叫 chop，和香篆（seal）分开。
public enum ChopGlyph {
    public typealias Stroke = [SIMD2<Float>]

    public static func strokes(_ character: Character) -> [Stroke]? { table[character] }

    /// 这个字该占多宽：笔画少的让一点给笔画多的。
    public static func breadth(_ character: Character) -> Float {
        switch character {
        case "三": 0.72
        case "旬": 1.28
        default: 1
        }
    }

    private static func box(_ x0: Float, _ y0: Float, _ x1: Float, _ y1: Float) -> Stroke {
        [[x0, y0], [x1, y0], [x1, y1], [x0, y1], [x0, y0]]
    }
    private static func across(_ y: Float, _ x0: Float, _ x1: Float) -> Stroke { [[x0, y], [x1, y]] }
    private static func down(_ x: Float, _ y0: Float, _ y1: Float) -> Stroke { [[x, y0], [x, y1]] }

    private static let table: [Character: [Stroke]] = [
        "七": [across(0.30, 0, 1), [[0.42, 0], [0.42, 0.70], [0.94, 0.70], [0.94, 1]]],
        "日": [box(0.07, 0.03, 0.93, 0.97), across(0.5, 0.07, 0.93)],
        "三": [across(0.05, 0, 1), across(0.5, 0, 1), across(0.95, 0, 1)],
        // 勹里包着日。
        "旬": [[[0.07, 0.46], [0.07, 0.04], [0.95, 0.04], [0.95, 0.97], [0.58, 0.97]],
              box(0.29, 0.25, 0.73, 0.77), across(0.51, 0.29, 0.73)],
        "百": [across(0.04, 0, 1), down(0.5, 0.04, 0.28), box(0.09, 0.28, 0.91, 0.97), across(0.625, 0.09, 0.91)],
        // 木：枝向上托，根向下抱；右边上下两个土。
        "桂": [down(0.215, 0, 1), [[0.03, 0.08], [0.03, 0.34], [0.40, 0.34], [0.40, 0.08]],
              [[0.03, 0.95], [0.03, 0.62], [0.40, 0.62], [0.40, 0.95]],
              down(0.78, 0.02, 0.42), across(0.21, 0.62, 0.94), across(0.42, 0.56, 1),
              down(0.78, 0.56, 0.96), across(0.75, 0.62, 0.94), across(0.96, 0.56, 1)],
        "月": [[[0.04, 1], [0.16, 0.80], [0.16, 0.05], [0.90, 0.05], [0.90, 1]], across(0.35, 0.16, 0.90), across(0.64, 0.16, 0.90)],
        "元": [across(0.05, 0.20, 0.80), across(0.34, 0, 1), [[0.32, 0.34], [0.32, 0.72], [0.05, 0.72], [0.05, 1]],
              [[0.66, 0.34], [0.66, 0.96], [0.97, 0.96], [0.97, 0.70]]],
        "旦": [box(0.15, 0.03, 0.85, 0.68), across(0.355, 0.15, 0.85), across(0.95, 0, 1)],
    ]
}

/// 随形章：一块保留原样的石头。底面磨平了刻字，往上微微收，顶上圆。单位米。
public enum ChopBoulder {
    public static let height: Float = 0.034
    private static let half = SIMD2<Float>(0.0168, 0.0142)

    /// 底面轮廓在这个角度上离中心多远。
    public static func reach(_ angle: Float) -> Float {
        let d = SIMD2(cos(angle), sin(angle))
        // 比椭圆方一点，再加几处高低。
        let q = pow(pow(abs(d.x) / half.x, 2.6) + pow(abs(d.y) / half.y, 2.6), -1 / 2.6)
        return q * (1 + 0.045 * sin(angle * 2 + 0.7) + 0.030 * sin(angle * 3 + 2.1) + 0.014 * sin(angle * 5 + 0.4))
    }

    /// 高度 0...1 处收了多少。
    static func girth(_ t: Float) -> Float {
        let dome = max(1 - pow(max((t - 0.42) / 0.58, 0), 2.3), 0).squareRoot()
        return (1 + 0.035 * sin(.pi * min(t * 1.6, 1))) * dome
    }

    /// 石头表面上的一点。顶上往一边歪。
    public static func point(angle: Float, t: Float) -> SIMD3<Float> {
        let lean = SIMD2<Float>(-0.0034, 0.0012) * t * t
        let d = SIMD2(cos(angle), sin(angle)), y = t * height
        var r = reach(angle) * girth(t)
        // 石头是从矿里敲下来的，有几个大的斜面，棱角磨圆了。
        // 除以差不多大的长度再乘方，免得数字大到溢出。
        let unit: Float = 0.016
        var sum = pow(max(r / unit, 0.02), -Self.sharpness)
        for cut in cuts {
            let facing = d.x * cut.x + d.y * cut.z
            guard facing > 0.05 else { continue }
            sum += pow(max((cut.w - cut.y * y) / facing / unit, 0.02), -Self.sharpness)
        }
        r += (min(pow(sum, -1 / Self.sharpness) * unit, r) - r) * simd_smoothstep(0, 0.12, t)
        return [cos(angle) * r + lean.x, t * height, sin(angle) * r + lean.y]
    }

    /// 敲出来的斜面：(法线, 离中心多远)。
    private static let cuts: [SIMD4<Float>] = [
        SIMD4(0.80, 0.55, 0.24, 0.0228), SIMD4(-0.62, 0.62, 0.48, 0.0230), SIMD4(-0.55, 0.50, -0.67, 0.0205),
        SIMD4(0.30, 0.64, -0.71, 0.0236), SIMD4(0.24, 0.42, 0.88, 0.0195),
    ]
    private static let sharpness: Float = 16

    public static func mesh() -> SurfaceMesh {
        // 顶上收得快，那里多分几圈。
        var mesh = SurfaceMesh.patch(columns: 160, rows: 90) { u, v in
            point(angle: u * 2 * .pi, t: 1 - (1 - v) * (1 - v) * (1 - v * 0.2))
        }
        // 贴图从顶上往四周铺开，绕一圈没有接缝，顶上也不会挤成一点。0.1 米一格。
        for i in mesh.positions.indices {
            let angle = mesh.uvs[i].x * 2 * .pi, p = mesh.positions[i]
            let away = simd_length(SIMD2(p.x, p.z)) + (height - p.y) * 0.55
            mesh.uvs[i] = SIMD2(cos(angle), sin(angle)) * away * 10
        }
        mesh.relight()
        return mesh
    }
}

extension SurfaceMesh {
    /// 由一个公式给出的曲面：u、v 从 0 到 1，贴图坐标就是 (u, v)。法线朝 ∂v × ∂u 那一侧，`isFlipped` 时朝另一侧。
    public static func patch(columns: Int, rows: Int, isFlipped: Bool = false, at point: (Float, Float) -> SIMD3<Float>) -> SurfaceMesh {
        var mesh = SurfaceMesh()
        let e: Float = 0.002
        for j in 0...rows {
            for i in 0...columns {
                let u = Float(i) / Float(columns), v = Float(j) / Float(rows)
                // 收到一点的地方没有切线，退回去一点再量。
                let w = min(max(v, e), 1 - 3 * e)
                let du = point(u + e, w) - point(u - e, w), dv = point(u, w + e) - point(u, w - e)
                let t = simd_normalize(du), n = simd_normalize(simd_cross(dv, du)) * (isFlipped ? -1 : 1)
                mesh.positions.append(point(u, v))
                mesh.normals.append(n)
                mesh.tangents.append(t)
                mesh.bitangents.append(simd_normalize(dv - n * simd_dot(dv, n)))
                mesh.uvs.append([u, v])
            }
        }
        let n = UInt32(columns + 1)
        for j in 0..<UInt32(rows) {
            for i in 0..<UInt32(columns) { mesh.addQuad(j * n + i, j * n + i + 1, (j + 1) * n + i + 1, (j + 1) * n + i) }
        }
        return mesh
    }
}
