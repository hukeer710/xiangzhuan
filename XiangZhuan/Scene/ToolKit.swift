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
        assets.surface("brass", tint: silverTint, usesColorMap: false, metallic: 1, roughness: 0.95)
    }

    static let silverTint = UIColor(red: 0.84, green: 0.82, blue: 0.78, alpha: 1)
    /// 紫铜。
    static let copperTint = UIColor(red: 0.74, green: 0.40, blue: 0.27, alpha: 1)
    /// 带手工痕迹的紫铜：借黄铜的贴图，往红里染。
    static func copper(_ assets: SceneAssets, tile: SIMD2<Float> = [1, 1]) -> PhysicallyBasedMaterial {
        assets.surface("brass", tint: UIColor(red: 0.82, green: 0.55, blue: 0.56, alpha: 1), metallic: 1, roughness: 0.90, tile: tile)
    }

    /// 鎏金：比黄铜更暖更亮，用在箍、顶这些小零件上。
    private static func gold(_ assets: SceneAssets) -> PhysicallyBasedMaterial {
        assets.surface("brass", tint: UIColor(red: 1, green: 0.86, blue: 0.58, alpha: 1), metallic: 1, roughness: 0.8)
    }

    /// 上了漆、磨得发亮的木头。
    private static func polished(_ assets: SceneAssets, _ r: CGFloat, _ g: CGFloat, _ b: CGFloat, tile: SIMD2<Float> = [0.3, 1]) -> PhysicallyBasedMaterial {
        var m = assets.surface("wood", tint: UIColor(red: r, green: g, blue: b, alpha: 1), roughness: 0.7, tile: tile)
        m.clearcoat = 0.6
        m.clearcoatRoughness = 0.18
        return m
    }

    /// 玉、贝这类半透的东西：表面一层柔光。
    private static func lustrous(_ assets: SceneAssets, _ name: String, tile: SIMD2<Float> = [1, 1]) -> PhysicallyBasedMaterial {
        var m = assets.surface(name, roughness: 0.38, tile: tile, specular: 0.6)
        m.clearcoat = 0.8
        m.clearcoatRoughness = 0.12
        return m
    }

    /// 车出来的小零件，轴沿 +y。
    static func turned(_ profile: [SIMD2<Float>], _ material: PhysicallyBasedMaterial, segments: Int = 48) -> Entity {
        guard let mesh = SurfaceMesh.lathe(profile: SurfaceMesh.smoothProfile(profile, subdivisions: 6), segments: segments).resource() else { return Entity() }
        return ModelEntity(mesh: mesh, materials: [material])
    }

    /// 杆上的一道箍：两边起棱，当中微凹。
    private static func collar(_ parent: Entity, at p: SIMD3<Float>, along d: SIMD3<Float>, radius r: Float, length l: Float, _ material: PhysicallyBasedMaterial) {
        let ring = turned([[r * 0.80, 0], [r * 1.18, l * 0.04], [r * 1.24, l * 0.14], [r * 1.06, l * 0.30], [r * 1.03, l * 0.50], [r * 1.06, l * 0.70], [r * 1.24, l * 0.86], [r * 1.18, l * 0.96], [r * 0.80, l]], material)
        ring.position = p - d * l / 2
        ring.orientation = simd_quatf(from: [0, 1, 0], to: d)
        parent.addChild(ring)
    }

    /// 杆头的一颗花苞。
    private static func bud(_ parent: Entity, at p: SIMD3<Float>, along d: SIMD3<Float>, radius r: Float, _ material: PhysicallyBasedMaterial) {
        let top = turned([[r * 0.55, -r * 0.3], [r * 0.95, 0], [r * 0.80, r * 0.35], [r * 0.62, r * 0.60], [r * 1.05, r * 1.10], [r * 1.22, r * 1.75], [r * 0.98, r * 2.50], [r * 0.42, r * 3.10], [0, r * 3.45]], material)
        top.position = p
        top.orientation = simd_quatf(from: [0, 1, 0], to: d)
        parent.addChild(top)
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
            if style == .ebony || style == .twist || style == .jade {
                fineStick(pair, style, from: foot, to: head, assets)
                continue
            }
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

    /// 几节拼成的箸：乌木镶银、绞丝、玉。
    private static func fineStick(_ pair: Entity, _ style: ChopsticksStyle, from foot: SIMD3<Float>, to head: SIMD3<Float>, _ assets: SceneAssets) {
        let along = simd_normalize(head - foot)
        func at(_ t: Float) -> SIMD3<Float> { simd_mix(foot, head, SIMD3(repeating: t)) }
        func width(_ t: Float) -> Float { 0.0010 + 0.0012 * t.squareRoot() }
        /// 从 `a` 到 `b` 的一节，粗细照整根箸的收分，再乘 `scale`。
        func part(_ a: Float, _ b: Float, scale: Float = 1, _ material: PhysicallyBasedMaterial) {
            let steps = max(Int((b - a) * 70), 3)
            pair.addChild(rod((0...steps).map { at(a + (b - a) * Float($0) / Float(steps)) }, side: [1, 0, 0], material) { t in
                SIMD2(repeating: width(a + (b - a) * t) * scale)
            })
        }
        switch style {
        case .ebony:
            let bright = silver(assets)
            part(0, 0.20, bright)
            part(0.19, 0.86, scale: 1.12, polished(assets, 0.36, 0.28, 0.25))
            part(0.85, 0.995, scale: 1.10, bright)
            collar(pair, at: at(0.20), along: along, radius: width(0.20) * 1.08, length: 0.0050, bright)
            collar(pair, at: at(0.855), along: along, radius: width(0.855) * 1.10, length: 0.0060, bright)
        case .twist:
            let bright = silver(assets), warm = gold(assets)
            part(0, 0.47, bright)
            part(0.92, 0.985, bright)
            // 三股银丝绞在一起，越往上绞得越粗。
            let side = simd_normalize(simd_cross(along, [0, 0, 1])), other = simd_cross(along, side)
            for strand in 0..<3 {
                let line = (0...220).map { i -> SIMD3<Float> in
                    let u = Float(i) / 220, t = 0.46 + 0.47 * u
                    let a = u * 9 * 2 * .pi + Float(strand) / 3 * 2 * .pi, r = width(t) * 0.60
                    return at(t) + side * cos(a) * r + other * sin(a) * r
                }
                pair.addChild(rod(line, side: along, bright) { u in SIMD2(repeating: width(0.46 + 0.47 * u) * 0.60) })
            }
            collar(pair, at: at(0.465), along: along, radius: width(0.465) * 1.12, length: 0.0050, warm)
            collar(pair, at: at(0.925), along: along, radius: width(0.925) * 1.12, length: 0.0050, warm)
            bud(pair, at: at(0.985), along: along, radius: 0.0021, warm)
        default:
            let stone = lustrous(assets, "jade", tile: [1, 0.7]), warm = gold(assets)
            part(0, 0.76, scale: 1.04, stone)
            part(0.76, 0.985, scale: 1.04, stone)
            for t: Float in [0.745, 0.790] { collar(pair, at: at(t), along: along, radius: width(t) * 1.05, length: 0.0034, warm) }
            collar(pair, at: at(0.978), along: along, radius: width(0.978) * 1.05, length: 0.0046, warm)
            bud(pair, at: at(0.99), along: along, radius: 0.0023, warm)
        }
    }

    // MARK: 羽尘

    /// 每种羽尘有多长，插瓶时按它算。
    static func featherLength(_ style: FeatherStyle) -> Float {
        switch style {
        case .goose: 0.128
        case .crane: 0.140
        case .brush: 0.120
        case .pheasant: 0.172
        case .peacock: 0.158
        case .whisk: 0.168
        }
    }

    /// 羽尖在原点，杆沿 +y，正面朝 +z。
    static func feather(_ style: FeatherStyle, assets: SceneAssets) -> Entity {
        switch style {
        case .goose: plume(length: 0.128, half: 0.0165, vaneEnd: 0.80, quillFrom: 0.03, material: assets.feather(), assets: assets)
        case .peacock: plume(length: 0.158, half: 0.0255, vaneEnd: 0.72, quillFrom: 0.21, material: assets.feather("peacock"), assets: assets)
        case .crane: plume(length: 0.140, half: 0.0165, vaneEnd: 0.82, quillFrom: 0.03, material: assets.feather("crane"), assets: assets)
        case .pheasant: plume(length: 0.172, half: 0.0118, vaneEnd: 0.84, quillFrom: 0.02, material: assets.feather("pheasant"), assets: assets)
        case .brush: brush(assets)
        case .whisk: whisk(assets)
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

    /// 拂尘：一大束马尾，朱漆柄，铜箍铜顶。毛尖在原点。
    private static func whisk(_ assets: SceneAssets) -> Entity {
        let whisk = Entity()
        let root: Float = 0.088
        // 几十缕长毛，每一缕收成一个尖，整束往一边垂成一道弯。深浅三拨，才看得出层次。
        for (shade, seed) in [(CGFloat(0.97), 71), (0.90, 72), (0.80, 73)] {
            var hairs = SurfaceMesh()
            for lock in 0..<16 {
                func l(_ i: Int) -> Float { Noise.hash(lock, i, seed: seed) }
                let a = l(0) * 2 * .pi, d = l(1).squareRoot()
                let out = SIMD3<Float>(cos(a) * 1.15, 0, sin(a) * 0.80) * d
                let sweep = 0.0085 + 0.0060 * (l(2) - 0.5)
                let end = out * 0.0088 + [sweep, 0.0170 * l(3), 0]
                for k in 0..<13 {
                    func h(_ i: Int) -> Float { Noise.hash(lock * 40 + k, i, seed: seed + 10) - 0.5 }
                    let stray = SIMD3<Float>(h(0), 0, h(1))
                    let tip = end + stray * 0.0022 + [0, h(2) * 0.012, 0]
                    let start = out * 0.0030 + stray * 0.0018 + [0, root, 0]
                    let low = tip + [-0.0050 + out.x * 0.002, root * 0.26, 0] + stray * 0.0060
                    let high = start + out * 0.0125 + stray * 0.0040 - [0.0045, root * 0.42, 0]
                    let line = curve(tip, low, high, start, steps: 12)
                    hairs.append(SurfaceMesh.tube(along: line, side: [1, 0, 0], segments: 4) { t in SIMD2(repeating: 0.00007 + 0.00026 * min(t * 2.5, 1)) })
                }
            }
            var tail = assets.plain(UIColor(red: shade, green: shade * 0.975, blue: shade * 0.92, alpha: 1), roughness: 0.55)
            tail.sheen = .init(tint: UIColor(white: 0.6, alpha: 1))
            if let mesh = hairs.resource(name: "whisk") { whisk.addChild(ModelEntity(mesh: mesh, materials: [tail])) }
        }
        let warm = gold(assets)
        // 铜箍收住毛根，像一只倒扣的小钟。
        let cap = turned([[0.0046, -0.0035], [0.0052, -0.0030], [0.0050, 0], [0.0044, 0.0040], [0.0034, 0.0062], [0.0036, 0.0072], [0.0028, 0.0082], [0, 0.0084]], warm)
        cap.position.y = root
        whisk.addChild(cap)
        var lacquer = assets.plain(UIColor(red: 0.50, green: 0.075, blue: 0.045, alpha: 1), roughness: 0.4)
        lacquer.clearcoat = 1.0
        lacquer.clearcoatRoughness = 0.08
        whisk.addChild(rod((0...40).map { SIMD3<Float>(0, root + 0.007 + 0.066 * Float($0) / 40, 0) }, side: [1, 0, 0], lacquer) { t in
            SIMD2(repeating: 0.0023 + 0.0009 * sin(t * .pi))
        })
        collar(whisk, at: [0, root + 0.0385, 0], along: [0, 1, 0], radius: 0.0032, length: 0.0050, warm)
        bud(whisk, at: [0, root + 0.0725, 0], along: [0, 1, 0], radius: 0.0025, warm)
        return whisk
    }

    // MARK: 香匙

    /// 匙头在圆匙坯子上往三个方向各拉长多少。
    private static func bowlSize(_ style: SpoonStyle) -> SIMD3<Float> {
        switch style {
        case .round: return SIMD3<Float>(1.28, 1, 0.92)
        case .willow: return SIMD3<Float>(1.95, 0.85, 0.66)
        case .bamboo: return SIMD3<Float>(1.62, 0.95, 0.80)
        case .lotus: return SIMD3<Float>(1.42, 1.15, 1.42)
        case .shell: return SIMD3<Float>(1.45, 0.95, 1.62)
        case .gourd: return SIMD3<Float>(2.15, 1.20, 2.15)
        }
    }

    private static func bambooSkin(_ assets: SceneAssets, tile: SIMD2<Float>) -> PhysicallyBasedMaterial {
        assets.surface("bamboo", tint: UIColor(red: 0.95, green: 0.82, blue: 0.66, alpha: 1), roughness: 0.42, tile: tile)
    }

    /// 香匙：匙底在原点，柄沿 +x 往上翘。`heap` 是匙里那一小堆粉。
    static func spoon(_ style: SpoonStyle, assets: SceneAssets) -> (tool: Entity, heap: ModelEntity) {
        let spoon = Entity()
        /// 匙头、匙柄各用什么做。
        let (metal, stem): (PhysicallyBasedMaterial, PhysicallyBasedMaterial) = switch style {
        case .round, .willow: (brass(assets), brass(assets))
        case .lotus: (silver(assets), silver(assets))
        case .bamboo: (bambooSkin(assets, tile: [1, 2]), bambooSkin(assets, tile: [0.5, 1]))
        case .shell: (lustrous(assets, "pearl", tile: [2, 1]), silver(assets))
        case .gourd: (lustrous(assets, "gourd", tile: [2, 1]), polished(assets, 0.62, 0.40, 0.34))
        }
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
        var bowl = SurfaceMesh.lathe(profile: SurfaceMesh.smoothProfile(profile, subdivisions: 4), segments: style == .shell ? 360 : 100, lobes: lobes)
        /// 柳叶：越往匙尖越窄，收成一个尖。
        func shaped(_ p: SIMD3<Float>) -> SIMD3<Float> {
            var q = p * size
            if style == .willow {
                let k: Float = min(max(-p.x / 0.0097, 0), 1)
                q.z *= 1 - 0.55 * k * k
            }
            let unit = min(simd_length(SIMD2(p.x, p.z)) / 0.0097, 1)
            switch style {
            case .bamboo:
                // 方头：圆撑成圆角的长方。
                let c = abs(p.x) / max(unit * 0.0097, 1e-6), d = abs(p.z) / max(unit * 0.0097, 1e-6)
                // 匙心没有方向可言，不用撑。
                let square: Float = unit < 1e-4 ? 1 : 1 / pow(pow(c, 4) + pow(d, 4), 0.25)
                q.x *= square
                q.z *= square
            case .shell:
                // 贝壳：靠柄的一头收窄，肋从铰合处散开，边沿跟着一起起伏。
                let k = min(max(p.x / 0.0097, 0), 1)
                q.z *= 1 - 0.52 * k * k
                let hinge = SIMD2<Float>(0.0097 * size.x * 1.06, 0)
                let a = atan2(q.z, hinge.x - q.x), rib = 1 - 2 * pow(abs(sin(a * 13)), 1.6)
                q.y += 0.00062 * rib * pow(unit, 1.4)
                let ripple = 1 + 0.022 * rib * pow(unit, 6) * min(max(-p.x / 0.0097 + 0.8, 0), 1)
                q.x *= ripple
                q.z *= ripple
            case .gourd:
                // 葫芦：前头一个大肚，后头一个小肚，当中收腰。
                let x = min(max(p.x / 0.0097, -0.999), 0.999)
                func round(_ c: Float, _ r: Float) -> Float { max(r * r - (x - c) * (x - c), 0).squareRoot() }
                let big = round(-0.36, 0.64), small = round(0.62, 0.38), waist: Float = x > 0.1 && x < 0.6 ? 0.25 : 0
                q.z *= max(big, small, waist) / (1 - x * x).squareRoot()
                q.x += 0.0075
            default: break
            }
            return q
        }
        bowl.positions = bowl.positions.map(shaped)
        if style == .shell || style == .gourd || style == .bamboo { bowl.relight() } else { bowl.normals = bowl.normals.map { simd_normalize($0 / size) } }
        if let mesh = bowl.resource() { spoon.addChild(ModelEntity(mesh: mesh, materials: [metal])) }

        let edge: Float = 0.0088 * size.x + (style == .gourd ? 0.0075 : 0), rise: Float = 0.0046 * size.y
        spoon.addChild(rod(curve([edge, rise, 0], [edge + 0.011, 0.0065, 0], [0.050, 0.030, 0], [0.128, 0.062, 0], steps: 70), side: [0, 0, 1], stem) { t in
            if style == .bamboo { return [0.0026 - 0.0007 * sin(t * .pi) + node(t, count: 3) * 0.0004, 0.0011 + node(t, count: 3) * 0.0004] }
            if style == .gourd { return SIMD2(repeating: 0.0017 + 0.0014 * t) }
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
        let tail = SIMD3<Float>(0.128, 0.062, 0), lean = simd_normalize(SIMD3<Float>(0.078, 0.032, 0))
        if style == .shell {
            // 银托扣着贝壳，柄尾一颗珠子。
            collar(spoon, at: [edge + 0.0010, rise + 0.0006, 0], along: simd_normalize([0.9, 0.35, 0]), radius: 0.0021, length: 0.0050, stem)
            collar(spoon, at: tail, along: lean, radius: 0.0025, length: 0.0036, stem)
            let bead = ModelEntity(mesh: .generateSphere(radius: 0.0037), materials: [lustrous(assets, "pearl")])
            bead.position = tail + lean * 0.0046
            spoon.addChild(bead)
        }
        if style == .gourd {
            collar(spoon, at: [edge + 0.0012, rise + 0.0006, 0], along: simd_normalize([0.9, 0.35, 0]), radius: 0.0021, length: 0.0054, gold(assets))
            bud(spoon, at: tail, along: lean, radius: 0.0027, gold(assets))
        }
        var mound = SurfaceMesh.disc(radius: 0.0086, rings: 12, segments: 40) { p in
            let r = simd_length(p) / 0.0086
            return 0.0030 * (1 - r * r) + 0.0005 * Noise.fractal(p * 700, octaves: 2, seed: 9)
        }
        let middle: Float = style == .gourd ? 0.0075 : 0
        mound.positions = mound.positions.map { let q = shaped($0); return [(q.x - middle) * 0.96 + middle, q.y, q.z * 0.96] }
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
        case .leaf:
            // 蕉叶：叶边三处裂口，往叶柄收成一条。
            half = [CGPoint(x: -0.6, y: 0)]
            bend(CGPoint(x: -0.6, y: w * 0.3), CGPoint(x: -0.4, y: w * 0.8), CGPoint(x: 1, y: w * 0.98), CGPoint(x: 5, y: w))
            bend(CGPoint(x: 5, y: w), CGPoint(x: 8, y: w), CGPoint(x: 10, y: w * 0.97), CGPoint(x: 12, y: w * 0.93))
            half.append(CGPoint(x: 10.2, y: w * 0.70))
            bend(CGPoint(x: 13.2, y: w * 0.90), CGPoint(x: 16, y: w * 0.85), CGPoint(x: 18, y: w * 0.79), CGPoint(x: 20, y: w * 0.72))
            half.append(CGPoint(x: 18.2, y: w * 0.50))
            bend(CGPoint(x: 21.2, y: w * 0.68), CGPoint(x: 26, y: w * 0.52), CGPoint(x: 30, y: w * 0.26), CGPoint(x: 34, y: 2.4))
        case .moon:
            // 月牙：刃口是一道长弧，两角往后弯，当中接柄。
            bend(CGPoint(x: -2.4, y: 0), CGPoint(x: -2.4, y: w * 0.42), CGPoint(x: -0.6, y: w * 0.92), CGPoint(x: 12, y: w))
            bend(CGPoint(x: 12, y: w), CGPoint(x: 7.4, y: w * 0.78), CGPoint(x: 6.6, y: w * 0.52), CGPoint(x: 9, y: w * 0.34))
            bend(CGPoint(x: 9, y: w * 0.34), CGPoint(x: 11, y: w * 0.22), CGPoint(x: 15, y: 3.4), CGPoint(x: 25, y: 3.0))
        case .bat:
            // 蝠：翅尖在铲口两头，翅后三道圆弧，尾巴接柄。
            half = [CGPoint(x: 0, y: 0), CGPoint(x: 0, y: w * 0.90)]
            bend(CGPoint(x: 0, y: w * 0.90), CGPoint(x: 0.6, y: w * 1.0), CGPoint(x: 3.0, y: w * 1.02), CGPoint(x: 4.4, y: w * 0.96))
            bend(CGPoint(x: 4.4, y: w * 0.96), CGPoint(x: 10.5, y: w * 0.99), CGPoint(x: 14.5, y: w * 0.82), CGPoint(x: 11.4, y: w * 0.66))
            bend(CGPoint(x: 11.4, y: w * 0.66), CGPoint(x: 17, y: w * 0.68), CGPoint(x: 20.5, y: w * 0.50), CGPoint(x: 16.6, y: w * 0.36))
            bend(CGPoint(x: 16.6, y: w * 0.36), CGPoint(x: 23, y: w * 0.40), CGPoint(x: 27, y: w * 0.20), CGPoint(x: 30, y: 3.0))
        }
        let line = CGMutablePath()
        line.addLines(between: half + half.reversed().map { CGPoint(x: $0.x, y: -$0.y) })
        line.closeSubpath()
        /// 铲面和柄的颜色。
        let (tint, metal): (UIColor, PhysicallyBasedMaterial) = switch style {
        case .axe, .flat: (UIColor(red: 0.90, green: 0.75, blue: 0.51, alpha: 1), brass(assets))
        case .ruyi, .moon: (silverTint, silver(assets))
        // 蕉叶是青铜里透一点绿。
        case .leaf: (UIColor(red: 0.62, green: 0.66, blue: 0.42, alpha: 1), brass(assets))
        case .bat: (copperTint, copper(assets))
        }
        // 铲面是锤平磨光的，一整片干净的光，不要拉丝纹。
        let honed = assets.plain(tint, metallic: 1, roughness: 0.34)
        let blade = MoldModel.extrude(Path(line.normalized(using: .winding)), depth: 0.0010, chamfer: 0.0003, crown: 0.30, honed)
        ornament(blade, style, honed, assets)
        let tilt: Float = 0.44
        let joint: Float = switch style {
        case .flat, .leaf: 0.0315
        case .bat: 0.0275
        default: 0.0250
        }
        blade.orientation = simd_quatf(angle: tilt, axis: [0, 0, 1])
        shovel.addChild(blade)
        let neck = SIMD3<Float>(joint * cos(tilt), joint * sin(tilt) + 0.0008, 0)
        shovel.addChild(rod(curve(neck, neck + [0.012, 0.0055, 0], [0.070, 0.036, 0], shovelEnd, steps: 70), side: [0, 0, 1], metal) { t in
            let bump: Float = style == .axe || style == .leaf || t < 0.35 ? 0 : node((t - 0.35) / 0.65, count: 5) * 0.0009
            return SIMD2(repeating: 0.0015 + 0.0011 * t + bump)
        })
        return shovel
    }

    /// 铲面上的纹饰：蕉叶的叶脉、月牙的金线、蝙蝠的翅骨。
    private static func ornament(_ blade: Entity, _ style: ShovelStyle, _ honed: PhysicallyBasedMaterial, _ assets: SceneAssets) {
        // 挤出时上下各多出一圈倒角，上表面从模型里量，纹饰才不会埋进去。
        let top = blade.visualBounds(relativeTo: blade).max.y, w = style.halfWidth
        /// 从 a 到 b 一道鼓起的筋，中间往 `bow` 偏，两头收细。单位米，(前后, 左右)。
        func rib(_ a: SIMD2<Float>, _ b: SIMD2<Float>, bow: SIMD2<Float> = .zero, width: Float, _ material: PhysicallyBasedMaterial) {
            let points = (0...24).map { i -> SIMD3<Float> in
                let t = Float(i) / 24, p = a + (b - a) * t + bow * (4 * t * (1 - t))
                return [p.x, top, p.y]
            }
            blade.addChild(rod(points, side: [0, 1, 0], material) { t in SIMD2(repeating: width * (0.35 + 0.65 * (1 - t))) })
        }
        switch style {
        case .leaf:
            rib([0.033, 0], [0.0010, 0], width: 0.00085, honed)
            for side: Float in [-1, 1] {
                for k in 0..<7 {
                    let x = 0.0295 - 0.0042 * Float(k), out = min(w * 0.90, 0.0045 + 0.0024 * Float(k))
                    rib([x, 0], [max(x - 0.0050, 0.0012), side * out], bow: [0.0012, 0], width: 0.00036, honed)
                }
            }
        case .moon:
            let warm = gold(assets)
            for side: Float in [-1, 1] { rib([0.0016, 0], [0.0098, side * w * 0.90], bow: [-0.0026, side * 0.0018], width: 0.00050, warm) }
            let pearl = turned([[0.0024, 0], [0.0025, 0.0006], [0.0018, 0.0014], [0, 0.0018]], warm)
            pearl.position = [0.0086, top, 0]
            blade.addChild(pearl)
        case .bat:
            for side: Float in [-1, 1] {
                for (x, z) in [(Float(0.0030), Float(0.90)), (0.0105, 0.63), (0.0160, 0.34)] {
                    rib([0.0235, side * 0.0010], [x, side * w * z], bow: [-0.0016, side * -0.0010], width: 0.00052, honed)
                }
                let eye = turned([[0.0010, 0], [0.0010, 0.0004], [0, 0.0009]], gold(assets), segments: 20)
                eye.position = [0.0052, top, side * 0.0030]
                blade.addChild(eye)
            }
        default: break
        }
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

    /// 箸瓶：小玉壶春的样子，瓶口刚好插得下几样工具。底面在原点。
    static func vase(_ style: CenserStyle, assets: SceneAssets) -> Entity {
        turned([
            [0, 0.0010], [0.0120, 0.0004], [0.0142, 0.0008], [0.0146, 0.0030], [0.0140, 0.0058], [0.0172, 0.0120], [0.0216, 0.0220],
            [0.0222, 0.0320], [0.0190, 0.0440], [0.0140, 0.0540], [0.0118, 0.0620], [0.0126, 0.0690], [0.0156, 0.0735],
            [0.0160, 0.0748], [0.0146, 0.0750], [0.0112, 0.0700], [0.0098, 0.0620], [0.0100, 0.0400],
        ], ware(style, assets), segments: 96)
    }

    static let boxMouth: Float = 0.0170

    /// 香盒：扁圆小盒。盒身底面在原点；盖子单独一件，扣上时放在 `boxMouth` 高处。
    static func box(_ style: CenserStyle, assets: SceneAssets) -> (body: Entity, lid: Entity) {
        let material = ware(style, assets)
        let body = turned([
            [0, 0.0006], [0.0170, 0.0004], [0.0190, 0.0010], [0.0196, 0.0030], [0.0250, 0.0075], [0.0282, 0.0140], [0.0284, 0.0168],
            [0.0276, 0.0174], [0.0264, 0.0168], [0.0258, 0.0120], [0.0240, 0.0080],
        ], material, segments: 96)
        let lid = turned([
            [0.0262, 0.0006], [0.0284, 0.0002], [0.0286, 0.0024], [0.0268, 0.0068], [0.0210, 0.0104], [0.0120, 0.0122], [0.0046, 0.0128],
            [0.0034, 0.0140], [0.0044, 0.0162], [0.0036, 0.0184], [0, 0.0190],
        ], material, segments: 96)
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
