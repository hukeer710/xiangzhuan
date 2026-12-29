import FocusEngine
import ImageIO
import RealityKit
import UIKit

/// 炉子的皮、桌面的影子和反光、四周的屋子，都用 Blender 算好了带进来。见 `Tools/blender/scene.py`。
@MainActor
final class BlenderTrial {
    /// 平时一直开着。启动参数 `-blenderTrial 0` 换回原来的画面，对比用。
    static let isOn = UserDefaults.standard.object(forKey: "blenderTrial") == nil || UserDefaults.standard.bool(forKey: "blenderTrial")

    /// 一只炉子自己的一套图。
    @MainActor struct Baked {
        /// 炉子各块的材质，名字和 `scene.py` 里的 ROLES 一样。
        var skins: [String: PhysicallyBasedMaterial]
        /// 炉子、瓶子在桌面上挡掉的柔光，盖在桌面上。
        var shade: UnlitMaterial
        /// 桌面照出来的炉子、窗和书架，叠加在桌面上。倒影跟着人眼走，所以低、中、高三个镜头各一张。
        var gloss: [(elevation: Float, texture: MaterialParameters.Texture)]
        /// 炉子照出来的屋子。
        var environment: EnvironmentResource
    }

    /// 已经烘好图的炉子由哪几块拼成。
    private static let roles: [CenserStyle: [String]] = [
        .bo: ["body"],
        .li: ["body", "leg"] + ware,
        .qiaoer: ["body", "leg", "ear"] + ware,
        .ru: ["body", "foot"] + ware,
        .jun: ["body"] + ware,
        .youer: ["seat", "body", "ear"] + ware,
        .gilt: ["base", "body", "neck", "leg", "ear"] + ware,
    ]
    private static let ware = ["vase", "box", "lid"]
    /// 最近用过的几只，后用的在后面。
    private var baked: [(style: CenserStyle, value: Baked)] = []
    /// 最多留几只：平时两只；在收藏柜里挑的时候连旁边的也留着，滑过去就能看。
    private var capacity = 2
    /// 桌上摆着的那只，不能丢。
    var onDesk: CenserStyle? { didSet { trim() } }
    /// 屋子只有两种：照铜的、照瓷的。
    private var environments: [Float: Task<EnvironmentResource?, Never>] = [:]
    private var loading: [CenserStyle: Task<Baked, Never>] = [:]

    /// 压平的香灰。
    let ash: PhysicallyBasedMaterial
    /// 香粉、烧过的灰、松灰。
    let powder: PhysicallyBasedMaterial, burnt: PhysicallyBasedMaterial, loose: PhysicallyBasedMaterial
    /// 节日篆模的彩香，用到时才画。
    private var painted: [PowderStyle: Painted] = [:]
    private var painting: [PowderStyle: Task<Painted?, Never>] = [:]
    /// 彩香的颗粒起伏，几种共用一张。
    private var paintedNormal: MaterialParameters.Texture?
    /// `spread` 是撒好的，贴图是俯视的一整张；`mixed` 是粉盒里、匙子上，还混在一起的。
    @MainActor struct Painted { var spread, mixed: PhysicallyBasedMaterial }
    /// 粉脊脚下的细粉、贴地的暗影，见 `IncenseStrip`。
    private let skirtDust: MaterialParameters.Texture?, skirtShade: MaterialParameters.Texture?
    /// 灯压暗了的：直射的光由场景里那盏灯负责，环境里再算一遍，影子就淡了。
    let soft: EnvironmentResource
    /// 书案的木头：颜色里已经有棕眼和木丝的明暗。
    let wood: MaterialParameters.Texture?
    /// 工具、转盘。
    let kit: BlenderKit
    /// 收藏柜里照金属的屋子：桌上用的是炉子那一套，这里一直备着。
    let bright: EnvironmentResource
    private let panorama: Panorama
    private let additive: UnlitMaterial.Program

    /// `shade` 盖住的那一块有多大，米。和 `scene.py` 里的 PATCH 一样。
    static let patch: Float = 1
    /// 反光盖住的那一块有多大，米。和 `scene.py` 里的 GLOSS 一样。
    static let glossPatch: Float = 1.6
    /// 反光叠上去的分量。Blender 出图时暗部会压一压，这里照着压。
    private static let glossLevel: Float = 0.62
    private static let bounceLevel: Float = 0.6, scatterLevel: Float = 1.1

