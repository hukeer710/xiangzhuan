import IncenseGeometry
import RealityKit

/// 会变形的灰面、粉面：一张方格网，只重写改动过的那一块。
@MainActor
final class FieldMesh {
    let entity: ModelEntity
    private let mesh: LowLevelMesh?
    private let grid: FieldGrid
    private let radius: Float

    /// - Parameters:
    ///   - radius: 贴图按俯视投影，直径铺一格。
    ///   - isInside: 哪些格子要画。
    init(grid: FieldGrid, radius: Float, material: any Material, isInside: (SIMD2<Float>) -> Bool) {
        self.grid = grid
        self.radius = radius
        let indices = grid.triangles(where: isInside)
        let descriptor = LowLevelMesh.Descriptor(
            vertexCapacity: grid.count,
            vertexAttributes: [
                .init(semantic: .position, format: .float3, offset: MemoryLayout<FieldVertex>.offset(of: \.position)!),
                .init(semantic: .normal, format: .float3, offset: MemoryLayout<FieldVertex>.offset(of: \.normal)!),
                .init(semantic: .tangent, format: .float3, offset: MemoryLayout<FieldVertex>.offset(of: \.tangent)!),
                .init(semantic: .bitangent, format: .float3, offset: MemoryLayout<FieldVertex>.offset(of: \.bitangent)!),
                .init(semantic: .uv0, format: .float2, offset: MemoryLayout<FieldVertex>.offset(of: \.uv)!),
            ],
            vertexLayouts: [.init(bufferIndex: 0, bufferStride: MemoryLayout<FieldVertex>.stride)],
            indexCapacity: indices.count,
            indexType: .uint32
        )
        mesh = try? LowLevelMesh(descriptor: descriptor)
        if let mesh {
            mesh.withUnsafeMutableIndices { raw in indices.withUnsafeBytes { raw.copyMemory(from: $0) } }
            let half = grid.half
            mesh.parts.replaceAll([.init(indexCount: indices.count, bounds: .init(min: [-half, -0.002, -half], max: [half, 0.02, half]))])
        }
        if let mesh, let resource = try? MeshResource(from: mesh) {
            entity = ModelEntity(mesh: resource, materials: [material])
        } else {
            entity = ModelEntity()
        }
    }

    func update(_ patch: FieldPatch, height: (Int) -> Float) {
        mesh?.withUnsafeMutableBytes(bufferIndex: 0) { raw in
            grid.write(patch, radius: radius, to: raw.bindMemory(to: FieldVertex.self), height: height)
        }
    }
}
