import IncenseGeometry
import simd
import Testing

@Suite("表面网格")
struct SurfaceMeshTests {
    /// 每个三角形的正面都应该朝着顶点法线那一侧，否则会被剔除、看不见。
    private func facingWrong(_ m: SurfaceMesh) -> Int {
        var wrong = 0
        for t in stride(from: 0, to: m.indices.count, by: 3) {
            let (a, b, c) = (Int(m.indices[t]), Int(m.indices[t + 1]), Int(m.indices[t + 2]))
            let face = simd_cross(m.positions[b] - m.positions[a], m.positions[c] - m.positions[a])
            if simd_length(face) > 1e-13, simd_dot(face, m.normals[a] + m.normals[b] + m.normals[c]) < 0 { wrong += 1 }
        }
        return wrong
    }

    private func consistent(_ m: SurfaceMesh) -> Bool {
        let n = m.positions.count
        return m.normals.count == n && m.tangents.count == n && m.bitangents.count == n && m.uvs.count == n
            && m.indices.allSatisfy { Int($0) < n }
            && m.normals.allSatisfy { abs(simd_length($0) - 1) < 1e-3 }
            && zip(m.normals, m.tangents).allSatisfy { abs(simd_dot($0, $1)) < 0.02 }
    }

    private let bowl: [SIMD2<Float>] = [[0.02, -0.05], [0.08, -0.04], [0.1, 0], [0.1, 0.01], [0.09, 0.01], [0.09, -0.02]]

    @Test func 旋转体朝向和数据完整() {
        let m = SurfaceMesh.lathe(profile: SurfaceMesh.smoothProfile(bowl), segments: 48)
        #expect(consistent(m))
        #expect(facingWrong(m) == 0)
        #expect(m.uvs.map(\.y).max()! == 1 && m.uvs.map(\.y).min()! == 0)
    }

    @Test func 花口的法线跟着起伏() {
        let m = SurfaceMesh.lathe(profile: SurfaceMesh.smoothProfile(bowl), segments: 160) { a, _ in 1 + 0.03 * cos(8 * a) }
        #expect(consistent(m))
        #expect(facingWrong(m) == 0)
        #expect(m.positions.map { simd_length(SIMD2($0.x, $0.z)) }.max()! > 0.1025)
    }

    @Test func 圆顺轮廓经过每个控制点() {
        let smooth = SurfaceMesh.smoothProfile(bowl)
        for p in bowl { #expect(smooth.contains { simd_distance($0, p) < 1e-6 }) }
    }

    @Test func 弯管朝外() {
        let arch = (0...20).map { i -> SIMD3<Float> in
            let a = Float(i) / 20 * .pi
            return [0, sin(a) * 0.03, cos(a) * 0.02]
        }
        let m = SurfaceMesh.tube(along: arch, side: [1, 0, 0]) { _ in [0.003, 0.004] }
        #expect(consistent(m))
        #expect(facingWrong(m) == 0)
    }

    @Test func 灰面朝上() {
        let m = SurfaceMesh.disc(radius: 0.1, rings: 20, segments: 48) { 0.002 * Noise.value($0 * 60) }
        #expect(consistent(m))
        #expect(facingWrong(m) == 0)
        #expect(m.normals.allSatisfy { $0.y > 0 })
    }
}

@Suite("香粉粉脊")
struct RidgeMeshTests {
    private let path = SealPattern.shou.path
    private let shape = RidgeMesh.Shape(width: 0.0046, height: 0.003, roughness: 1, crumbs: 0.3)

    @Test func 索引范围随进度单调增加() {
        let m = RidgeMesh(path: path, shape: shape)
        #expect(m.indexOffset(at: 0) == 0)
        #expect(m.indexOffset(at: 1) == m.surface.indices.count)
        #expect(zip(m.indexOffsets, m.indexOffsets.dropFirst()).allSatisfy { $0 <= $1 })
        #expect(m.surface.indices.allSatisfy { Int($0) < m.surface.positions.count })
    }

    @Test func 粉脊不超出模具槽太多() {
        let m = RidgeMesh(path: path, shape: shape)
        #expect(m.surface.positions.map(\.y).max()! < 0.0045)
        #expect(m.surface.positions.allSatisfy { max(abs($0.x), abs($0.z)) < 0.066 })
    }

    @Test func 分段生成和整条对得上() {
        // 同一个路径位置，噪声一样，高度也应该一样，接缝处才不会错开。
        let part = RidgeMesh(path: path, range: 0.4...0.42, shape: shape, textureLength: nil)
        let whole = RidgeMesh(path: path, shape: shape)
        let first = part.surface.positions[5]
        let nearest = whole.surface.positions.min { simd_distance($0, first) < simd_distance($1, first) }!
        #expect(simd_distance(first, nearest) < 0.0008)
    }
}

extension RidgeMeshTests {
    @Test func 细做的粉脊也接得上也不越界() {
        let fine = RidgeMesh.Shape(width: 0.0046, height: 0.003, roughness: 1, crumbs: 0.3, isFine: true)
        let whole = RidgeMesh(path: path, shape: fine)
        #expect(whole.surface.indices.allSatisfy { Int($0) < whole.surface.positions.count })
        #expect(whole.surface.positions.map(\.y).max()! < 0.0045)
        #expect(whole.surface.positions.allSatisfy { max(abs($0.x), abs($0.z)) < 0.067 })
        #expect(whole.surface.normals.allSatisfy { $0.x.isFinite && $0.y >= 0 })
        let part = RidgeMesh(path: path, range: 0.4...0.42, shape: fine, textureLength: nil)
        let first = part.surface.positions[12]
        #expect(whole.surface.positions.map { simd_distance($0, first) }.min()! < 0.0008)
    }

    @Test func 往大取和往小取之间不留缝() {
        let m = RidgeMesh(path: path, shape: shape)
        for i in 1..<50 {
            let f = Float(i) / 50
            #expect(m.indexOffset(at: f, rounding: .down) <= m.indexOffset(at: f, rounding: .up))
        }
    }

    @Test func 捏变形之后法线重新算对() throws {
        // 圆柱压成斜的，再重算：法线该垂直于新的面，接缝两边也要一样。
        var mesh = SurfaceMesh.lathe(profile: [[0.02, 0], [0.02, 0.05]], segments: 48)
        for i in mesh.positions.indices { mesh.positions[i].x += mesh.positions[i].y }
        mesh.relight()
        for t in stride(from: 0, to: mesh.indices.count, by: 3) {
            let corner = (0..<3).map { Int(mesh.indices[t + $0]) }
            let p = corner.map { mesh.positions[$0] }
            let face = simd_normalize(simd_cross(p[1] - p[0], p[2] - p[0]))
            for k in corner {
                #expect(abs(simd_length(mesh.normals[k]) - 1) < 1e-3)
                #expect(simd_dot(mesh.normals[k], face) > 0.98)
                #expect(abs(simd_dot(mesh.normals[k], mesh.tangents[k])) < 1e-3)
            }
        }
        #expect(simd_distance(mesh.normals[0], mesh.normals[48]) < 1e-4)
    }
}