    init?(additive: UnlitMaterial.Program) async {
        guard Self.isOn, let panorama = Panorama("room_probe"),
              let soft = try? await EnvironmentResource(equirectangular: panorama.image(limit: 3)),
              let bright = try? await EnvironmentResource(equirectangular: panorama.image(limit: 24)) else { return nil }
        (self.panorama, self.soft, self.bright, self.additive) = (panorama, soft, bright, additive)
        ash = await Self.surface("ash_fine", repeats: false)
        powder = await Self.surface("powder_fine", repeats: true)
        burnt = await Self.surface("burnt_fine", repeats: true)
        loose = await Self.surface("loose_fine", repeats: true)
        kit = await BlenderKit()
        wood = await Self.texture("desk_fine_color", .color, repeats: true)
        skirtDust = await Self.texture("skirt_dust", .color, "png")
        skirtShade = await Self.texture("skirt_shade", .color, "png")
    }

    // MARK: 香粉

    func isReady(_ powder: PowderStyle) -> Bool { !powder.isPainted || painted[powder] != nil }

    /// 画好了的彩香；普通香粉、还没画好的返回 nil。
    subscript(style: PowderStyle) -> Painted? { painted[style] }

    func prepare(_ powder: PowderStyle) async {
        guard let paint = powder.paint, painted[powder] == nil else { return }
        let task = painting[powder] ?? Task { await draw(paint) }
        painting[powder] = task
        painted[powder] = await task.value
        painting[powder] = nil
    }

    private func draw(_ paint: FestivePaint) async -> Painted? {
        let needsNormal = paintedNormal == nil
        let images = await Task.detached { (paint.colorImage(), paint.mixedImage(), needsNormal ? FestivePaint.normalImage() : nil) }.value
        func texture(_ image: CGImage?, _ semantic: TextureResource.Semantic) async -> MaterialParameters.Texture? {
            guard let image, let resource = try? await TextureResource(image: image, options: .init(semantic: semantic)) else { return nil }
            let d = MTLSamplerDescriptor()
            (d.minFilter, d.magFilter, d.mipFilter, d.maxAnisotropy) = (.linear, .linear, .linear, 8)
            return .init(resource, sampler: .init(d))
        }
        guard let color = await texture(images.0, .color), let blend = await texture(images.1, .color) else { return nil }
        if let normal = await texture(images.2, .normal) { paintedNormal = normal }
        var spread = powder, mixed = powder
        spread.baseColor = .init(tint: .white, texture: color)
        spread.normal = .init(texture: paintedNormal)
        spread.ambientOcclusion = .init(texture: nil)
        mixed.baseColor = .init(tint: .white, texture: blend)
        return Painted(spread: spread, mixed: mixed)
    }

    /// 粉脊、粉堆的材质。彩香的贴图按俯视铺，见 `IncenseStrip` 的 `spread`。
    func ridge(_ style: PowderStyle) -> PhysicallyBasedMaterial {
        painted[style]?.spread ?? Self.tinted(powder, style.tint.uiColor)
    }

    /// 模具里那一层粉：贴图坐标是俯视的，直径 `2 * radius` 铺一格。
    func field(_ style: PowderStyle, radius: Float) -> PhysicallyBasedMaterial {
        guard var m = painted[style]?.spread else { return Self.tinted(powder, style.tint.uiColor, tile: 4.3) }
        let scale = radius / FestivePaint.half
        m.textureCoordinateTransform = .init(offset: SIMD2(repeating: 0.5 - 0.5 * scale), scale: SIMD2(repeating: scale))
        return m
    }

    // MARK: 每只炉子的图

    /// 这只炉子可以摆上来了：图加载好了，或者本来就没有烘过图。
    func isReady(_ style: CenserStyle) -> Bool { Self.roles[style] == nil || self[style] != nil }

    subscript(style: CenserStyle) -> Baked? { baked.first { $0.style == style }?.value }

    func prepare(_ style: CenserStyle) async {
        guard let roles = Self.roles[style] else { return }
        if let i = baked.firstIndex(where: { $0.style == style }) { baked.append(baked.remove(at: i)); return }
        let task = loading[style] ?? Task { await load(style, roles) }
        loading[style] = task
        let value = await task.value
        loading[style] = nil
        guard self[style] == nil else { return }
        baked.append((style, value))
        trim()
    }

