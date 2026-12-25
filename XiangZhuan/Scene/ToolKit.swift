import IncenseGeometry
import RealityKit
import SwiftUI
import UIKit

/// 灰押以外的几样工具：香箸、羽尘、香匙、香铲、线香，还有放它们的箸瓶和香盒。
///
/// 每件工具的原点都在干活的那一头：箸尖、羽尖、匙底、铲口、火头。
@MainActor
enum ToolKit {
    // MARK: 材质和零件

    private static func brass(_ assets: SceneAssets, _ roughness: Float = 1) -> PhysicallyBasedMaterial {
        assets.surface("brass", metallic: 1, roughness: roughness)
    }

    /// 白铜：给要练出来的那几样用。
    private static func silver(_ assets: SceneAssets) -> PhysicallyBasedMaterial {
        assets.surface("brass", tint: UIColor(red: 0.84, green: 0.82, blue: 0.78, alpha: 1), usesColorMap: false, metallic: 1, roughness: 0.95)
    }

    static func rod(_ points: [SIMD3<Float>], side: SIMD3<Float>, _ material: PhysicallyBasedMaterial, radii: @escaping (Float) -> SIMD2<Float>) -> Entity {
        guard let mesh = SurfaceMesh.tube(along: points, side: side, segments: 18, radii: radii).resource() else { return Entity() }
        return ModelEntity(mesh: mesh, materials: [material])
    }

    /// 两头两个控制点的圆顺曲线。
    static func curve(_ a: SIMD3<Float>, _ b: SIMD3<Float>, _ c: SIMD3<Float>, _ d: SIMD3<Float>, steps: Int = 30) -> [SIMD3<Float>] {
        (0...steps).map { i in
            let t = Float(i) / Float(steps), u = 1 - t
            return a * (u * u * u) + b * (3 * u * u * t) + c * (3 * u * t * t) + d * (t * t * t)
        }
    }

    /// 竹节：沿杆身均匀地鼓起几道，每节中间略收。返回 0...1。
    static func node(_ t: Float, count: Float) -> Float {
        let x = t * count, d = abs(x - x.rounded())
        return exp(-pow(d / 0.055, 2)) - 0.25 * sin(.pi * (x - x.rounded(.down)))
    }

    // MARK: 香箸

    /// 一双箸，尖朝下，杆沿 +y。
    static func chopsticks(_ style: ChopsticksStyle, assets: SceneAssets) -> Entity {
        let pair = Entity()
        let half = simd_length(AshBed.chopstickTips[0]) * style.spread
        let metal = style == .chain ? silver(assets) : brass(assets, 0.9)
        /// 箸头分得多开：链箸两根是散的，靠链子连着。
        let apart: Float = style == .chain ? 0.0095 : 0.0046
        var heads: [SIMD3<Float>] = []
        for sign: Float in [-1, 1] {
            let foot = SIMD3<Float>(sign * half, 0, 0), head = SIMD3<Float>(sign * apart, 0.162, sign * 0.0012)
            let points = (0...90).map { simd_mix(foot, head, SIMD3(repeating: Float($0) / 90)) }
            pair.addChild(rod(points, side: [1, 0, 0], metal) { t in
                let base = 0.0010 + 0.0012 * t.squareRoot()
                // 竹节只做在手握的上半截。
                let bump: Float = style == .bamboo && t > 0.42 ? node((t - 0.42) / 0.58, count: 5) * 0.0010 + 0.0003 : 0
                return SIMD2(repeating: base + bump)
            })
            heads.append(head)
            guard style == .chain else { continue }
            // 箸头一颗小圆球，扣着链环。
            let knob = ModelEntity(mesh: .generateSphere(radius: 0.0032), materials: [brass(assets)])
            knob.position = head + [0, 0.0022, 0]
            pair.addChild(knob)
        }
        if style == .chain {
            // 一条垂着的细链：小环一横一竖地套着。
            var links = SurfaceMesh()
            let count = 15
            for k in 0..<count {
                let t = (Float(k) + 0.5) / Float(count), x = t * 2 - 1
                let place = simd_mix(heads[0], heads[1], SIMD3(repeating: t)) + [0, 0.001 - 0.022 * (1 - x * x), 0.0040]
                let ring = (0...14).map { i -> SIMD3<Float> in
                    let a = Float(i) / 14 * 2 * .pi
                    return [cos(a) * 0.0017, sin(a) * 0.0011, 0]
                }
                let slope = atan2(0.044 * x, heads[1].x - heads[0].x) * 1.0
                let turn = simd_quatf(angle: slope, axis: [0, 0, 1]) * simd_quatf(angle: k % 2 == 0 ? 0 : .pi / 2, axis: [1, 0, 0])
                var m = simd_float4x4(turn)
                m.columns.3 = SIMD4(place, 1)
                links.append(SurfaceMesh.tube(along: ring, side: [0, 0, 1], segments: 6) { _ in [0.00034, 0.00034] }, transform: m)
            }
            if let mesh = links.resource(name: "chain") { pair.addChild(ModelEntity(mesh: mesh, materials: [brass(assets)])) }
        }
        return pair
    }

