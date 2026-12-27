import IncenseGeometry
import RealityKit
import SwiftUI
import UIKit

/// 立体的印章：印钮、印身、刻出来的印面和侧面的边款。印面朝下，贴着 y = 0；尺寸是真实的米。
@MainActor
enum ChopModel {
    /// 印身的高度，不算印钮。
    private static let body: Float = 0.024

    static func make(_ design: ChopDesign, _ grade: ChopGrade, assets: SceneAssets) -> Entity {
        let chop = Entity(), face = design.face(grade), form = design.form
        let material = skin(design, grade, assets, tile: form == .boulder ? [2.2, 2.2] : [18, 18])
        let layer = Float(ChopCarving.depth) / 1000

        // 印面：没刻掉的那一层，沾着印泥。
        let flip = CGAffineTransform(scaleX: 1, y: -1)
        let inked = Path(ChopCarving.inked(form, face)).applying(flip)
        // 印泥盖住了底下的材质，石、铜、玉沾上都是一样的红。
        var paste = assets.plain(UIColor(red: 0.62, green: 0.10, blue: 0.07, alpha: 1), roughness: 0.62)
        paste.specular = 0.35
        // 印泥只沾在最外面一点点。
        let film: Float = 0.00022
        chop.addChild(MoldModel.extrude(inked, depth: film, chamfer: 0.00004, paste))
        let relief = MoldModel.extrude(inked, depth: layer - film, chamfer: 0.00004, skin(design, grade, assets, tile: [18, 18]))
        relief.position.y = film
        chop.addChild(relief)

        switch form {
        case .tile, .blossom:
            let block = MoldModel.extrude(Path(ChopCarving.outline(form)).applying(flip), depth: body, chamfer: 0.0008, edges: .front, material)
            block.position.y = layer
            chop.addChild(block)
        case .boulder:
            if let mesh = ChopBoulder.mesh().resource(name: "boulder") {
                let stone = ModelEntity(mesh: mesh, materials: [material])
                stone.position.y = layer
                chop.addChild(stone)
                // 石头是空心的壳，刻掉的地方要有个底。
                let floor = MoldModel.extrude(Path(ChopCarving.outline(form)).applying(flip), depth: 0.0004, chamfer: 0.00001, skin(design, grade, assets, tile: [18, 18]))
                floor.position.y = layer
                floor.scale = [0.995, 1, 0.995]
                chop.addChild(floor)
            }
        }
        let top = layer + body
        if form == .tile { chop.addChild(tileKnob(at: top, material)) }
        if form == .blossom { chop.addChild(osmanthus(at: top, material)) }
        for part in note(design, grade, above: layer, assets) { chop.addChild(part) }
        return chop
    }

    // MARK: - 材质

    private static func skin(_ design: ChopDesign, _ grade: ChopGrade, _ assets: SceneAssets, tile: SIMD2<Float>) -> PhysicallyBasedMaterial {
        switch grade {
        case .stone:
            // 石头磨光上过蜡，表面一层柔光。
            var m = assets.surface(design.stone, roughness: 0.42, tile: tile, specular: 0.5)
            m.clearcoat = 0.55
            m.clearcoatRoughness = 0.22
            return m
        case .bronze:
            // 只借铜皮的凹凸，颜色用匀的：拉丝的纹理在方块上像木头。糙一点，灯光才铺得开。
            var m = assets.surface("bronze", tint: UIColor(red: 0.70, green: 0.57, blue: 0.39, alpha: 1), usesColorMap: false, metallic: 1, roughness: 1.25, tile: tile / 2)
            m.clearcoat = 0.12
            return m
        case .jade:
            var m = assets.surface("jade", roughness: 0.30, tile: tile, specular: 0.6)
            m.clearcoat = 0.9
            m.clearcoatRoughness = 0.10
            return m
        }
    }

    // MARK: - 印钮

    /// 瓦钮：一片拱起来的瓦，两脚落在印背上，中间能穿绳。
    private static func tileKnob(at y: Float, _ material: PhysicallyBasedMaterial) -> Entity {
        let points = (0...48).map { i -> SIMD3<Float> in
            let a = Float(i) / 48 * .pi
            return [cos(a) * 0.0082, y - 0.0012 + sin(a) * 0.0098, 0]
        }
        var material = material
        // 弯管的贴图坐标按 0.1 米一格，沿截面绕一圈。
        material.textureCoordinateTransform = .init(scale: [1, 14])
        return ToolKit.rod(points, side: [0, 0, 1], material) { t in
            let foot = pow(abs(t * 2 - 1), 3)
            return [0.0074 + 0.0016 * foot, 0.0021 + 0.0008 * foot]
        }
    }

