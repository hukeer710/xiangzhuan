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

    @Test("随形石的表面朝外，没有坏掉的顶点")
    func boulderFacesOutward() {
        let mesh = ChopBoulder.mesh()
        for (p, n) in zip(mesh.positions, mesh.normals) {
            #expect(p.x.isFinite && p.y.isFinite && p.z.isFinite && abs(simd_length(n) - 1) < 1e-3)
            // 石头中心往外看，法线不会朝里。
            #expect(simd_dot(n, p - [-0.001, ChopBoulder.height * 0.4, 0]) > 0)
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