    // MARK: 羽尘

    /// 每种羽尘有多长，插瓶时按它算。
    static func featherLength(_ style: FeatherStyle) -> Float {
        switch style {
        case .goose: 0.128
        case .brush: 0.120
        case .peacock: 0.158
        }
    }

    /// 羽尖在原点，杆沿 +y，正面朝 +z。
    static func feather(_ style: FeatherStyle, assets: SceneAssets) -> Entity {
        switch style {
        case .goose: plume(length: 0.128, half: 0.0165, vaneEnd: 0.80, quillFrom: 0.03, material: assets.feather(), assets: assets)
        case .peacock: plume(length: 0.158, half: 0.0255, vaneEnd: 0.72, quillFrom: 0.21, material: assets.feather("peacock"), assets: assets)
        case .brush: brush(assets)
        }
    }

    private static func plume(length: Float, half: Float, vaneEnd: Float, quillFrom: Float, material: PhysicallyBasedMaterial, assets: SceneAssets) -> Entity {
        let feather = Entity()
        /// 羽轴微微弯着。
        func spine(_ t: Float) -> SIMD3<Float> { [0, t * length, 0.010 * sin(t * 2.2) - 0.004 * t] }
        var vane = SurfaceMesh()
        let rows = 40, columns = 12
        for i in 0...rows {
            let v = Float(i) / Float(rows)
            for j in 0...columns {
                let u = Float(j) / Float(columns), x = u * 2 - 1
                // 两边的羽枝往后兜一点，不是一张平纸。
                let p = spine(v * vaneEnd) + [x * half, abs(x) * -0.001, -0.0045 * x * x]
                vane.positions.append(p)
                let n = simd_normalize(SIMD3<Float>(x * 0.45, 0, 1))
                vane.normals.append(n)
                vane.tangents.append(simd_normalize([1, 0, -x * 0.45]))
                vane.bitangents.append([0, -1, 0])
                vane.uvs.append([u, v])
            }
        }
        let c = UInt32(columns + 1)
        for i in 0..<UInt32(rows) {
            for j in 0..<UInt32(columns) { vane.addQuad(i * c + j, i * c + j + 1, (i + 1) * c + j + 1, (i + 1) * c + j) }
        }
        if let mesh = vane.resource() { feather.addChild(ModelEntity(mesh: mesh, materials: [material])) }
        let quill = assets.plain(UIColor(red: 0.86, green: 0.80, blue: 0.68, alpha: 1), roughness: 0.5)
        feather.addChild(rod((1...30).map { spine(quillFrom + (1 - quillFrom) * Float($0) / 30) + [0, 0, 0.0002] }, side: [1, 0, 0], quill) { t in
            SIMD2(repeating: 0.0003 + 0.0007 * t)
        })
        return feather
    }

