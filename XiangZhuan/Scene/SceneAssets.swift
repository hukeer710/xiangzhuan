import IncenseGeometry
import Metal
import RealityKit
import SwiftUI
import UIKit

/// 场景用到的全部贴图和材质。贴图由 `Tools/bake_textures.py` 生成。
@MainActor
final class SceneAssets {
    private var textures: [String: TextureResource] = [:]
    let environment: EnvironmentResource?
    /// 叠加发光用的材质程序：火点的光晕只会让画面变亮，不会遮住东西。
    private let additive: UnlitMaterial.Program

    private static let colors = [
        "wood_color", "ash_color", "powder_color", "burnt_color",
        "ember_cypress", "ember_sandal", "ember_agar", "ember_amber", "ember_glow",
        "bronze_color", "fenqing_color", "ru_color", "gilt_color", "loose_color", "peacock_color",
        "brass_color", "bamboo_color", "feather_color", "glow",
        "crane_color", "pheasant_color", "pearl_color", "jade_color", "gourd_color", "marble_color", "luodian_color", "enamel_color",
    ]
    private static let normals = [
        "wood_normal", "ash_normal", "powder_normal", "burnt_normal",
        "bronze_normal", "gilt_normal", "brass_normal", "bamboo_normal", "loose_normal", "feather_normal",
        "crane_normal", "pheasant_normal", "enamel_normal",
    ]
    private static let grays = ["wood_rough", "bronze_rough", "gilt_rough", "brass_rough", "enamel_rough", "enamel_metal"]
    private static let alphas = ["contact", "smoke", "vignette", "feather_alpha", "peacock_alpha", "crane_alpha", "pheasant_alpha"]

    init() async {
        var descriptor = UnlitMaterial.Program.Descriptor()
        descriptor.blendMode = .add
        additive = await UnlitMaterial.Program(descriptor: descriptor)
        environment = try? await EnvironmentResource(equirectangular: Studio.environmentImage())
        for name in Self.colors { await load(name, "jpg", .color) }
        for name in Self.alphas { await load(name, "png", .color) }
        for name in Self.normals { await load(name, "png", .normal) }
        for name in Self.grays { await load(name, "png", .raw) }
    }

    private func load(_ name: String, _ ext: String, _ semantic: TextureResource.Semantic) async {
        guard let url = Bundle.main.url(forResource: name, withExtension: ext) else {
            assertionFailure("缺少贴图 \(name).\(ext)，请运行 Tools/bake_textures.py")
            return
        }
        textures[name] = try? await TextureResource(contentsOf: url, options: .init(semantic: semantic))
    }

    private func texture(_ name: String, clamp: Bool = false) -> MaterialParameters.Texture? {
        guard let resource = textures[name] else { return nil }
        let d = MTLSamplerDescriptor()
        d.minFilter = .linear
        d.magFilter = .linear
        d.mipFilter = .linear
        d.maxAnisotropy = 8
        d.sAddressMode = clamp ? .clampToEdge : .repeat
        d.tAddressMode = clamp ? .clampToEdge : .repeat
        return .init(resource, sampler: .init(d))
    }

    // MARK: - 材质

    /// 通用的带贴图材质。名字按 `xxx_color`、`xxx_normal`、`xxx_rough`、`xxx_metal` 找，没有的就跳过。
    func surface(
        _ name: String, tint: UIColor = .white, usesColorMap: Bool = true, metallic: Float = 0,
        roughness: Float = 1, tile: SIMD2<Float> = [1, 1], specular: Float = 0.5
    ) -> PhysicallyBasedMaterial {
        var m = PhysicallyBasedMaterial()
        m.baseColor = .init(tint: tint, texture: usesColorMap ? texture("\(name)_color") : nil)
        if let normal = texture("\(name)_normal") { m.normal = .init(texture: normal) }
        m.roughness = .init(scale: roughness, texture: texture("\(name)_rough"))
        m.metallic = .init(scale: metallic, texture: texture("\(name)_metal"))
        m.specular = .init(floatLiteral: specular)
        m.textureCoordinateTransform = .init(scale: tile)
        return m
    }

    /// 羽毛：按透明贴图镂空，两面都看得见。
    func feather(_ name: String = "feather") -> PhysicallyBasedMaterial {
        var m = surface(name, roughness: 0.85, specular: 0.25)
        m.blending = .transparent(opacity: .init(scale: 1, texture: texture("\(name)_alpha", clamp: true)))
        m.opacityThreshold = 0.45
        m.faceCulling = .none
        if name == "peacock" {
            // 翎羽是结构色，迎着光会亮起来。
            m.metallic = 0.45
            m.roughness = 0.42
        }
        return m
    }

    /// 自己会发光的东西：线香的火头。
    func glowing(_ color: UIColor, intensity: Float) -> PhysicallyBasedMaterial {
        var m = PhysicallyBasedMaterial()
        m.baseColor = .init(tint: UIColor(red: 0.2, green: 0.08, blue: 0.04, alpha: 1))
        m.roughness = 1.0
        m.emissiveColor = .init(color: color)
        m.emissiveIntensity = intensity
        return m
    }

    func plain(_ color: UIColor, metallic: Float = 0, roughness: Float) -> PhysicallyBasedMaterial {
        var m = PhysicallyBasedMaterial()
        m.baseColor = .init(tint: color)
        m.metallic = .init(floatLiteral: metallic)
        m.roughness = .init(floatLiteral: roughness)
        return m
    }

