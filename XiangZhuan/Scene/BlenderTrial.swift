import ImageIO
import RealityKit
import UIKit

/// 试验：素铜钵炉的皮和四周的屋子，都用 Blender 算好了带进来。见 `Tools/blender/scene.py`。
@MainActor
struct BlenderTrial {
    static let isOn = UserDefaults.standard.bool(forKey: "blenderTrial")

    var bronze: PhysicallyBasedMaterial
    /// 压平的香灰。
    var ash: PhysicallyBasedMaterial
    /// 炉子、瓶子在桌面上挡掉的柔光，盖在桌面上。
    var shade: UnlitMaterial
    /// 桌面照出来的炉子、窗和书架，叠加在桌面上。倒影跟着人眼走，所以低、中、高三个镜头各一张。
    var gloss: [(elevation: Float, texture: MaterialParameters.Texture)]
    private var additive: UnlitMaterial.Program
    /// 反光盖住的那一块有多大，米。和 `scene.py` 里的 GLOSS 一样。
    static let glossPatch: Float = 1.6
    /// 反光叠上去的分量。Blender 出图时暗部会压一压，这里照着压。
    private static let glossLevel: Float = 0.62
    private static let bounceLevel: Float = 0.6
    /// 香粉、烧过的灰、松灰。
    var powder: PhysicallyBasedMaterial, burnt: PhysicallyBasedMaterial, loose: PhysicallyBasedMaterial
    /// `shade` 盖住的那一块有多大，米。和 `scene.py` 里的 PATCH 一样。
    static let patch: Float = 1
    /// 灯和窗照原样亮，铜照出来的就是它。
    var sharp: EnvironmentResource
    /// 灯压暗了的：直射的光由场景里那盏灯负责，环境里再算一遍，影子就淡了。
    var soft: EnvironmentResource

    static func load(additive: UnlitMaterial.Program) async -> BlenderTrial? {
        guard isOn, let panorama = Panorama("room_probe"),
              let sharp = try? await EnvironmentResource(equirectangular: panorama.image(limit: 60)),
              let soft = try? await EnvironmentResource(equirectangular: panorama.image(limit: 3)) else { return nil }
        func texture(_ name: String, _ ext: String, _ semantic: TextureResource.Semantic, repeats: Bool = false) async -> MaterialParameters.Texture? {
            guard let url = Bundle.main.url(forResource: name, withExtension: ext),
                  let resource = try? await TextureResource(contentsOf: url, options: .init(semantic: semantic)) else { return nil }
            let d = MTLSamplerDescriptor()
            (d.minFilter, d.magFilter, d.mipFilter, d.maxAnisotropy) = (.linear, .linear, .linear, 8)
            (d.sAddressMode, d.tAddressMode) = (.repeat, repeats ? .repeat : .clampToEdge)
            return .init(resource, sampler: .init(d))
        }
        var m = PhysicallyBasedMaterial()
        m.baseColor = .init(tint: .white, texture: await texture("bo_color", "jpg", .color))
        m.roughness = .init(scale: 1, texture: await texture("bo_rough", "jpg", .raw))
        m.metallic = .init(scale: 1, texture: await texture("bo_metal", "jpg", .raw))
        if let normal = await texture("bo_normal", "jpg", .normal) { m.normal = .init(texture: normal) }
        if let ao = await texture("bo_ao", "jpg", .raw) { m.ambientOcclusion = .init(texture: ao) }
        // 香灰映在内壁上的光。
        m.emissiveColor = .init(color: .black, texture: await texture("bo_bounce", "jpg", .color))
        m.emissiveIntensity = bounceLevel
        var ash = PhysicallyBasedMaterial()
        ash.baseColor = .init(tint: UIColor(red: 0.90, green: 0.90, blue: 0.91, alpha: 1), texture: await texture("ash_fine_color", "jpg", .color))
        ash.roughness = .init(floatLiteral: 1)
        ash.metallic = .init(floatLiteral: 0)
        ash.specular = .init(floatLiteral: 0.1)
        if let normal = await texture("ash_fine_normal", "jpg", .normal) { ash.normal = .init(texture: normal) }
        if let ao = await texture("ash_fine_ao", "jpg", .raw) { ash.ambientOcclusion = .init(texture: ao) }
        var shade = UnlitMaterial(color: .black)
        let mask = await texture("desk_shade", "png", .color)
        shade.color = .init(tint: .black, texture: mask)
        shade.blending = .transparent(opacity: .init(scale: 1, texture: mask))
        shade.writesDepth = false
        var gloss: [(Float, MaterialParameters.Texture)] = []
        for (name, elevation) in [("rest", Float(33)), ("burn", 46), ("work", 58)] {
            if let t = await texture("desk_gloss_\(name)", "jpg", .color) { gloss.append((elevation, t)) }
        }
        func dust(_ name: String) async -> PhysicallyBasedMaterial {
            var m = PhysicallyBasedMaterial()
            m.baseColor = .init(tint: .white, texture: await texture("\(name)_fine_color", "jpg", .color, repeats: true))
            if let normal = await texture("\(name)_fine_normal", "jpg", .normal, repeats: true) { m.normal = .init(texture: normal) }
            m.roughness = 1.0; m.metallic = 0.0; m.specular = 0.1
            return m
        }
        return await BlenderTrial(
            bronze: m, ash: ash, shade: shade, gloss: gloss, additive: additive,
            powder: dust("powder"), burnt: dust("burnt"), loose: dust("loose"), sharp: sharp, soft: soft
        )
    }