    /// 棕毫帚：一束棕毛散开，铜箍扎着，接一截竹柄。
    private static func brush(_ assets: SceneAssets) -> Entity {
        let brush = Entity()
        var hairs = SurfaceMesh()
        for k in 0..<130 {
            func r(_ i: Int) -> Float { Noise.hash(k, i, seed: 51) }
            let a = r(0) * 2 * .pi, d = r(1).squareRoot()
            let out = SIMD3<Float>(cos(a) * 1.5, 0, sin(a) * 0.75) * d
            let tip = out * 0.0105 + [0, 0.006 * d * d + 0.004 * r(2), 0]
            let root = out * 0.0030 + [0, 0.046, 0]
            let line = curve(tip, tip + (root - tip) * 0.3 + out * 0.0026, root - [0, 0.012, 0], root, steps: 5)
            hairs.append(SurfaceMesh.tube(along: line, side: [1, 0, 0], segments: 4) { t in SIMD2(repeating: 0.00022 + 0.00038 * t) })
        }
        let coir = assets.surface("bamboo", tint: UIColor(red: 0.62, green: 0.42, blue: 0.30, alpha: 1), roughness: 0.9, tile: [1, 2])
        if let mesh = hairs.resource(name: "brush") { brush.addChild(ModelEntity(mesh: mesh, materials: [coir])) }
        brush.addChild(rod((0...8).map { SIMD3<Float>(0, 0.043 + 0.0015 * Float($0), 0) }, side: [1, 0, 0], brass(assets)) { t in
            SIMD2<Float>(0.0056 - 0.0016 * t, 0.0036 - 0.0004 * t)
        })
        let bamboo = assets.surface("bamboo", tint: UIColor(red: 0.95, green: 0.82, blue: 0.66, alpha: 1), roughness: 0.42, tile: [0.5, 1])
        brush.addChild(rod((0...60).map { SIMD3<Float>(0, 0.054 + 0.066 * Float($0) / 60, 0) }, side: [1, 0, 0], bamboo) { t in
            SIMD2<Float>(repeating: 0.0027 + node(t, count: 3) * 0.0005)
        })
        return brush
    }

    // MARK: 香匙

    /// 匙头在圆匙坯子上往三个方向各拉长多少。
    private static func bowlSize(_ style: SpoonStyle) -> SIMD3<Float> {
        switch style {
        case .round: return SIMD3<Float>(1.28, 1, 0.92)
        case .willow: return SIMD3<Float>(1.95, 0.85, 0.66)
        case .lotus: return SIMD3<Float>(1.42, 1.15, 1.42)
        }
    }

