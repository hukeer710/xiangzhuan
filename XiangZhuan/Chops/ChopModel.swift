import IncenseGeometry
import RealityKit
import SwiftUI
import UIKit

/// 立体的印章。印面朝下，贴着 y = 0；尺寸是真实的米。
@MainActor
enum ChopModel {
    static func solid(_ form: ChopForm) -> ChopSolid {
        let size = ChopCarving.size(form), half = SIMD2(Float(size.width), Float(size.height)) / 2
        return switch form {
        case .tile: ChopSolid(.tile, half: half)
        case .blossom: ChopSolid(.blossom, half: half)
        case .boulder: ChopSolid(.boulder, half: half)
        }
    }

    /// 贴图是现算的，放到后台去，不卡画面。
    static func make(_ design: ChopDesign, _ grade: ChopGrade, assets: SceneAssets) async -> Entity {
        let chop = Entity(), form = design.form, skin = design.skin(grade), solid = solid(form), note = note(design)
        let surfaces = await Task.detached(priority: .userInitiated) { solid.surfaces(skin, note: note) }.value
        // 石头和玉磨光后上过蜡，像罩着一层薄薄的清漆；铜没有。
        let (coat, blur): (Float, Float) = switch skin {
        case .qingtian, .furong, .jixue: (0.45, 0.14)
        case .bronze: (0.10, 0.35)
        case .jade: (0.85, 0.07)
        }
        for surface in surfaces {
            guard let mesh = surface.mesh.resource(name: "chop") else { continue }
            chop.addChild(ModelEntity(mesh: mesh, materials: [assets.carved(surface, clearcoat: coat, clearcoatRoughness: blur)]))
        }
        for part in face(form, design.face(grade), skin, assets) { chop.addChild(part) }
        return chop
    }

    // MARK: - 印面

    /// 刻好的印面：没刻掉的那一层沾着印泥，刻掉的地方露出印材。
    private static func face(_ form: ChopForm, _ face: ChopDesign.Face, _ skin: ChopSkin, _ assets: SceneAssets) -> [Entity] {
        let flip = CGAffineTransform(scaleX: 1, y: -1), layer = Float(ChopCarving.depth) / 1000
        let inked = Path(ChopCarving.inked(form, face)).applying(flip)
        // 印泥盖住了底下的材质，石、铜、玉沾上都是一样的红。油膏拌着艾绒，一颗颗的，发亮。
        var paste = assets.surface("paste", tint: UIColor(red: 0.66, green: 0.10, blue: 0.065, alpha: 1), usesColorMap: false, tile: [17, 17], specular: 0.5)
        paste.clearcoat = 0.35
        paste.clearcoatRoughness = 0.30
        let film: Float = 0.00025
        let pad = MoldModel.extrude(inked, depth: film, chamfer: 0.00008, paste)

        let cut = freshCut(skin, assets)
        let relief = MoldModel.extrude(inked, depth: layer - film, chamfer: 0.00004, cut)
        relief.position.y = film
        let floor = MoldModel.extrude(Path(ChopCarving.outline(form)).applying(flip), depth: 0.0004, chamfer: 0.00001, cut)
        floor.position.y = layer
        // 收进来一点，不和印身的侧面叠在一起闪。
        for part in [pad, relief, floor] { part.scale = [0.986, 1, 0.986] }
        return [pad, relief, floor]
    }

    /// 刀刻出来、没有磨过的茬口。
    private static func freshCut(_ skin: ChopSkin, _ assets: SceneAssets) -> PhysicallyBasedMaterial {
        let tint: UIColor = switch skin {
        case .qingtian: UIColor(red: 0.80, green: 0.80, blue: 0.64, alpha: 1)
        case .furong: UIColor(red: 0.92, green: 0.82, blue: 0.64, alpha: 1)
        case .jixue: UIColor(red: 0.76, green: 0.70, blue: 0.60, alpha: 1)
        case .bronze: UIColor(red: 0.62, green: 0.47, blue: 0.28, alpha: 1)
        case .jade: UIColor(red: 0.84, green: 0.88, blue: 0.79, alpha: 1)
        }
        var m = assets.surface("bronze", tint: tint, usesColorMap: false, metallic: skin == .bronze ? 1 : 0, roughness: skin == .bronze ? 1.2 : 1.7, tile: [26, 26])
        m.specular = 0.3
        return m
    }

    // MARK: - 边款

    private static func note(_ design: ChopDesign) -> ChopNote? {
        let low: SIMD2<Float>, high: SIMD2<Float>
        switch design.form {
        case .tile: (low, high) = ([-9.5, 2.6], [9.5, 23.2])
        case .blossom: (low, high) = ([-7.0, 2.6], [7.0, 23.2])
        case .boulder: (low, high) = ([-7.5, 4.0], [7.5, 20.5])
        }
        let size = (high - low) * 40
        guard let image = ChopCarving.note(design.note, width: Int(size.x), height: Int(size.y)), let raster = Raster(image) else { return nil }
        return ChopNote(image: raster, low: low, high: high)
    }

    // MARK: - 影子

    /// 印章贴着纸的地方，光照不进去的一圈暗。
    static func contactShadow(_ form: ChopForm, assets: SceneAssets) -> ModelEntity? {
        let solid = solid(form), n = 192, side: Float = 62
        var pixels = [UInt8](repeating: 0, count: n * n * 4)
        for y in 0..<n {
            for x in 0..<n {
                let p = (SIMD2(Float(x), Float(y)) + 0.5) / Float(n) * side - side / 2
                let away = max(solid.distance([p.x, 3, p.y]), 0)
                let v = UInt8(255 * (0.62 * exp(-away / 1.1) + 0.30 * exp(-away / 4.5)) * (1 - simd_smoothstep(side * 0.36, side * 0.5, simd_length(p))))
                for c in 0..<4 { pixels[(y * n + x) * 4 + c] = v }
            }
        }
        guard let image = Raster(width: n, height: n, pixels: pixels).image,
              let mask = try? TextureResource(image: image, options: .init(semantic: .raw)) else { return nil }
        var m = UnlitMaterial(color: UIColor(red: 0.05, green: 0.03, blue: 0.02, alpha: 1))
        m.blending = .transparent(opacity: .init(scale: 1, texture: .init(mask)))
        m.writesDepth = false
        return ModelEntity(mesh: .generatePlane(width: side / 1000, depth: side / 1000), materials: [m])
    }
}