    /// 香粉一类的颗粒材质，染上颜色。
    static func tinted(_ material: PhysicallyBasedMaterial, _ tint: UIColor, tile: Float = 1) -> PhysicallyBasedMaterial {
        var m = material
        m.baseColor.tint = tint
        m.textureCoordinateTransform = .init(scale: [tile, tile])
        return m
    }

    #if DEBUG
    func name(of texture: TextureResource) -> String? {
        for (name, m) in [("powder", powder), ("burnt", burnt), ("loose", loose)] where m.baseColor.texture?.resource == texture { return "\(name)_fine_color" }
        return ash.baseColor.texture?.resource == texture ? "ash_color" : nil
    }
    #endif

    /// 桌面反光的一层，`strength` 0 到 1。
    func glossMaterial(_ index: Int, strength: Float) -> UnlitMaterial {
        var m = UnlitMaterial(program: additive)
        m.color = .init(tint: Self.glossTint(strength), texture: gloss[index].texture)
        m.writesDepth = false
        return m
    }

    /// 反光偏暖一点：冷窗的光落在木头上，不压一压就发灰。
    private static func glossTint(_ strength: Float) -> UIColor {
        func channel(_ x: Float) -> CGFloat { CGFloat(pow(x * strength * glossLevel, 1 / 2.2)) }
        return UIColor(red: channel(1), green: channel(0.80), blue: channel(0.56), alpha: 1)
    }

    /// 镜头仰角在哪两张之间，就各取几成。
    func glossWeights(elevation: Float) -> [Float] {
        gloss.indices.map { i in
            let e = gloss[i].elevation
            if elevation <= e { return i == 0 ? 1 : max(1 - (e - elevation) / (e - gloss[i - 1].elevation), 0) }
            return i == gloss.count - 1 ? 1 : max(1 - (elevation - e) / (gloss[i + 1].elevation - e), 0)
        }
    }

    /// 全景图的像素，线性的。
    private struct Panorama {
        var width: Int, height: Int, pixels: [Float]

        init?(_ name: String) {
            guard let url = Bundle.main.url(forResource: name, withExtension: "exr"), let source = CGImageSourceCreateWithURL(url as CFURL, nil),
                  let image = CGImageSourceCreateImageAtIndex(source, 0, [kCGImageSourceShouldAllowFloat: true] as CFDictionary) else { return nil }
            (width, height) = (image.width, image.height)
            pixels = [Float](repeating: 1, count: width * height * 4)
            let (w, h) = (width, height)
            let isDrawn = pixels.withUnsafeMutableBytes { raw in
                guard let context = CGContext(data: raw.baseAddress, width: w, height: h, bitsPerComponent: 32, bytesPerRow: w * 16, space: Self.space, bitmapInfo: Self.info) else { return false }
                context.draw(image, in: CGRect(x: 0, y: 0, width: w, height: h))
                return true
            }
            guard isDrawn else { return nil }
        }

        private static let space = CGColorSpace(name: CGColorSpace.extendedLinearSRGB)!
        private static let info = CGImageAlphaInfo.noneSkipLast.rawValue | CGBitmapInfo.floatComponents.rawValue | CGBitmapInfo.byteOrder32Little.rawValue

        /// - Parameter limit: 比这还亮的地方压到这么亮，颜色不变。
        func image(limit: Float) -> CGImage {
            var pixels = pixels
            for i in stride(from: 0, to: pixels.count, by: 4) {
                let top = max(pixels[i], pixels[i + 1], pixels[i + 2])
                if top > limit { for c in 0..<3 { pixels[i + c] *= limit / top } }
            }
            let data = pixels.withUnsafeBytes { Data($0) }
            return CGImage(width: width, height: height, bitsPerComponent: 32, bitsPerPixel: 128, bytesPerRow: width * 16, space: Self.space, bitmapInfo: CGBitmapInfo(rawValue: Self.info),
                           provider: CGDataProvider(data: data as CFData)!, decode: nil, shouldInterpolate: true, intent: .defaultIntent)!
        }
    }
}