    /// 香匙：匙底在原点，柄沿 +x 往上翘。`heap` 是匙里那一小堆粉。
    static func spoon(_ style: SpoonStyle, assets: SceneAssets) -> (tool: Entity, heap: ModelEntity) {
        let spoon = Entity()
        let metal = style == .lotus ? silver(assets) : brass(assets)
        let profile: [SIMD2<Float>] = [
            [0, 0], [0.0040, 0.0004], [0.0075, 0.0021], [0.0094, 0.0048], [0.0097, 0.0055], [0.0093, 0.0057], [0.0088, 0.0050],
            [0.0070, 0.0029], [0.0040, 0.0014], [0, 0.0010],
        ]
        /// 荷叶的边：五道浅弯，越靠边越明显。
        func leaf(_ angle: Float, _ height: Float) -> Float {
            1 + 0.10 * min(max(height / 0.0055, 0), 1) * cos(5 * angle)
        }
        let size = bowlSize(style)
        let lobes: ((Float, Float) -> Float)? = style == .lotus ? { leaf($0, $1) } : nil
        var bowl = SurfaceMesh.lathe(profile: SurfaceMesh.smoothProfile(profile, subdivisions: 4), segments: 80, lobes: lobes)
        /// 柳叶：越往匙尖越窄，收成一个尖。
        func shaped(_ p: SIMD3<Float>) -> SIMD3<Float> {
            var q = p * size
            if style == .willow {
                let k: Float = min(max(-p.x / 0.0097, 0), 1)
                q.z *= 1 - 0.55 * k * k
            }
            return q
        }
        bowl.positions = bowl.positions.map(shaped)
        bowl.normals = bowl.normals.map { simd_normalize($0 / size) }
        if let mesh = bowl.resource() { spoon.addChild(ModelEntity(mesh: mesh, materials: [metal])) }

        let edge: Float = 0.0088 * size.x, rise: Float = 0.0046 * size.y
        spoon.addChild(rod(curve([edge, rise, 0], [edge + 0.011, 0.0065, 0], [0.050, 0.030, 0], [0.128, 0.062, 0], steps: 70), side: [0, 0, 1], metal) { t in
            let bump: Float = style == .round || t < 0.45 ? 0 : node((t - 0.45) / 0.55, count: 4) * 0.0008
            let w: Float = 0.0016 + 0.0009 * t + bump
            return style == .round ? SIMD2(w * 1.2, w * 0.8) : SIMD2(w, w)
        })
        if style == .lotus {
            // 柄尾一颗莲蓬。
            let pod = ModelEntity(mesh: .generateSphere(radius: 0.0042), materials: [brass(assets)])
            pod.position = [0.130, 0.063, 0]
            spoon.addChild(pod)
        }
        var mound = SurfaceMesh.disc(radius: 0.0086, rings: 12, segments: 40) { p in
            let r = simd_length(p) / 0.0086
            return 0.0030 * (1 - r * r) + 0.0005 * Noise.fractal(p * 700, octaves: 2, seed: 9)
        }
        mound.positions = mound.positions.map { let q = shaped($0); return [q.x * 0.96, q.y, q.z * 0.96] }
        let heap = ModelEntity()
        if let mesh = mound.resource() { heap.model = ModelComponent(mesh: mesh, materials: []) }
        heap.position.y = 0.0036 * size.y
        spoon.addChild(heap)
        return (spoon, heap)
    }

    // MARK: 香铲

    /// 柄尾，敲模具用的就是这一头。
    static let shovelEnd = SIMD3<Float>(0.128, 0.064, 0)