    /// 收藏柜：圈里这只和两边的先加载好。
    func prepare(around id: String?, in items: [CollectionItem]) async {
        guard let i = items.firstIndex(where: { $0.id == id }), items[i].category == .censer else { return }
        capacity = 4
        // 圈里这只最后再提一次，算最近用过的。
        for step in [0, 1, -1, 0] where items.indices.contains(i + step) {
            guard !Task.isCancelled else { return }
            var worn = Loadout()
            worn.equip(items[i + step])
            await prepare(SceneLook(worn).censer)
        }
    }

    /// 从收藏柜出来了，多留的放掉。
    func finishBrowsing() {
        capacity = 2
        trim()
    }

    private func trim() {
        while baked.count > capacity, let i = baked.firstIndex(where: { $0.style != onDesk }) { baked.remove(at: i) }
    }

    private func environment(limit: Float) async -> EnvironmentResource? {
        let task = environments[limit] ?? Task { [panorama] in
            // 逐个像素压亮度要一会儿，放到后台，不卡画面。
            let image = await Task.detached { panorama.image(limit: limit) }.value
            return try? await EnvironmentResource(equirectangular: image)
        }
        environments[limit] = task
        return await task.value
    }

    private func load(_ style: CenserStyle, _ roles: [String]) async -> Baked {
        let name = style.rawValue, isGlazed = style == .li || style == .ru || style == .jun
        // 铜只有倒影，灯照原样亮。瓷本身也受光，灯太亮就和场景里那盏灯重了，压到倒影刚好发白的程度。
        async let environment = environment(limit: isGlazed ? 24 : 60)
        // 几十张图一起加载，比一张张等快得多。
        var wanted: [(String, TextureResource.Semantic, String)] = [("\(name)_bounce", .color, "jpg"), ("\(name)_shade", .color, "png")]
        wanted += ["rest", "burn", "work"].map { ("\(name)_gloss_\($0)", .color, "jpg") }
        for role in roles {
            let part = "\(name)_\(role)"
            let kinds: [(String, TextureResource.Semantic)] = [("color", .color), ("rough", .raw), ("metal", .raw), ("normal", .normal), ("ao", .raw), ("scatter", .color)]
            wanted += kinds.map { ("\(part)_\($0.0)", $0.1, "jpg") }
        }
        let basket = Basket()
        let loads = wanted.map { one in Task { basket.textures[one.0] = await Self.texture(one.0, one.1, one.2) } }
        for load in loads { await load.value }
        let textures = basket.textures
        var skins: [String: PhysicallyBasedMaterial] = [:]
        for role in roles {
            let part = "\(name)_\(role)"
            var m = PhysicallyBasedMaterial()
            m.baseColor = .init(tint: .white, texture: textures["\(part)_color"])
            m.roughness = .init(scale: 1, texture: textures["\(part)_rough"])
            if let metal = textures["\(part)_metal"] { m.metallic = .init(scale: 1, texture: metal) } else { m.metallic = 0.0 }
            if let normal = textures["\(part)_normal"] { m.normal = .init(texture: normal) }
            if let ao = textures["\(part)_ao"] { m.ambientOcclusion = .init(texture: ao) }
            // 炉口内壁在哪一块上，和 `scene.py` 里的 INNER 一样。
            if let scatter = textures["\(part)_scatter"] {
                // 瓷：釉里散出来的光，和凹槽里来回弹的光。没有它就像实心的石头。
                m.emissiveColor = .init(color: .black, texture: scatter)
                m.emissiveIntensity = Self.scatterLevel
            } else if role == (style == .gilt ? "neck" : "body"), let bounce = textures["\(name)_bounce"] {
                // 香灰映在内壁上的光。
                m.emissiveColor = .init(color: .black, texture: bounce)
                m.emissiveIntensity = Self.bounceLevel
            }
            skins[role] = m
        }
        var shade = UnlitMaterial(color: .black)
        let mask = textures["\(name)_shade"]
        shade.color = .init(tint: .black, texture: mask)
        shade.blending = .transparent(opacity: .init(scale: 1, texture: mask))
        shade.writesDepth = false
        var gloss: [(Float, MaterialParameters.Texture)] = []
        for (shot, elevation) in [("rest", Float(33)), ("burn", 46), ("work", 58)] {
            if let t = textures["\(name)_gloss_\(shot)"] { gloss.append((elevation, t)) }
        }
        return Baked(skins: skins, shade: shade, gloss: gloss, environment: await environment ?? soft)
    }