    /// 顶上浮雕的一枝桂花：四瓣的小花，配几片叶子。
    private static func osmanthus(at y: Float, _ material: PhysicallyBasedMaterial) -> Entity {
        let spray = Entity()
        var petal = material
        petal.textureCoordinateTransform = .init(scale: [1, 0.4])
        func flower(_ x: Float, _ z: Float, _ size: Float, _ turn: Float) {
            let profile: [SIMD2<Float>] = [[1.0, -0.10], [1.04, 0.10], [0.92, 0.30], [0.66, 0.36], [0.40, 0.27], [0.26, 0.24], [0.20, 0.36], [0.10, 0.43], [0, 0.44]]
            let mesh = SurfaceMesh.lathe(profile: SurfaceMesh.smoothProfile(profile.map { $0 * size }, subdivisions: 5), segments: 96) { a, h in
                let dent = pow(abs(cos(2 * a)), 0.7)
                return 1 - (0.46 * (1 - dent)) * simd_smoothstep(0.44 * size, 0.30 * size, h)
            }
            guard let resource = mesh.resource(name: "flower") else { return }
            let entity = ModelEntity(mesh: resource, materials: [petal])
            entity.position = [x, y, z]
            entity.orientation = simd_quatf(angle: turn, axis: [0, 1, 0])
            spray.addChild(entity)
        }
        func leaf(_ from: SIMD2<Float>, _ to: SIMD2<Float>, _ width: Float) {
            let points = (0...24).map { i -> SIMD3<Float> in
                let t = Float(i) / 24, p = simd_mix(from, to, SIMD2(repeating: t))
                return [p.x, y - 0.0002 + 0.0007 * sin(.pi * t), p.y]
            }
            let across = simd_normalize(SIMD3<Float>(from.y - to.y, 0, to.x - from.x))
            spray.addChild(ToolKit.rod(points, side: across, petal) { t in
                [max(width * pow(sin(.pi * min(max(t, 0.02), 0.98)), 0.8), 0.0003), 0.0009]
            })
        }
        leaf([-0.001, 0.001], [-0.0062, 0.0125], 0.0023)
        leaf([0.0015, 0.002], [0.0066, 0.0118], 0.0021)
        leaf([0.001, -0.002], [0.0055, -0.0128], 0.0023)
        leaf([-0.002, -0.003], [-0.0066, -0.0116], 0.0020)
        flower(-0.0022, 0.0032, 0.0044, 0.3)
        flower(0.0032, -0.0008, 0.0039, 0.9)
        flower(-0.0030, -0.0056, 0.0034, 0.1)
        return spray
    }

    // MARK: - 边款

    /// 侧面刻的字：一层暗的错开一点当刀口的阴影，上面一层浅的是石粉。
    private static func note(_ design: ChopDesign, _ grade: ChopGrade, above y: Float, _ assets: SceneAssets) -> [Entity] {
        let size: SIMD2<Float> = switch design.form {
        case .tile: [0.0180, 0.0205]
        case .blossom: [0.0130, 0.0205]
        case .boulder: [0.0150, 0.0165]
        }
        guard let image = ChopCarving.note(design.note, width: Int(size.x * 40000), height: Int(size.y * 40000)),
              let mask = try? TextureResource(image: image, options: .init(semantic: .raw)) else { return [] }
        let light: UIColor, dark: UIColor
        switch grade {
        case .stone: (light, dark) = (UIColor(white: 0.95, alpha: 1), UIColor(red: 0.13, green: 0.10, blue: 0.06, alpha: 1))
        case .bronze: (light, dark) = (UIColor(red: 0.95, green: 0.78, blue: 0.48, alpha: 1), UIColor(white: 0.03, alpha: 1))
        // 玉上的字填金。
        case .jade: (light, dark) = (UIColor(red: 0.88, green: 0.66, blue: 0.28, alpha: 1), UIColor(red: 0.10, green: 0.14, blue: 0.09, alpha: 1))
        }
        let depth = Float(ChopCarving.size(design.form).height) / 2000
        func plate(_ color: UIColor, out: Float, shift: SIMD2<Float>) -> Entity? {
            let mesh = SurfaceMesh.patch(columns: 24, rows: 24, isFlipped: true) { u, v in
                let x = (u - 0.5) * size.x + shift.x
                guard design.form == .boulder else {
                    return [x, y + 0.0015 + v * size.y + shift.y, depth + out]
                }
                let t = 0.09 + v * size.y / ChopBoulder.height
                // 正面朝 +z，也就是 90° 那边；角度越小越靠右。
                let p = ChopBoulder.point(angle: .pi / 2 - x / 0.0142, t: t)
                return [p.x, p.y + y + shift.y, p.z + out]
            }
            return mesh.resource(name: "note").map { ModelEntity(mesh: $0, materials: [assets.stain(color, mask: mask, roughness: 0.8)]) }
        }
        return [plate(dark, out: 0.00006, shift: [-0.00010, 0.00010]), plate(light, out: 0.00010, shift: .zero)].compactMap { $0 }
    }
}