    /// 香铲：铲口的中点在原点，铲面沿 +x 斜着往上，接一根细柄。
    static func shovel(_ style: ShovelStyle, assets: SceneAssets) -> Entity {
        let shovel = Entity()
        let w = CGFloat(style.halfWidth) * 1000
        // 俯视的铲面（毫米），先画 y > 0 的半边，再对称过去。
        var half: [CGPoint] = []
        func bend(_ a: CGPoint, _ b: CGPoint, _ c: CGPoint, _ d: CGPoint) {
            for i in 0...16 {
                let t = CGFloat(i) / 16, u = 1 - t
                let p = (u * u * u, 3 * u * u * t, 3 * u * t * t, t * t * t)
                half.append(CGPoint(x: a.x * p.0 + b.x * p.1 + c.x * p.2 + d.x * p.3, y: a.y * p.0 + b.y * p.1 + c.y * p.2 + d.y * p.3))
            }
        }
        switch style {
        case .axe:
            // 斧头：刃口微弧，两边往里凹。
            bend(CGPoint(x: -1.2, y: 0), CGPoint(x: -1.2, y: w * 0.4), CGPoint(x: -0.6, y: w * 0.8), CGPoint(x: 1.6, y: w))
            bend(CGPoint(x: 1.6, y: w), CGPoint(x: 8, y: w * 0.45), CGPoint(x: 16, y: w * 0.36), CGPoint(x: 25, y: 3.4))
        case .flat:
            // 长梯形，口宽，往柄收窄。
            half = [CGPoint(x: 0, y: 0), CGPoint(x: 0, y: w), CGPoint(x: 1, y: w)]
            bend(CGPoint(x: 1, y: w), CGPoint(x: 14, y: w * 0.88), CGPoint(x: 27, y: w * 0.66), CGPoint(x: 32, y: 6.4))
            half.append(CGPoint(x: 34, y: 3.2))
        case .ruyi:
            // 如意头：当中一个平口，两边各卷一朵云。
            half = [CGPoint(x: 0, y: 0), CGPoint(x: 0, y: w * 0.93)]
            bend(CGPoint(x: 0, y: w * 0.93), CGPoint(x: 2, y: w * 1.04), CGPoint(x: 9, y: w * 1.10), CGPoint(x: 12, y: w * 0.84))
            bend(CGPoint(x: 12, y: w * 0.84), CGPoint(x: 14, y: w * 0.64), CGPoint(x: 11, y: w * 0.56), CGPoint(x: 13, y: w * 0.50))
            bend(CGPoint(x: 13, y: w * 0.50), CGPoint(x: 22, y: w * 0.62), CGPoint(x: 25, y: w * 0.22), CGPoint(x: 28, y: 3.2))
        }
        let line = CGMutablePath()
        line.addLines(between: half + half.reversed().map { CGPoint(x: $0.x, y: -$0.y) })
        line.closeSubpath()
        let metal = style == .ruyi ? silver(assets) : brass(assets)
        // 铲面是锤平磨光的，一整片干净的光，不要拉丝纹。
        let honed = assets.plain(
            style == .ruyi ? UIColor(red: 0.84, green: 0.82, blue: 0.78, alpha: 1) : UIColor(red: 0.90, green: 0.75, blue: 0.51, alpha: 1),
            metallic: 1, roughness: 0.34
        )
        let blade = MoldModel.extrude(Path(line.normalized(using: .winding)), depth: 0.0010, chamfer: 0.0003, crown: 0.30, honed)
        let tilt: Float = 0.44, joint: Float = style == .flat ? 0.0315 : 0.0250
        blade.orientation = simd_quatf(angle: tilt, axis: [0, 0, 1])
        shovel.addChild(blade)
        let neck = SIMD3<Float>(joint * cos(tilt), joint * sin(tilt) + 0.0008, 0)
        shovel.addChild(rod(curve(neck, neck + [0.012, 0.0055, 0], [0.070, 0.036, 0], shovelEnd, steps: 70), side: [0, 0, 1], metal) { t in
            let bump: Float = style == .axe || t < 0.35 ? 0 : node((t - 0.35) / 0.65, count: 5) * 0.0009
            return SIMD2(repeating: 0.0015 + 0.0011 * t + bump)
        })
        return shovel
    }

    // MARK: 线香

    /// 一根点着的线香，火头在原点，香身沿 +y。
    static func stick(assets: SceneAssets) -> Entity {
        let stick = Entity()
        let body = assets.dust("powder", tint: UIColor(red: 0.46, green: 0.27, blue: 0.17, alpha: 1), tile: [0.3, 2])
        stick.addChild(rod((0...12).map { [0, 0.0024 + 0.150 * Float($0) / 12, 0] }, side: [1, 0, 0], body) { _ in [0.00115, 0.00115] })
        let ash = assets.plain(UIColor(white: 0.62, alpha: 1), roughness: 1)
        stick.addChild(rod([[0, 0.0012, 0], [0, 0.0020, 0], [0, 0.0028, 0]], side: [1, 0, 0], ash) { _ in [0.00125, 0.00125] })
        let fire = assets.glowing(UIColor(red: 1, green: 0.30, blue: 0.06, alpha: 1), intensity: 4)
        stick.addChild(ModelEntity(mesh: .generateSphere(radius: 0.00125), materials: [fire]))
        let glow = ModelEntity(mesh: .generatePlane(width: 0.020, height: 0.020), materials: [assets.halo()])
        glow.components.set(BillboardComponent())
        stick.addChild(glow)
        return stick
    }

    // MARK: 箸瓶、香盒

