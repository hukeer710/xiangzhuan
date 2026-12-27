import IncenseGeometry
import RealityKit
import SwiftUI
import UIKit

/// 立体的印章。印面朝下，贴着 y = 0；尺寸是真实的米。
@MainActor
enum ChopModel {
    /// 一枚印章和它在纸上留下的东西。
    struct Made {
        var chop: Entity
        /// 脚下的一圈暗。
        var contact: ModelComponent?
        /// 印文。
        var print: TextureResource?
        /// 落款，和它在纸上有多大（米）。
        var note: (mask: TextureResource, size: CGSize)?
    }

    /// 要画的图都在后台画好，主线程只负责拼起来。
    private struct Drawn: @unchecked Sendable {
        var surfaces: [(mesh: MeshResource, images: SceneAssets.CarvedImages)] = []
        /// 印泥、刻出来的笔画、刻掉的底；没刻字的只有底。
        var pad, relief, floor: MoldModel.Baked?
        var contact, print: CGImage?
        var note: (image: CGImage, size: CGSize)?
    }

    /// 网格和贴图都是现算的，放到后台去，不卡画面。
    static func make(_ exhibit: ChopExhibit, assets: SceneAssets) async -> Made {
        let design = exhibit.design, form = design.form, skin = design.skin(exhibit.grade)
        let lump = ChopLump(exhibit.lump), note = exhibit.note
        let face = exhibit.state == .carved ? design.face(exhibit.grade) : nil
        let drawn = await Task.detached(priority: .userInitiated) { await draw(form, face, skin, lump, note) }.value

        // 石头和玉磨光后上过蜡，像罩着一层薄薄的清漆；铜没有。
        let (coat, blur): (Float, Float) = switch skin {
        case .qingtian, .furong, .jixue, .jiangyou, .baifurong, .zitan, .niujiao: (0.45, 0.14)
        case .brocade: (0, 1)
        case .bronze: (0.10, 0.35)
        case .jade: (0.85, 0.07)
        }
        var made = Made(chop: Entity())
        for (mesh, images) in drawn.surfaces {
            made.chop.addChild(ModelEntity(mesh: mesh, materials: [await assets.carved(images, clearcoat: coat, clearcoatRoughness: blur)]))
        }
        for part in parts(drawn, skin, assets) { made.chop.addChild(part) }
        if let image = drawn.contact { made.contact = await contactShadow(image) }
        if let image = drawn.print { made.print = try? await TextureResource(image: image, options: .init(semantic: .raw)) }
        if let (image, size) = drawn.note, let mask = try? await TextureResource(image: image, options: .init(semantic: .raw)) { made.note = (mask, size) }
        return made
    }

    nonisolated private static func draw(_ form: ChopForm, _ face: ChopDesign.Face?, _ skin: ChopSkin, _ lump: ChopLump, _ note: [String]) async -> Drawn {
        async let faces = carve(form, face)
        async let papers = Task.detached(priority: .userInitiated) {
            Drawn(contact: shade(form), print: face.flatMap { ChopCarving.impression(form, $0) }, note: ChopCarving.signature(note))
        }.value
        var drawn = Drawn()
        for surface in ChopCarving.solid(form).surfaces(skin, lump: lump, isUsed: face != nil) {
            if let mesh = await surface.mesh.bake(name: "chop") { drawn.surfaces.append((mesh, .init(surface))) }
        }
        let (cut, paper) = await (faces, papers)
        (drawn.pad, drawn.relief, drawn.floor) = (cut.pad, cut.relief, cut.floor)
        (drawn.contact, drawn.print, drawn.note) = (paper.contact, paper.print, paper.note)
        return drawn
    }

    // MARK: - 印面

    /// 印泥有多厚。
    nonisolated private static let film: Float = 0.00025

    /// 刻好的印面：没刻掉的那一层沾着印泥，刻掉的地方露出印材。还没刻字的只有一个底面。
    nonisolated private static func carve(_ form: ChopForm, _ face: ChopDesign.Face?) async -> Drawn {
        let flip = CGAffineTransform(scaleX: 1, y: -1), layer = Float(ChopCarving.depth) / 1000
        async let floor = MoldModel.bake(Path(ChopCarving.outline(form)).applying(flip), depth: 0.0004, chamfer: 0.00001)
        guard let face else { return await Drawn(floor: floor) }
        let inked = Path(ChopCarving.inked(form, face)).applying(flip)
        async let pad = MoldModel.bake(inked, depth: film, chamfer: 0.00008)
        async let relief = MoldModel.bake(inked, depth: layer - film, chamfer: 0.00004)
        return await Drawn(pad: pad, relief: relief, floor: floor)
    }

