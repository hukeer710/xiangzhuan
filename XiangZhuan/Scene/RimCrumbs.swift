import IncenseGeometry
import RealityKit

/// 炉口内沿的浮灰：拨灰时一点点溅上去，羽尘扫过就落回炉里。
@MainActor
final class RimCrumbs {
    let entity: ModelEntity
    private let mesh: LowLevelMesh?

    private struct Crumb {
        var angle, along, size, spin, order: Float
        /// 0 = 挂在炉沿上，1 = 已经落下去了。
        var fallen: Float = 0
        var isShown = false
    }
    private var crumbs: [Crumb]
    private var isDirty = true
    /// 炉口内沿的剖面：0 = 灰面处，1 = 沿顶。返回（半径, 高度）。
    var lip: (_ along: Float, _ angle: Float) -> SIMD2<Float> = { t, _ in [0.0995 + 0.004 * t, 0.003 + 0.009 * t] } {
        didSet { isDirty = true }
    }

    private static let corners: [SIMD3<Float>] = [[1, 0, 0], [0.3, 0, 0.9], [-0.8, 0, 0.5], [-0.7, 0, -0.6], [0.4, 0, -0.9], [0, 0.5, 0]]

    init(count: Int, material: any Material) {
        crumbs = (0..<count).map { i in
            func r(_ k: Int) -> Float { Noise.hash(i, k, seed: 77) }
            // 成簇地落，不是均匀撒一圈。
            let cluster = Noise.hash(i / 14, 40, seed: 78) * 2 * .pi
            return Crumb(angle: cluster + (r(0) + r(6) - 1) * 0.26, along: 0.04 + 0.92 * r(1) * (0.4 + 0.6 * r(7)), size: 0.00028 + 0.0011 * r(2) * r(3) * r(3), spin: r(4) * 6.28, order: r(5))
        }
        let k = Self.corners.count
        let descriptor = LowLevelMesh.Descriptor(
            vertexCapacity: count * k,
            vertexAttributes: [
                .init(semantic: .position, format: .float3, offset: MemoryLayout<FieldVertex>.offset(of: \.position)!),
                .init(semantic: .normal, format: .float3, offset: MemoryLayout<FieldVertex>.offset(of: \.normal)!),
                .init(semantic: .tangent, format: .float3, offset: MemoryLayout<FieldVertex>.offset(of: \.tangent)!),
                .init(semantic: .bitangent, format: .float3, offset: MemoryLayout<FieldVertex>.offset(of: \.bitangent)!),
                .init(semantic: .uv0, format: .float2, offset: MemoryLayout<FieldVertex>.offset(of: \.uv)!),
            ],
            vertexLayouts: [.init(bufferIndex: 0, bufferStride: MemoryLayout<FieldVertex>.stride)],
            indexCapacity: count * 15,
            indexType: .uint32
        )
        mesh = try? LowLevelMesh(descriptor: descriptor)
        if let mesh {
            mesh.withUnsafeMutableIndices { raw in
                let out = raw.bindMemory(to: UInt32.self)
                for i in 0..<count {
                    for j in 0..<5 {
                        out[(i * 5 + j) * 3] = UInt32(i * k + j)
                        out[(i * 5 + j) * 3 + 1] = UInt32(i * k + 5)
                        out[(i * 5 + j) * 3 + 2] = UInt32(i * k + (j + 1) % 5)
                    }
                }
            }
            mesh.parts.replaceAll([.init(indexCount: count * 15, bounds: .init(min: [-0.12, -0.01, -0.12], max: [0.12, 0.03, 0.12]))])
        }
        if let mesh, let resource = try? MeshResource(from: mesh) {
            entity = ModelEntity(mesh: resource, materials: [material])
        } else {
            entity = ModelEntity()
        }
        entity.isEnabled = false
    }

    func reset() {
        for i in crumbs.indices { crumbs[i].fallen = 0; crumbs[i].isShown = false }
        isDirty = true
    }

    /// - Parameter amount: 已经溅上去多少，0...1。
    func step(_ dt: Float, amount: Float, rim: RimDust) {
        for i in crumbs.indices {
            if !crumbs[i].isShown, crumbs[i].order < amount { crumbs[i].isShown = true; isDirty = true }
            guard crumbs[i].isShown, crumbs[i].fallen < 1, rim.isClean[RimDust.bin(crumbs[i].angle)] else { continue }
            crumbs[i].fallen = min(crumbs[i].fallen + dt / (0.22 + 0.25 * crumbs[i].order), 1)
            isDirty = true
        }
        guard isDirty else { return }
        isDirty = false
        entity.isEnabled = crumbs.contains { $0.isShown && $0.fallen < 1 }
        guard entity.isEnabled else { return }
        mesh?.withUnsafeMutableBytes(bufferIndex: 0) { raw in
            let out = raw.bindMemory(to: FieldVertex.self)
            for (i, c) in crumbs.enumerated() {
                let t = c.fallen
                let place = lip(c.along, c.angle)
                let r = place.x - 0.010 * t, y = simd_mix(place.y, 0.0004, t * t)
                let size = c.isShown ? c.size * (1 - t * t) : 0
                let center = SIMD3(cos(c.angle) * r, y, sin(c.angle) * r)
                for (j, q) in Self.corners.enumerated() {
                    let v = SIMD3(q.x * cos(c.spin) - q.z * sin(c.spin), q.y, q.x * sin(c.spin) + q.z * cos(c.spin))
                    let p = center + v * size, n = simd_normalize(v + [0, 0.6, 0])
                    out[i * Self.corners.count + j] = FieldVertex(
                        position: (p.x, p.y, p.z), normal: (n.x, n.y, n.z), tangent: (1, 0, 0), bitangent: (0, 0, -1),
                        uv: (c.spin + q.x * 0.02, c.order + q.z * 0.02))
                }
            }
        }
    }
}