    /// 瓶和盒跟炉子是一套，古人叫"炉瓶三事"。
    private static func ware(_ style: CenserStyle, _ assets: SceneAssets) -> PhysicallyBasedMaterial {
        switch style {
        case .bo: return CenserModels.satin(assets, UIColor(red: 0.86, green: 0.74, blue: 0.60, alpha: 1), tile: [2, 0.6])
        case .qiaoer: return CenserModels.bronze(assets, 0.80, 0.62, 0.50, tile: [1, 0.7])
        case .youer: return CenserModels.satin(assets, UIColor(red: 0.62, green: 0.36, blue: 0.27, alpha: 1), tile: [2, 0.6])
        case .li: return CenserModels.glazed(assets.plain(CenserModels.fenqing, roughness: 0.34))
        case .ru: return CenserModels.glazed(assets.plain(CenserModels.tianqing, roughness: 0.34), gloss: 0.16)
        case .gilt:
            var m = assets.surface("brass", tint: UIColor(red: 1, green: 0.90, blue: 0.72, alpha: 1), metallic: 1, roughness: 0.75, tile: [3, 1])
            m.clearcoat = 0.3
            return m
        }
    }

    private static func turned(_ profile: [SIMD2<Float>], _ material: PhysicallyBasedMaterial) -> Entity {
        guard let mesh = SurfaceMesh.lathe(profile: SurfaceMesh.smoothProfile(profile, subdivisions: 7), segments: 96).resource() else { return Entity() }
        return ModelEntity(mesh: mesh, materials: [material])
    }

    /// 箸瓶：小玉壶春的样子，瓶口刚好插得下几样工具。底面在原点。
    static func vase(_ style: CenserStyle, assets: SceneAssets) -> Entity {
        turned([
            [0, 0.0010], [0.0120, 0.0004], [0.0142, 0.0008], [0.0146, 0.0030], [0.0140, 0.0058], [0.0172, 0.0120], [0.0216, 0.0220],
            [0.0222, 0.0320], [0.0190, 0.0440], [0.0140, 0.0540], [0.0118, 0.0620], [0.0126, 0.0690], [0.0156, 0.0735],
            [0.0160, 0.0748], [0.0146, 0.0750], [0.0112, 0.0700], [0.0098, 0.0620], [0.0100, 0.0400],
        ], ware(style, assets))
    }

    static let boxMouth: Float = 0.0170

    /// 香盒：扁圆小盒。盒身底面在原点；盖子单独一件，扣上时放在 `boxMouth` 高处。
    static func box(_ style: CenserStyle, assets: SceneAssets) -> (body: Entity, lid: Entity) {
        let material = ware(style, assets)
        let body = turned([
            [0, 0.0006], [0.0170, 0.0004], [0.0190, 0.0010], [0.0196, 0.0030], [0.0250, 0.0075], [0.0282, 0.0140], [0.0284, 0.0168],
            [0.0276, 0.0174], [0.0264, 0.0168], [0.0258, 0.0120], [0.0240, 0.0080],
        ], material)
        let lid = turned([
            [0.0262, 0.0006], [0.0284, 0.0002], [0.0286, 0.0024], [0.0268, 0.0068], [0.0210, 0.0104], [0.0120, 0.0122], [0.0046, 0.0128],
            [0.0034, 0.0140], [0.0044, 0.0162], [0.0036, 0.0184], [0, 0.0190],
        ], material)
        return (body, lid)
    }

    /// 盒里的香粉：一小堆，舀过的地方有坑。
    static func boxPowder() -> MeshResource? {
        SurfaceMesh.disc(radius: 0.0256, rings: 24, segments: 64) { p in
            let scoop = simd_distance(p, [0.008, 0.007]) / 0.011
            return 0.0025 * (1 - simd_length(p) / 0.0256) + 0.0010 * Noise.fractal(p * 260, octaves: 3, seed: 3) - 0.0032 * exp(-scoop * scoop)
        }.resource()
    }
}
