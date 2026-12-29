import ImageIO
import IncenseGeometry
import Metal
import RealityKit
import SwiftUI
import UIKit

/// 场景用到的全部贴图和材质。贴图由 `Tools/bake_textures.py` 生成。
@MainActor
final class SceneAssets {
    private var textures: [String: TextureResource] = [:]
    /// 按形状做旧的材质，算一套要几十毫秒，留着最近用过的。
    private var weathered: [(key: String, material: PhysicallyBasedMaterial)] = []
    private var rasters: [String: Raster] = [:]
    let environment: EnvironmentResource?
    /// 印章页、印章照片用的光。试验版把书案的环境光换暗了，印章要一直明亮，所以单独留着。
    let studio: EnvironmentResource?
    /// 用 Blender 烘出来的炉子和屋子。启动参数 `-blenderTrial 0` 关掉时是空的。
    let trial: BlenderTrial?
    /// 叠加发光用的材质程序：火点的光晕只会让画面变亮，不会遮住东西。
    private let additive: UnlitMaterial.Program

    private static let colors = [
        "wood_color", "ash_color", "powder_color", "burnt_color",
        "ember_cypress", "ember_sandal", "ember_agar", "ember_amber", "ember_jiangzhen", "ember_glow",
        "bronze_color", "gilt_color", "loose_color", "peacock_color",
        "brass_color", "honed_color", "bamboo_color", "feather_color", "glow",
        "crane_color", "pheasant_color", "pearl_color", "jade_color", "gourd_color", "marble_color", "luodian_color", "enamel_color", "leaf_color",
        "xuan_color",
    ]
    private static let normals = [
        "wood_normal", "ash_normal", "powder_normal", "burnt_normal",
        "bronze_normal", "gilt_normal", "brass_normal", "honed_normal", "bamboo_normal", "loose_normal", "feather_normal",
        "crane_normal", "pheasant_normal", "enamel_normal", "leaf_normal", "xuan_normal", "paste_normal",
    ]
    private static let grays = ["wood_rough", "bronze_rough", "gilt_rough", "brass_rough", "honed_rough", "enamel_rough", "enamel_metal", "paste_rough"]
    private static let alphas = ["contact", "vignette", "feather_alpha", "peacock_alpha", "crane_alpha", "pheasant_alpha"]