    private static func parts(_ drawn: Drawn, _ skin: ChopSkin, _ assets: SceneAssets) -> [Entity] {
        let cut = freshCut(skin, assets)
        var parts: [Entity] = []
        if let pad = drawn.pad {
            // 印泥盖住了底下的材质，石、铜、玉沾上都是一样的红。油膏拌着艾绒，一颗颗的，发亮。
            var paste = assets.surface("paste", tint: UIColor(red: 0.66, green: 0.10, blue: 0.065, alpha: 1), usesColorMap: false, tile: [17, 17], specular: 0.5)
            paste.clearcoat = 0.35
            paste.clearcoatRoughness = 0.30
            parts.append(MoldModel.place(pad, paste))
        }
        if let relief = drawn.relief {
            let part = MoldModel.place(relief, cut)
            part.position.y = film
            parts.append(part)
        }
        if let floor = drawn.floor {
            let part = MoldModel.place(floor, cut)
            if drawn.pad != nil { part.position.y = Float(ChopCarving.depth) / 1000 }
            parts.append(part)
        }
        // 收进来一点，不和印身的侧面叠在一起闪。
        for part in parts { part.scale = [0.986, 1, 0.986] }
        return parts
    }

    /// 刀刻出来、没有磨过的茬口。
    private static func freshCut(_ skin: ChopSkin, _ assets: SceneAssets) -> PhysicallyBasedMaterial {
        let tint: UIColor = switch skin {
        case .qingtian: UIColor(red: 0.80, green: 0.80, blue: 0.64, alpha: 1)
        case .furong: UIColor(red: 0.92, green: 0.82, blue: 0.64, alpha: 1)
        case .jixue: UIColor(red: 0.76, green: 0.70, blue: 0.60, alpha: 1)
        case .jiangyou: UIColor(red: 0.80, green: 0.60, blue: 0.38, alpha: 1)
        case .baifurong: UIColor(red: 0.92, green: 0.88, blue: 0.80, alpha: 1)
        case .zitan: UIColor(red: 0.62, green: 0.48, blue: 0.50, alpha: 1)
        case .niujiao: UIColor(red: 0.27, green: 0.24, blue: 0.21, alpha: 1)
        case .brocade: UIColor(red: 0.09, green: 0.11, blue: 0.15, alpha: 1)
        case .bronze: UIColor(red: 0.62, green: 0.47, blue: 0.28, alpha: 1)
        case .jade: UIColor(red: 0.84, green: 0.88, blue: 0.79, alpha: 1)
        }
        var m = assets.surface("bronze", tint: tint, usesColorMap: false, metallic: skin == .bronze ? 1 : 0, roughness: skin == .bronze ? 1.2 : 1.7, tile: [26, 26])
        m.specular = 0.3
        return m
    }

    // MARK: - 影子

    private nonisolated static let shadowSide: Float = 62

    /// 印章贴着纸的地方，光照不进去的一圈暗。
    nonisolated private static func shade(_ form: ChopForm) -> CGImage? {
        let solid = ChopCarving.solid(form), n = 192, side = shadowSide
        var pixels = [UInt8](repeating: 0, count: n * n * 4)
        for y in 0..<n {
            for x in 0..<n {
                let p = (SIMD2(Float(x), Float(y)) + 0.5) / Float(n) * side - side / 2
                let away = max(solid.distance([p.x, 3, p.y]), 0)
                let v = UInt8(255 * (0.62 * exp(-away / 1.1) + 0.30 * exp(-away / 4.5)) * (1 - simd_smoothstep(side * 0.36, side * 0.5, simd_length(p))))
                for c in 0..<4 { pixels[(y * n + x) * 4 + c] = v }
            }
        }
        return Raster(width: n, height: n, pixels: pixels).image
    }

    private static func contactShadow(_ image: CGImage) async -> ModelComponent? {
        guard let mask = try? await TextureResource(image: image, options: .init(semantic: .raw)) else { return nil }
        var m = UnlitMaterial(color: UIColor(red: 0.05, green: 0.03, blue: 0.02, alpha: 1))
        m.blending = .transparent(opacity: .init(scale: 1, texture: .init(mask)))
        m.writesDepth = false
        return ModelComponent(mesh: .generatePlane(width: shadowSide / 1000, depth: shadowSide / 1000), materials: [m])
    }
}
