import IncenseGeometry
import Testing
import simd

struct ChopTests {
    @Test("篆字的笔画都在格子里，并且撑满格子", arguments: Array("七日三旬百桂月元旦"))
    func glyphsFillTheirCell(_ character: Character) throws {
        let strokes = try #require(ChopGlyph.strokes(character))
        #expect(strokes.allSatisfy { $0.count >= 2 })
        let points = strokes.flatMap { $0 }
        #expect(points.allSatisfy { $0.x >= 0 && $0.x <= 1 && $0.y >= 0 && $0.y <= 1 })
        for axis in 0..<2 {
            let values = points.map { $0[axis] }
            #expect(values.max()! - values.min()! > 0.8)
        }
    }

    @Test("随形石的底边和刻字的轮廓对得上")
    func boulderFootMatchesFace() {
        for i in 0..<36 {
            let a = Float(i) / 36 * 2 * .pi, p = ChopBoulder.point(angle: a, t: 0)
            #expect(abs(simd_length(SIMD2(p.x, p.z)) - ChopBoulder.reach(a)) < 1e-6)
        }
    }
}

@Suite("印身")
struct ChopSolidTests {
    static let solids = [ChopSolid(.tile, half: [13, 13]), ChopSolid(.blossom, half: [9.5, 16]), ChopSolid(.boulder, half: [17, 14])]

    @Test("网格贴着表面，法线朝外，三角形朝外", arguments: 0..<3)
    func hugsTheSurface(_ i: Int) {
        let solid = Self.solids[i]
        for surface in solid.surfaces(.jade, note: nil, detail: 0.05) {
            let m = surface.mesh
            var off = 0, bad = 0, flipped = 0
            for (p, n) in zip(m.positions, m.normals) {
                if !(p.x.isFinite && p.y.isFinite && p.z.isFinite && n.x.isFinite) { bad += 1 }
                // 印钮脚底下的那一小块埋在里面，不算。
                if solid.distance(p * 1000) > 0.12, i < 2 { off += 1 }
            }
            for t in stride(from: 0, to: m.indices.count, by: 3) {
                let (a, b, c) = (Int(m.indices[t]), Int(m.indices[t + 1]), Int(m.indices[t + 2]))
                let face = simd_cross(m.positions[b] - m.positions[a], m.positions[c] - m.positions[a])
                if simd_length(face) > 1e-12, simd_dot(simd_normalize(face), m.normals[a]) < -0.3 { flipped += 1 }
            }
            #expect(bad == 0)
            #expect(off < m.positions.count / 100, "浮在外面的顶点：\(off) / \(m.positions.count)")
            #expect(flipped < m.indices.count / 3 / 100, "朝里的三角形：\(flipped)")
        }
    }

    @Test("五种印材的颜色都不越界，也不是一片死色", arguments: ChopSkin.allCases)
    func skinsVary(_ skin: ChopSkin) {
        let surface = Self.solids[0].surfaces(skin, note: nil, detail: 0.08)[0]
        let greens = stride(from: 1, to: surface.color.pixels.count, by: 4).map { Int(surface.color.pixels[$0]) }
        #expect(greens.max()! - greens.min()! > 40)
        #expect(greens.reduce(0, +) / greens.count < 245)
    }
}