    init() async {
        var descriptor = UnlitMaterial.Program.Descriptor()
        descriptor.blendMode = .add
        additive = await UnlitMaterial.Program(descriptor: descriptor)
        trial = await BlenderTrial(additive: additive)
        studio = try? await EnvironmentResource(equirectangular: Studio.environmentImage())
        environment = trial?.soft ?? studio
        for name in Self.colors {
            // 试验里烧成的灰更细更白，火线那一段也换成接得上的。
            let isSeam = trial != nil && name.hasPrefix("ember_") && name != "ember_glow"
            await load(isSeam ? name + "_fine" : name, "jpg", .color)
        }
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

    #if DEBUG
    /// 这张贴图叫什么。`SceneDump` 用。
    func name(of texture: TextureResource) -> String? { textures.first { $0.value == texture }?.key ?? trial?.name(of: texture) }
    #endif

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

    /// 按这件器物自己的形状做旧：贴图单独算，正好包住它一圈，不重复。
    /// - Parameters:
    ///   - key: 同一个名字只算一次。
    ///   - tile: 底色图的名字（例如汝窑的开片），`repeats` 是它绕一圈、沿轮廓各铺几次。
    func aged(
        _ key: String, _ weathering: @autoclosure () -> Weathering, size: SIMD2<Int>,
        tile: String? = nil, repeats: SIMD2<Float> = [1, 1]
    ) -> PhysicallyBasedMaterial {
        if let i = weathered.firstIndex(where: { $0.key == key }) {
            let hit = weathered.remove(at: i)
            weathered.append(hit)
            return hit.material
        }
        var m = PhysicallyBasedMaterial()
        guard let grain = raster("grain", "png") else { return m }
        let maps = weathering().bake(width: size.x, height: size.y, grain: grain, tile: tile.flatMap { raster($0, "jpg") }, repeats: repeats)
        func texture(_ raster: Raster, _ semantic: TextureResource.Semantic) -> MaterialParameters.Texture? {
            guard let image = raster.image, let resource = try? TextureResource(image: image, options: .init(semantic: semantic)) else { return nil }
            let d = MTLSamplerDescriptor()
            (d.minFilter, d.magFilter, d.mipFilter, d.maxAnisotropy) = (.linear, .linear, .linear, 8)
            (d.sAddressMode, d.tAddressMode) = (.repeat, .clampToEdge)
            return .init(resource, sampler: .init(d))
        }
        m.baseColor = .init(tint: .white, texture: texture(maps.color, .color))
        m.roughness = .init(scale: 1, texture: texture(maps.rough, .raw))
        if let normal = texture(maps.normal, .normal) { m.normal = .init(texture: normal) }
        weathered.append((key, m))
        // 一套炉瓶三事不到十件，留两套：桌上一套，收藏柜里看着一套。
        if weathered.count > 24 { weathered.removeFirst() }
        return m
    }

    private func raster(_ name: String, _ ext: String) -> Raster? {
        if let known = rasters[name] { return known }
        guard let url = Bundle.main.url(forResource: name, withExtension: ext), let source = CGImageSourceCreateWithURL(url as CFURL, nil),
              let image = CGImageSourceCreateImageAtIndex(source, 0, nil) else { return nil }
        rasters[name] = Raster(image)
        return rasters[name]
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
        m.baseColor = .init(texture: texture("ember_\(powder.isPainted ? "amber" : powder.rawValue)\(trial == nil ? "" : "_fine")", clamp: true))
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

    /// 印章一块表面的几张图，在后台转好。
    struct CarvedImages: @unchecked Sendable {
        var color, rough, normal, metal, glow: CGImage?
        nonisolated init(_ surface: ChopSurface) {
            (color, rough, normal, metal, glow) = (surface.color.image, surface.rough.image, surface.normal.image, surface.metal.image, surface.glow.image)
        }
    }

    /// 印章的一块表面：贴图是给它单独算的，正好铺满，不重复。
    func carved(_ surface: CarvedImages, clearcoat: Float, clearcoatRoughness: Float) async -> PhysicallyBasedMaterial {
        func texture(_ image: CGImage?, _ semantic: TextureResource.Semantic) async -> MaterialParameters.Texture? {
            guard let image, let resource = try? await TextureResource(image: image, options: .init(semantic: semantic)) else { return nil }
            let d = MTLSamplerDescriptor()
            (d.minFilter, d.magFilter, d.mipFilter, d.maxAnisotropy) = (.linear, .linear, .linear, 8)
            (d.sAddressMode, d.tAddressMode) = (.clampToEdge, .clampToEdge)
            return .init(resource, sampler: .init(d))
        }
        var m = PhysicallyBasedMaterial()
        m.baseColor = .init(tint: .white, texture: await texture(surface.color, .color))
        m.roughness = .init(scale: 1, texture: await texture(surface.rough, .raw))
        m.metallic = .init(scale: 1, texture: await texture(surface.metal, .raw))
        if let normal = await texture(surface.normal, .normal) { m.normal = .init(texture: normal) }
        m.emissiveColor = .init(texture: await texture(surface.glow, .color))
        m.emissiveIntensity = 1
        m.clearcoat = .init(floatLiteral: clearcoat)
        m.clearcoatRoughness = .init(floatLiteral: clearcoatRoughness)
        return m
    }

    /// 只用透明度画出形状的一层颜色，会受光：纸上的印泥。
    func stain(_ tint: UIColor, mask: TextureResource?, roughness: Float = 1) -> PhysicallyBasedMaterial {
        var m = plain(tint, roughness: roughness)
        // 全透明的地方也会反光，露出一个方框，所以不要高光。
        m.specular = 0.0
        m.blending = .transparent(opacity: .init(scale: 1, texture: mask.map { .init($0) }))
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

// MARK: - 位图

extension Raster {
    /// 不做颜色转换，原样读出 8 位数值。
    init?(_ image: CGImage) {
        let (w, h) = (image.width, image.height)
        var pixels = [UInt8](repeating: 255, count: w * h * 4)
        let drawn = pixels.withUnsafeMutableBytes { raw in
            guard let context = CGContext(
                data: raw.baseAddress, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4,
                space: image.colorSpace ?? CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue
            ) else { return false }
            context.draw(image, in: CGRect(x: 0, y: 0, width: w, height: h))
            return true
        }
        guard drawn else { return nil }
        self.init(width: w, height: h, pixels: pixels)
    }

    var image: CGImage? {
        guard let provider = CGDataProvider(data: Data(pixels) as CFData) else { return nil }
        return CGImage(
            width: width, height: height, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: width * 4,
            space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.noneSkipLast.rawValue),
            provider: provider, decode: nil, shouldInterpolate: true, intent: .defaultIntent
        )
    }
}

// MARK: - 网格转换

extension SurfaceMesh {
    /// 转成 RealityKit 的网格。
    @MainActor func resource(name: String = "surface") -> MeshResource? { try? MeshResource.generate(from: [descriptor(name)]) }
    /// 同上，在后台做。
    func bake(name: String = "surface") async -> MeshResource? { try? await MeshResource(from: [descriptor(name)]) }

    private func descriptor(_ name: String) -> MeshDescriptor {
        var d = MeshDescriptor(name: name)
        d.positions = .init(positions)
        d.normals = .init(normals)
        d.tangents = .init(tangents)
        d.bitangents = .init(bitangents)
        d.textureCoordinates = .init(uvs)
        d.primitives = .triangles(indices)
        return d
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