    @MainActor private final class Basket { var textures: [String: MaterialParameters.Texture] = [:] }

    // MARK: 材质

    static func texture(_ name: String, _ semantic: TextureResource.Semantic, _ ext: String = "jpg", repeats: Bool = false) async -> MaterialParameters.Texture? {
        guard let url = Bundle.main.url(forResource: name, withExtension: ext),
              let resource = try? await TextureResource(contentsOf: url, options: .init(semantic: semantic)) else { return nil }
        let d = MTLSamplerDescriptor()
        (d.minFilter, d.magFilter, d.mipFilter, d.maxAnisotropy) = (.linear, .linear, .linear, 8)
        (d.sAddressMode, d.tAddressMode) = (.repeat, repeats ? .repeat : .clampToEdge)
        return .init(resource, sampler: .init(d))
    }

    /// 灰和粉：哑的，几乎没有高光。
    private static func surface(_ name: String, repeats: Bool) async -> PhysicallyBasedMaterial {
        var m = PhysicallyBasedMaterial()
        m.baseColor = .init(tint: .white, texture: await texture("\(name)_color", .color, repeats: repeats))
        if let normal = await texture("\(name)_normal", .normal, repeats: repeats) { m.normal = .init(texture: normal) }
        if let ao = await texture("\(name)_ao", .raw, repeats: repeats) { m.ambientOcclusion = .init(texture: ao) }
        m.roughness = 1.0
        m.metallic = 0.0
        m.specular = 0.1
        return m
    }

    /// 香粉一类的颗粒材质，染上颜色。
    static func tinted(_ material: PhysicallyBasedMaterial, _ tint: UIColor, tile: Float = 1) -> PhysicallyBasedMaterial {
        var m = material
        m.baseColor.tint = tint
        m.textureCoordinateTransform = .init(scale: [tile, tile])
        return m
    }

    /// 粉脊脚下由密到疏的细粉。
    func dustSkirt(_ tint: UIColor, opacity: Float = 1) -> PhysicallyBasedMaterial {
        var m = PhysicallyBasedMaterial()
        m.baseColor = .init(tint: tint, texture: skirtDust)
        m.roughness = 1.0
        m.metallic = 0.0
        m.specular = 0.0        // 全透明的地方也会反光，所以不要高光
        m.blending = .transparent(opacity: .init(scale: opacity, texture: skirtDust))
        return m
    }

    /// 粉脊压在灰上，根部照不到光的一圈。
    func shadeSkirt() -> UnlitMaterial {
        var m = UnlitMaterial(color: .black)
        m.color = .init(tint: .black, texture: skirtShade)
        m.blending = .transparent(opacity: .init(scale: 1, texture: skirtShade))
        m.writesDepth = false
        return m
    }

    #if DEBUG
    func name(of texture: TextureResource) -> String? {
        for (name, m) in [("powder", powder), ("burnt", burnt), ("loose", loose)] where m.baseColor.texture?.resource == texture { return "\(name)_fine_color" }
        return ash.baseColor.texture?.resource == texture ? "ash_color" : nil
    }
    #endif

    // MARK: 桌面的反光

    /// 桌面反光的一层，`strength` 0 到 1。
    func glossMaterial(_ texture: MaterialParameters.Texture, strength: Float) -> UnlitMaterial {
        var m = UnlitMaterial(program: additive)
        // 偏暖一点：冷窗的光落在木头上，不压一压就发灰。
        func channel(_ x: Float) -> CGFloat { CGFloat(pow(x * strength * Self.glossLevel, 1 / 2.2)) }
        m.color = .init(tint: UIColor(red: channel(1), green: channel(0.80), blue: channel(0.56), alpha: 1), texture: texture)
        m.writesDepth = false
        return m
    }

    /// 镜头仰角在哪两张之间，就各取几成。
    static func weights(of stops: [Float], at elevation: Float) -> [Float] {
        stops.indices.map { i in
            let e = stops[i]
            if elevation <= e { return i == 0 ? 1 : max(1 - (e - elevation) / (e - stops[i - 1]), 0) }
            return i == stops.count - 1 ? 1 : max(1 - (elevation - e) / (stops[i + 1] - e), 0)
        }
    }

    /// 全景图的像素，线性的。
    private struct Panorama: Sendable {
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
