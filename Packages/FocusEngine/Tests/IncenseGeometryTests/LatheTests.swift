import Testing
import simd
@testable import IncenseGeometry

@Suite("旋转体")
struct LatheTests {
    /// 一个开口朝上的圆柱杯：底面向外，外壁向上。
    let cup = LatheMesh(profile: [[0, 0], [1, 0], [1, 0], [1, 2]], segments: 8)

    @Test func 顶点和三角形数量() {
        #expect(cup.positions.count == 4 * 9)
        #expect(cup.indices.count == 3 * 8 * 6)
    }

    @Test func 底面法线朝下_外壁法线朝外() {
        // 第 0 圈是底面中心，第 3 圈是外壁顶。
        #expect(cup.normals[0].y < -0.99)
        let wall = cup.normals[3 * 9]  // 角度 0 处，朝 +x
        #expect(wall.x > 0.99)
    }

    @Test func 三角形朝向和法线一致() {
        for t in stride(from: 0, to: cup.indices.count, by: 3) {
            let (a, b, c) = (Int(cup.indices[t]), Int(cup.indices[t + 1]), Int(cup.indices[t + 2]))
            let face = simd_cross(cup.positions[b] - cup.positions[a], cup.positions[c] - cup.positions[a])
            guard simd_length(face) > 1e-9 else { continue }
            let n = cup.normals[a] + cup.normals[b] + cup.normals[c]
            #expect(simd_dot(face, n) > 0)
        }
    }
}