    /// 香灰、香粉这类干燥的粉末：几乎没有高光。
    func dust(_ name: String, tint: UIColor = .white, tile: SIMD2<Float> = [1, 1]) -> PhysicallyBasedMaterial {
        surface(name, tint: tint, roughness: 1, tile: tile, specular: 0.15)
    }

    /// 火线经过的一小段。`lit` 为 false 时不发光（香灭了，只剩焦痕）。
    func emberZone(_ powder: PowderStyle, lit: Bool) -> PhysicallyBasedMaterial {
        var m = PhysicallyBasedMaterial()
        m.baseColor = .init(texture: texture("ember_\(powder.rawValue)", clamp: true))
        m.roughness = 1.0
        m.metallic = 0.0
        m.specular = 0.15
        if lit {
            // 底色和贴图是相加的，所以底色给黑。
            m.emissiveColor = .init(color: .black, texture: texture("ember_glow", clamp: true))
            m.emissiveIntensity = 5
        }
        return m
    }

    func halo() -> UnlitMaterial {
        var m = UnlitMaterial(program: additive)
        m.color = .init(tint: UIColor(white: 0.55, alpha: 1), texture: texture("glow", clamp: true))
        m.writesDepth = false
        return m
    }

    /// 自带透明度的贴图（烟、炉底暗影）。
    func overlay(_ name: String, tint: UIColor, opacity: Float) -> UnlitMaterial {
        var m = UnlitMaterial()
        m.color = .init(tint: tint, texture: texture(name, clamp: true))
        m.blending = .transparent(opacity: .init(scale: opacity, texture: texture(name, clamp: true)))
        m.writesDepth = false
        m.faceCulling = .none
        return m
    }
}

// MARK: - 网格转换

extension SurfaceMesh {
    /// 转成 RealityKit 的网格。
    @MainActor func resource(name: String = "surface") -> MeshResource? {
        var d = MeshDescriptor(name: name)
        d.positions = .init(positions)
        d.normals = .init(normals)
        d.tangents = .init(tangents)
        d.bitangents = .init(bitangents)
        d.textureCoordinates = .init(uvs)
        d.primitives = .triangles(indices)
        return try? MeshResource.generate(from: [d])
    }
}

/// 可以只画一部分三角形的网格：改范围很便宜，不用重新生成。
@MainActor
final class PartialMesh {
    let entity: ModelEntity
    private let mesh: LowLevelMesh?
    private let bounds: BoundingBox
    private var shown: [Range<Int>]

    private struct Vertex {
        var position, normal, tangent, bitangent: (Float, Float, Float)
        var uv: (Float, Float)
    }

    init(_ surface: SurfaceMesh, material: any RealityKit.Material) {
        let stride = MemoryLayout<Vertex>.stride
        let descriptor = LowLevelMesh.Descriptor(
            vertexCapacity: surface.positions.count,
            vertexAttributes: [
                .init(semantic: .position, format: .float3, offset: MemoryLayout<Vertex>.offset(of: \.position)!),
                .init(semantic: .normal, format: .float3, offset: MemoryLayout<Vertex>.offset(of: \.normal)!),
                .init(semantic: .tangent, format: .float3, offset: MemoryLayout<Vertex>.offset(of: \.tangent)!),
                .init(semantic: .bitangent, format: .float3, offset: MemoryLayout<Vertex>.offset(of: \.bitangent)!),
                .init(semantic: .uv0, format: .float2, offset: MemoryLayout<Vertex>.offset(of: \.uv)!),
            ],
            vertexLayouts: [.init(bufferIndex: 0, bufferStride: stride)],
            indexCapacity: surface.indices.count,
            indexType: .uint32
        )
        bounds = BoundingBox(
            min: surface.positions.reduce(SIMD3(repeating: .infinity)) { simd_min($0, $1) },
            max: surface.positions.reduce(SIMD3(repeating: -.infinity)) { simd_max($0, $1) }
        )
        shown = [0..<surface.indices.count]
        mesh = try? LowLevelMesh(descriptor: descriptor)
        if let mesh {
            func t(_ v: SIMD3<Float>) -> (Float, Float, Float) { (v.x, v.y, v.z) }
            mesh.withUnsafeMutableBytes(bufferIndex: 0) { raw in
                let out = raw.bindMemory(to: Vertex.self)
                // 直接写显存时 v 从图片顶端算起，和 MeshDescriptor 相反，所以翻一下。
                for i in surface.positions.indices {
                    out[i] = Vertex(position: t(surface.positions[i]), normal: t(surface.normals[i]),
                                    tangent: t(surface.tangents[i]), bitangent: t(surface.bitangents[i]),
                                    uv: (surface.uvs[i].x, 1 - surface.uvs[i].y))
                }
            }
            mesh.withUnsafeMutableIndices { raw in
                surface.indices.withUnsafeBytes { raw.copyMemory(from: $0) }
            }
            mesh.parts.replaceAll([.init(indexCount: surface.indices.count, bounds: bounds)])
        }
        if let mesh, let resource = try? MeshResource(from: mesh) {
            entity = ModelEntity(mesh: resource, materials: [material])
        } else {
            entity = ModelEntity()
        }
    }

    func show(_ range: Range<Int>) { show([range]) }

    /// 画几段不相连的三角形。
    func show(_ ranges: [Range<Int>]) {
        let ranges = ranges.filter { !$0.isEmpty }
        guard ranges != shown else { return }
        shown = ranges
        entity.isEnabled = !ranges.isEmpty
        guard !ranges.isEmpty else { return }
        mesh?.parts.replaceAll(ranges.map {
            .init(indexOffset: $0.lowerBound * MemoryLayout<UInt32>.stride, indexCount: $0.count, bounds: bounds)
        })
    }
}
