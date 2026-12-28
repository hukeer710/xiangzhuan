import IncenseGeometry
import RealityKit
import UIKit

/// 七只香炉，照着存世的名器和常见的篆香炉画的。
///
/// 共同的约定：绕 y 轴居中，香灰表面 y = 0，灰面处内壁半径约 0.099 米，炉底落在转盘面 `Studio.plateY`。
/// 炉沿比灰面高出一截，灰是盛在炉里的，不和口沿平齐。
@MainActor
enum CenserModels {
    private static let segments = 192

    static func make(_ style: CenserStyle, assets: SceneAssets) -> Entity {
        let censer = Entity()
        switch style {
        case .bo: bo(censer, assets)
        case .qiaoer: qiaoer(censer, assets)
        case .li: li(censer, assets)
        case .ru: ru(censer, assets)
        case .youer: youer(censer, assets)
        case .gilt: gilt(censer, assets)
        case .jun: jun(censer, assets)
        }
        return censer
    }

    // MARK: 材质

    /// 宣铜的皮色：同一张贴图，染成不同的深浅。
    static func bronze(_ assets: SceneAssets, _ r: CGFloat, _ g: CGFloat, _ b: CGFloat, tile: SIMD2<Float> = [2, 1]) -> PhysicallyBasedMaterial {
        var m = assets.surface("bronze", tint: UIColor(red: r, green: g, blue: b, alpha: 1), metallic: 1, roughness: 0.92, tile: tile)
        m.clearcoat = 0.25
        m.clearcoatRoughness = 0.28
        return m
    }

    /// 摩挲久了的铜：颜色匀，光泽是软的。
    static func satin(_ assets: SceneAssets, _ tint: UIColor, tile: SIMD2<Float> = [5, 1.2]) -> PhysicallyBasedMaterial {
        var m = assets.surface("brass", tint: tint, metallic: 1, roughness: 1.25, tile: tile)
        m.clearcoat = 0.3
        m.clearcoatRoughness = 0.22
        return m
    }

    /// 釉：玻璃质的一层，底下的颜色是贴图或纯色。
    static func glazed(_ m: PhysicallyBasedMaterial, gloss: Float = 0.08) -> PhysicallyBasedMaterial {
        var m = m
        m.roughness = 0.36
        m.clearcoat = 1.0
        m.clearcoatRoughness = .init(floatLiteral: gloss)
        return m
    }

    /// 一套器物的皮：每件按自己的形状做旧，瓶、盒、炉颜色一致。
    ///
    /// 对着馆藏调的：红褐皮的铜炉只有口沿和耳边露金（大都会 39643），粉青釉棱上发白、凹处发深（大都会 51046），
    /// 天青釉深浅不匀、口沿透出胎色（克利夫兰 1957.40）。
    private struct Skin {
        var finish: Weathering.Finish
        /// 多尖才算棱，米。
        var reach: Float = 0.003
        var metallic: Float = 1
        /// `gloss` 是清漆层的粗糙度，不能低于 0.18：再光滑，火点小灯的高光会尖到算出坏值，
        /// 炉口内壁上就有几个闪动的黑点。
        var coat: Float = 0.45, gloss: Float = 0.24
        var tile: String?
    }

    private static func skin(_ style: CenserStyle) -> Skin {
        func l(_ r: Float, _ g: Float, _ b: Float) -> SIMD3<Float> { SIMD3(pow(r, 2.2), pow(g, 2.2), pow(b, 2.2)) }
        return switch style {
        case .bo: Skin(finish: .bronze(skin: l(0.66, 0.51, 0.33), deep: l(0.44, 0.32, 0.21), bare: l(0.90, 0.75, 0.50), polish: 0.55))
        case .qiaoer: Skin(finish: .bronze(skin: l(0.46, 0.32, 0.23), deep: l(0.26, 0.18, 0.14), bare: l(0.84, 0.66, 0.42), polish: 0.12))
        case .youer: Skin(finish: .bronze(skin: l(0.56, 0.27, 0.17), deep: l(0.36, 0.16, 0.11), bare: l(0.86, 0.67, 0.40), polish: 0.12), coat: 0.7, gloss: 0.18)
        case .gilt: Skin(finish: .bronze(skin: l(0.93, 0.76, 0.46), deep: l(0.74, 0.54, 0.30), bare: l(1.0, 0.86, 0.58), polish: 0.85), coat: 0.3, gloss: 0.18)
        case .li: Skin(finish: .glaze(body: l(0.58, 0.705, 0.61), thin: l(0.86, 0.87, 0.77), pooled: l(0.36, 0.53, 0.43)), metallic: 0, coat: 1, gloss: 0.18)
        case .ru: Skin(finish: .glaze(body: l(0.575, 0.705, 0.715), thin: l(0.80, 0.77, 0.71), pooled: l(0.44, 0.565, 0.58)), reach: 0.0014, metallic: 0, coat: 1, gloss: 0.18, tile: "ru_color")
        // 月白：乳浊的白，积厚的地方透出天蓝。
        case .jun: Skin(finish: .glaze(body: l(0.76, 0.83, 0.87), thin: l(0.90, 0.88, 0.82), pooled: l(0.62, 0.74, 0.82)), reach: 0.0022, metallic: 0, coat: 1, gloss: 0.20, tile: "jun_color")
        }
    }

    /// 车出来的一件，按形状做旧。
    static func turned(
        _ name: String, _ profile: [SIMD2<Float>], _ style: CenserStyle, _ assets: SceneAssets,
        joints: [Weathering.Joint] = [], buriedEnd: Float = 0, segments: Int = segments, lobes: ((Float, Float) -> Float)? = nil
    ) -> ModelEntity {
        let line = SurfaceMesh.smoothProfile(profile, subdivisions: 7)
        guard let mesh = SurfaceMesh.lathe(profile: line, segments: segments, lobes: lobes).resource(name: name) else { return ModelEntity() }
        let around = 2 * Float.pi * (line.map(\.x).max() ?? 0.1), length = zip(line, line.dropFirst()).reduce(0) { $0 + simd_distance($1.0, $1.1) }
        // 大件每毫米三个像素，小件按大小减。
        let size = SIMD2(around > 0.4 ? 2048 : 512, length > 0.12 ? 768 : 256)
        return ModelEntity(mesh: mesh, materials: [material(name, style, assets, size: size, repeats: [max((around / 0.13).rounded(), 1), length / 0.13]) { reach in
            var wear = ShapeWear(profile: line, reach: reach)
            if buriedEnd > 0 { wear.bury(end: true, reach: buriedEnd) }
            return (wear, joints)
        }])
    }

    private static func material(
        _ name: String, _ style: CenserStyle, _ assets: SceneAssets, size: SIMD2<Int>, repeats: SIMD2<Float>, tile: String? = nil,
        shape: (_ reach: Float) -> (ShapeWear, [Weathering.Joint])
    ) -> PhysicallyBasedMaterial {
        // 试验时用烘好的皮，不用现算。
        if let baked = assets.trial?[style]?.skins[name] { return baked }
        let skin = skin(style)
        var m = assets.aged("\(style.rawValue).\(name)", {
            let (wear, joints) = shape(skin.reach)
            return Weathering(skin.finish, wear: wear, joints: joints)
        }(), size: size, tile: tile ?? skin.tile, repeats: repeats)
        m.metallic = .init(floatLiteral: skin.metallic)
        m.clearcoat = .init(floatLiteral: skin.coat)
        m.clearcoatRoughness = .init(floatLiteral: skin.gloss)
        return m
    }

    /// 灰押盘面这类小件：边上磨亮，座子根上积垢。
    enum SmallMetal: String { case brass, silver, copper }
    static func worn(_ name: String, _ metal: SmallMetal, _ line: [SIMD2<Float>], _ assets: SceneAssets) -> PhysicallyBasedMaterial {
        func l(_ r: Float, _ g: Float, _ b: Float) -> SIMD3<Float> { SIMD3(pow(r, 2.2), pow(g, 2.2), pow(b, 2.2)) }
        let finish: Weathering.Finish = switch metal {
        case .brass: .bronze(skin: l(0.78, 0.62, 0.39), deep: l(0.52, 0.38, 0.23), bare: l(0.94, 0.80, 0.55), polish: 0.42)
        case .silver: .bronze(skin: l(0.74, 0.72, 0.68), deep: l(0.46, 0.43, 0.40), bare: l(0.92, 0.90, 0.86), polish: 0.42)
        case .copper: .bronze(skin: l(0.66, 0.36, 0.26), deep: l(0.40, 0.20, 0.15), bare: l(0.90, 0.58, 0.44), polish: 0.36)
        }
        var m = assets.aged("\(metal.rawValue).\(name)", Weathering(finish, wear: ShapeWear(profile: line, reach: 0.0012), isFlat: true), size: [512, 512])
        m.metallic = .init(floatLiteral: 1)
        return m
    }

    /// 第 `i` 只足的方向。一只足正对着人。
    private static func legAngle(_ i: Int) -> Float { Float(i) / 3 * 2 * .pi + .pi / 2 }

    static let fenqing = UIColor(red: 0.60, green: 0.735, blue: 0.655, alpha: 1)

    // MARK: 七只炉

    /// 素铜钵炉：圆腹敛口，光素无纹，只在口下压一道弦线。
    private static func bo(_ censer: Entity, _ assets: SceneAssets) {
        censer.addChild(turned("body", [
            [0.0620, -0.0812], [0.0660, -0.0819], [0.0680, -0.0800], [0.0676, -0.0765], [0.0700, -0.0740], [0.0860, -0.0660],
            [0.1050, -0.0500], [0.1160, -0.0310], [0.1185, -0.0150], [0.1160, -0.0010], [0.1112, 0.0080],
            [0.1100, 0.0098], [0.1106, 0.0112], [0.1106, 0.0136], [0.1092, 0.0162], [0.1062, 0.0174], [0.1030, 0.0164],
            [0.1008, 0.0130], [0.0996, 0.0070], [0.0990, 0.0], [0.0990, -0.0140],
        ], .bo, assets))
    }

    /// 桥耳宣炉：侈口束颈，腹往下坠，三只乳足；两耳像小桥，从口沿上拱起来。
    private static func qiaoer(_ censer: Entity, _ assets: SceneAssets) {
        let feet = (0..<3).map { Weathering.Joint(angle: legAngle($0), point: [0.082, -0.0570], size: 0.0200) }
        let ears = [0.262, -0.262].flatMap { off in [Float(0), .pi].map { Weathering.Joint(angle: $0 + off + ($0 + off < 0 ? 2 * .pi : 0), point: [0.1120, 0.0184], size: 0.0072) } }
        censer.addChild(turned("body", [
            [0, -0.0600], [0.0620, -0.0598], [0.0890, -0.0555], [0.1080, -0.0450], [0.1175, -0.0310], [0.1165, -0.0160], [0.1085, -0.0040], [0.1040, 0.0030],
            [0.1034, 0.0066], [0.1060, 0.0104], [0.1120, 0.0136], [0.1158, 0.0150], [0.1166, 0.0170], [0.1146, 0.0186],
            [0.1090, 0.0182], [0.1034, 0.0150], [0.1004, 0.0090], [0.0991, 0.0010], [0.0990, -0.0140],
        ], .qiaoer, assets, joints: feet + ears))
        for i in 0..<3 {
            leg(censer, [[0, -0.0270], [0.0062, -0.0269], [0.0096, -0.0250], [0.0118, -0.0180], [0.0165, -0.0080], [0.0245, 0.0020], [0.0275, 0.0090]],
                at: 0.082, index: i, height: 0.0270, .qiaoer, assets)
        }
        for sign: Float in [-1, 1] {
            // 桥耳：两头粗、中间平的一道拱，坐在口沿上，微微外撇。
            let (sign, turn) = pair(sign, .qiaoer, assets)
            let arch = (0...40).map { i -> SIMD3<Float> in
                let a = Float(i) / 40 * .pi
                let up = pow(sin(a), 0.42) * 0.0300
                return [sign * (0.1090 + up * 0.20), 0.0140 + up, cos(a) * 0.0290 * (1 - 0.12 * sin(a))]
            }
            tube(censer, "ear", arch, side: [1, 0, 0], .qiaoer, assets, rubbed: 0.45, buried: 0.012, turn: turn) { t in
                let thick = 1 - 0.22 * sin(t * .pi)
                return [0.0068 * thick, 0.0066 * thick]
            }
        }
    }

    /// 鬲式炉：宽而平的口沿，直颈，扁圆腹；三足从腹里鼓出来，正中各起一道白筋，直通到足尖。
    private static func li(_ censer: Entity, _ assets: SceneAssets) {
        /// 越往下，三只足的位置越往外鼓，足和足之间越往里收。
        func pouch(_ angle: Float, _ height: Float) -> Float {
            let t = min(max((-0.026 - height) / 0.034, 0), 1), s = t * t * (3 - 2 * t)
            return 1 + s * (0.10 * cos(3 * (angle - .pi / 2)) - 0.05)
        }
        censer.addChild(turned("body", [
            [0, -0.0585], [0.0400, -0.0585], [0.0700, -0.0580], [0.0905, -0.0530], [0.1060, -0.0430], [0.1155, -0.0300], [0.1165, -0.0190],
            [0.1115, -0.0095], [0.1058, -0.0052], [0.1045, -0.0010], [0.1044, 0.0090], [0.1056, 0.0126],
            [0.1100, 0.0144], [0.1190, 0.0160], [0.1232, 0.0172], [0.1246, 0.0182], [0.1240, 0.0194], [0.1222, 0.0198],
            [0.1120, 0.0190], [0.1040, 0.0180], [0.1004, 0.0150], [0.0992, 0.0080], [0.0990, -0.0140],
        ], .li, assets, joints: (0..<3).map { .init(angle: legAngle($0), point: [0.0800, -0.0560], size: 0.0190) }, lobes: pouch))
        for i in 0..<3 {
            leg(censer, [
                [0.0030, -0.0288], [0.0072, -0.0286], [0.0090, -0.0262], [0.0104, -0.0200], [0.0145, -0.0090], [0.0220, 0.0030], [0.0300, 0.0150], [0.0330, 0.0230],
            ], at: 0.0745, index: i, height: 0.0288, .li, assets)
            // 试验时筋是釉面自己鼓起来的，画在炉腹和足的贴图里。
            if assets.trial?[.li] != nil { continue }
            let a = legAngle(i), out = SIMD3<Float>(cos(a), 0, sin(a))
            // 出筋：从肩一直走到足尖。
            let rib: [SIMD2<Float>] = SurfaceMesh.smoothProfile([
                [0.1090, -0.0070], [0.1160, -0.0150], [0.1185, -0.0250], [0.1155, -0.0380], [0.1060, -0.0500], [0.0935, -0.0590], [0.0856, -0.0690], [0.0826, -0.0780],
            ], subdivisions: 8)
            tube(censer, "rib", rib.map { out * $0.x + [0, $0.y, 0] }, side: [-sin(a), 0, cos(a)], .li, assets, rubbed: 0.72, buried: 0) { t in
                // 两头收尖，融进釉里。
                let fade = min(min(t, 1 - t) / 0.12, 1)
                return SIMD2(0.0011 + 0.0005 * sin(t * .pi), 0.0014) * (0.25 + 0.75 * fade)
            }
        }
    }

    /// 弦纹三足樽：直筒，口沿两道、腹中三道、近底两道弦纹，三只小兽足。天青釉，有细开片。
    private static func ru(_ censer: Entity, _ assets: SceneAssets) {
        let wall: Float = 0.1090
        var line: [SIMD2<Float>] = [[0, -0.0660], [0.0900, -0.0660], [0.1020, -0.0650], [0.1078, -0.0615], [wall, -0.0580]]
        // 弦纹是胎上起的棱，釉从棱上淌下去，露出一线胎色。
        for y: Float in [-0.0555, -0.0510, -0.0280, -0.0235, -0.0190, 0.0050, 0.0095] {
            line += [[wall, y - 0.0019], [wall + 0.0008, y - 0.0009], [wall + 0.0014, y], [wall + 0.0008, y + 0.0009], [wall, y + 0.0019]]
        }
        line += [
            [wall, 0.0126], [0.1106, 0.0142], [0.1112, 0.0162], [0.1100, 0.0182], [0.1064, 0.0190], [0.1024, 0.0178], [0.1002, 0.0140], [0.0992, 0.0070], [0.0990, -0.0140],
        ]
        censer.addChild(turned("body", line, .ru, assets, joints: (0..<3).map { .init(angle: legAngle($0), point: [0.0980, -0.0655], size: 0.0110) }))
        for i in 0..<3 {
            // 兽足：肩头鼓、脚踝细，蹄子往外踩。
            let a = legAngle(i), out = SIMD3<Float>(cos(a), 0, sin(a))
            let line = SurfaceMesh.smoothProfile([[0.0930, -0.0560], [0.1005, -0.0630], [0.1000, -0.0700], [0.0985, -0.0755], [0.1010, -0.0800]], subdivisions: 8)
            tube(censer, "foot", line.map { out * $0.x + [0, $0.y, 0] }, side: [-sin(a), 0, cos(a)], .ru, assets, rubbed: 0, buried: 0.010) { t in
                let w: Float = 0.0120 - 0.0062 * sin(min(t / 0.78, 1) * .pi * 0.5) + 0.0034 * max(t - 0.78, 0) / 0.22
                return [w, w * 0.85]
            }
        }
    }

    /// 蚰耳宣炉：小口鼓腹，双耳像蚰蜒一样弯着贴在颈腹之间，底下配一只原座。
    private static func youer(_ censer: Entity, _ assets: SceneAssets) {
        // 炉座：束腰，上下两道边。
        censer.addChild(turned("seat", [
            [0.0800, -0.0806], [0.0935, -0.0819], [0.0965, -0.0806], [0.0962, -0.0780], [0.0925, -0.0765], [0.0895, -0.0740], [0.0900, -0.0712],
            [0.0940, -0.0694], [0.0950, -0.0676], [0.0930, -0.0664], [0.0800, -0.0662],
        ], assets.trial?[.youer] == nil ? .qiaoer : .youer, assets, buriedEnd: 0.016))
        censer.addChild(turned("body", [
            [0.0740, -0.0668], [0.0775, -0.0662], [0.0780, -0.0630], [0.0800, -0.0600], [0.0940, -0.0520], [0.1070, -0.0380], [0.1120, -0.0220],
            [0.1100, -0.0080], [0.1045, 0.0010], [0.1026, 0.0060],
            [0.1030, 0.0100], [0.1062, 0.0136], [0.1094, 0.0156], [0.1098, 0.0174], [0.1078, 0.0186], [0.1036, 0.0176], [0.1006, 0.0134], [0.0992, 0.0060], [0.0990, -0.0140],
        ], .youer, assets, joints: [Float(0), .pi].flatMap { [.init(angle: $0, point: [0.1030, 0.0040], size: 0.0085), .init(angle: $0, point: [0.1110, -0.0240], size: 0.0075)] }))
        for sign: Float in [-1, 1] {
            // 从颈上探出去，绕一个扁圆，尾巴收回腹上，末端再往外一翘。
            let (sign, turn) = pair(sign, .youer, assets)
            let line = curve([[0.1046, 0.0044], [0.1140, 0.0096], [0.1245, 0.0060], [0.1275, -0.0060], [0.1235, -0.0180], [0.1135, -0.0245], [0.1100, -0.0240]], sign)
            tube(censer, "ear", line, side: [0, 0, 1], .youer, assets, rubbed: 0.5, buried: 0.009, turn: turn) { t in
                let w = 0.0056 - 0.0018 * sin(t * .pi)
                return [w * 1.25, w * 0.8]
            }
        }
    }

    /// 鎏金缠枝炉：束颈鼓腹，通体錾缠枝宝相花；双耳从颈侧升起，往外一撇，叫朝冠耳。
    private static func gilt(_ censer: Entity, _ assets: SceneAssets) {
        // 花纹集中在看得见的上腹，底下露出的半截正好成了另一圈边饰。
        var body = assets.surface("gilt", metallic: 1)
        body.textureCoordinateTransform = .init(offset: [0, -0.4], scale: [7, 1.4])
        if let baked = assets.trial?[.gilt]?.skins["body"] { body = baked }

        censer.addChild(turned("base", [[0, -0.0630], [0.0560, -0.0628]], .gilt, assets))
        add(censer, [[0.0560, -0.0628], [0.0800, -0.0575], [0.0990, -0.0440], [0.1110, -0.0290], [0.1130, -0.0150], [0.1075, -0.0030]], body)
        censer.addChild(turned("neck", [
            [0.1075, -0.0030], [0.1048, 0.0010], [0.1040, 0.0040], [0.1040, 0.0100], [0.1062, 0.0134], [0.1120, 0.0152], [0.1150, 0.0164], [0.1152, 0.0184],
            [0.1130, 0.0196], [0.1060, 0.0190], [0.1012, 0.0150], [0.0993, 0.0070], [0.0990, -0.0140],
        ], .gilt, assets, joints: [.init(angle: 0, point: [0.1042, 0.0010], size: 0.0150), .init(angle: .pi, point: [0.1042, 0.0010], size: 0.0150)]))
        for i in 0..<3 {
            leg(censer, [[0, -0.0235], [0.0085, -0.0234], [0.0115, -0.0215], [0.0108, -0.0180], [0.0088, -0.0130], [0.0120, -0.0050], [0.0210, 0.0040], [0.0250, 0.0110]],
                at: 0.076, index: i, height: 0.0235, .gilt, assets)
        }
        for sign: Float in [-1, 1] {
            let (sign, turn) = pair(sign, .gilt, assets)
            let line = curve([[0.1010, -0.0040], [0.1160, -0.0010], [0.1225, 0.0090], [0.1215, 0.0260], [0.1230, 0.0430], [0.1320, 0.0520]], sign)
            tube(censer, "ear", line, side: [0, 0, 1], .gilt, assets, rubbed: 0.3, buried: 0.014, turn: turn) { t in [0.0150 - 0.0045 * sin(t * .pi), 0.0042 - 0.0008 * t] }
        }
    }

    /// 月白葵瓣炉：十二瓣，瓣和瓣之间一道浅沟，从口沿直收到底；口微微外撇，立在一圈矮足上。
    private static func jun(_ censer: Entity, _ assets: SceneAssets) {
        let profile = SurfaceMesh.smoothProfile([
            [0.0560, -0.0790], [0.0625, -0.0819], [0.0662, -0.0808], [0.0655, -0.0755], [0.0668, -0.0712], [0.0780, -0.0668], [0.0950, -0.0560],
            [0.1075, -0.0400], [0.1138, -0.0220], [0.1152, -0.0060], [0.1150, 0.0060], [0.1168, 0.0130], [0.1198, 0.0176], [0.1204, 0.0192], [0.1188, 0.0201],
            [0.1130, 0.0184], [0.1062, 0.0140], [0.1012, 0.0080], [0.0992, 0.0010], [0.0990, -0.0140],
        ], subdivisions: 7)
        let segments = 384, lip = 14 * 7
        var mesh = SurfaceMesh.lathe(profile: profile, segments: segments)
        for i in mesh.positions.indices {
            let p = mesh.positions[i], out = simd_length(SIMD2(p.x, p.z)), a = atan2(p.z, p.x)
            // 圈足和盛灰的内壁是正圆的，越往外、越靠口沿，瓣越分明。
            func ramp(_ lo: Float, _ hi: Float, _ x: Float) -> Float { let t = min(max((x - lo) / (hi - lo), 0), 1); return t * t * (3 - 2 * t) }
            let depth = ramp(0.070, 0.100, out) * (i / (segments + 1) > lip ? ramp(0.1040, 0.1180, out) : 1)
            let petal = pow(abs(cos(6 * a)), 0.45) - 0.80
            let k = 1 + 0.040 * depth * petal
            // 口沿跟着瓣一起一伏。
            mesh.positions[i] = [p.x * k, p.y + 0.0016 * depth * petal * ramp(0.008, 0.019, p.y), p.z * k]
        }
        mesh.relight()
        guard let resource = mesh.resource(name: "body") else { return }
        let length = zip(profile, profile.dropFirst()).reduce(0) { $0 + simd_distance($1.0, $1.1) }
        censer.addChild(ModelEntity(mesh: resource, materials: [material("body", .jun, assets, size: [2048, 768], repeats: [6, length / 0.13], tile: "jun_petal") { reach in
            (ShapeWear(profile: profile, reach: reach), [])
        }]))
    }

    // MARK: 零件

    /// 炉口内沿的剖面，浮灰落在上面。0 = 灰面处，1 = 沿顶；返回（半径, 高度）。
    static func lip(_ style: CenserStyle) -> (Float, Float) -> SIMD2<Float> {
        let line: [SIMD2<Float>] = switch style {
        case .bo: [[0.0992, 0.0040], [0.0998, 0.0090], [0.1012, 0.0140], [0.1062, 0.0174]]
        case .qiaoer: [[0.0993, 0.0040], [0.1006, 0.0100], [0.1036, 0.0154], [0.1100, 0.0186]]
        case .li: [[0.0991, 0.0040], [0.0994, 0.0100], [0.1006, 0.0156], [0.1130, 0.0192]]
        case .ru: [[0.0991, 0.0040], [0.0996, 0.0100], [0.1010, 0.0158], [0.1060, 0.0190]]
        case .youer: [[0.0991, 0.0040], [0.0998, 0.0100], [0.1012, 0.0146], [0.1068, 0.0186]]
        case .gilt: [[0.0992, 0.0040], [0.1000, 0.0110], [0.1022, 0.0164], [0.1110, 0.0196]]
        case .jun: [[0.0996, 0.0040], [0.1012, 0.0080], [0.1062, 0.0140], [0.1120, 0.0180]]
        }
        return { along, _ in
            let k = min(max(along, 0), 0.999) * Float(line.count - 1), i = Int(k)
            return simd_mix(line[i], line[i + 1], SIMD2(repeating: k - Float(i)))
        }
    }

    /// 试验时两只耳共用一张贴图：左边那只照右边的做，再转半圈过去。
    private static func pair(_ sign: Float, _ style: CenserStyle, _ assets: SceneAssets) -> (sign: Float, turn: simd_quatf) {
        let still = simd_quatf(angle: 0, axis: [0, 1, 0])
        guard assets.trial?[style] != nil else { return (sign, still) }
        return (1, sign > 0 ? still : simd_quatf(angle: .pi, axis: [0, 1, 0]))
    }

    /// 侧面看的耳朵曲线（离中心的距离, 高度），`sign` 决定在左还是在右。
    private static func curve(_ points: [SIMD2<Float>], _ sign: Float) -> [SIMD3<Float>] {
        SurfaceMesh.smoothProfile(points, subdivisions: 9).map { [sign * $0.x, $0.y, 0] }
    }

    private static func leg(_ parent: Entity, _ profile: [SIMD2<Float>], at radius: Float, index: Int, height: Float, _ style: CenserStyle, _ assets: SceneAssets) {
        // 上头一截埋在炉腹里。
        let leg = turned("leg", profile, style, assets, buriedEnd: 0.024, segments: 64)
        let a = legAngle(index)
        leg.position = [cos(a) * radius, Studio.plateY + height, sin(a) * radius]
        // 三只足共用一张贴图，各自转到同一面朝外。足是车出来的，转了形状不变。
        if assets.trial?[style] != nil { leg.orientation = simd_quatf(angle: .pi / 2 - a, axis: [0, 1, 0]) }
        parent.addChild(leg)
    }

    /// 弯出来的一根：耳、足、筋。
    /// - Parameters:
    ///   - rubbed: 整根有多常摸到。
    ///   - buried: 两头埋在炉身里的那一截，附近会积垢。
    private static func tube(
        _ parent: Entity, _ name: String, _ line: [SIMD3<Float>], side: SIMD3<Float>, _ style: CenserStyle, _ assets: SceneAssets,
        rubbed: Float, buried: Float, turn: simd_quatf = simd_quatf(angle: 0, axis: [0, 1, 0]), radii: (Float) -> SIMD2<Float>
    ) {
        var surface = SurfaceMesh.tube(along: line, side: side, segments: 36, radii: radii)
        // 贴图单独算，正好铺满整根。
        let top = max(surface.uvs.map(\.y).max() ?? 1, 1e-6)
        surface.uvs = surface.uvs.map { [$0.x, $0.y / top] }
        guard let mesh = surface.resource(name: name) else { return }
        let length = zip(line, line.dropFirst()).reduce(0) { $0 + simd_distance($1.0, $1.1) }, girth = radii(0.5).max()
        let model = ModelEntity(mesh: mesh, materials: [material(name, style, assets, size: [256, 512], repeats: [1, length / 0.13]) { reach in
            var wear = ShapeWear(profile: [[girth, 0], [girth, length]], reach: reach)
            wear.raise(to: rubbed)
            if buried > 0 { wear.bury(start: true, end: true, reach: buried) }
            return (wear, [])
        }])
        model.orientation = turn
        parent.addChild(model)
    }

    private static func add(_ parent: Entity, _ profile: [SIMD2<Float>], _ material: PhysicallyBasedMaterial, lobes: ((Float, Float) -> Float)? = nil) {
        parent.addChild(lathe(profile, material, segments: segments, lobes: lobes))
    }

    private static func lathe(_ profile: [SIMD2<Float>], _ material: PhysicallyBasedMaterial, segments: Int, lobes: ((Float, Float) -> Float)? = nil) -> ModelEntity {
        let surface = SurfaceMesh.lathe(profile: SurfaceMesh.smoothProfile(profile, subdivisions: 7), segments: segments, lobes: lobes)
        guard let mesh = surface.resource(name: "censer") else { return ModelEntity() }
        return ModelEntity(mesh: mesh, materials: [material])
    }
}

/// 炉子底下的转盘：一片能转的盘面，架在不动的盘座上。
@MainActor
enum TurntableModel {
    static let radius: Float = 0.122

    /// 返回（转的盘面, 不动的盘座）。
    static func make(_ style: TurntableStyle, assets: SceneAssets) -> (plate: Entity, base: Entity) {
        if let kit = assets.trial?.kit, let plate = kit.make("turntable_\(style.rawValue)", "plate"), let base = kit.make("turntable_\(style.rawValue)", "base") {
            if style == .lotus { rain(on: plate, assets) }
            return (plate, base)
        }
        let top = Studio.plateY, desk = Studio.deskY, r = radius
        let plate = Entity(), base = Entity()
        func add(_ parent: Entity, _ profile: [SIMD2<Float>], _ m: PhysicallyBasedMaterial, lobes: ((Float, Float) -> Float)? = nil) {
            let s = SurfaceMesh.lathe(profile: SurfaceMesh.smoothProfile(profile, subdivisions: 5), segments: 192, lobes: lobes)
            if let mesh = s.resource(name: "turntable") { parent.addChild(ModelEntity(mesh: mesh, materials: [m])) }
        }
        /// 盘面嵌十二颗星，盘子转没转一看便知，手上的震动也一颗一格。
        func stars(_ m: PhysicallyBasedMaterial, at out: Float = radius - 0.0125) {
            for k in 0..<12 {
                let a = Float(k) / 12 * 2 * .pi, big = k % 3 == 0
                let star = SurfaceMesh.lathe(profile: [[big ? 0.0017 : 0.0010, 0], [big ? 0.0013 : 0.0007, 0.0004], [0, 0.0005]], segments: 20)
                guard let mesh = star.resource(name: "star") else { continue }
                let model = ModelEntity(mesh: mesh, materials: [m])
                model.position = [cos(a) * out, top, sin(a) * out]
                plate.addChild(model)
            }
        }
        /// 平的盘面，贴图按俯视铺满整个圆。
        func face(_ radius: Float, _ m: PhysicallyBasedMaterial) {
            guard let mesh = SurfaceMesh.disc(radius: radius, rings: 6, segments: 192, height: { _ in 0 }).resource(name: "face") else { return }
            let model = ModelEntity(mesh: mesh, materials: [m])
            model.position.y = top
            plate.addChild(model)
        }
        switch style {
        case .ebony:
            // 乌木车的，盘边嵌一圈铜线：转起来看得见，手也好拿捏。
            var wood = assets.surface("wood", tint: UIColor(red: 0.42, green: 0.34, blue: 0.30, alpha: 1), roughness: 0.75, tile: [6, 0.35])
            wood.clearcoat = 0.35
            wood.clearcoatRoughness = 0.25
            let brass = assets.surface("brass", tint: UIColor(red: 0.95, green: 0.82, blue: 0.62, alpha: 1), metallic: 1, tile: [6, 0.1])
            add(plate, [[r - 0.012, top - 0.0085], [r - 0.0035, top - 0.0082], [r - 0.0008, top - 0.0066], [r, top - 0.0042], [r - 0.0008, top - 0.0016], [r - 0.0034, top - 0.0002], [r - 0.0062, top]], wood)
            add(plate, [[r - 0.0062, top], [r - 0.0066, top + 0.0003], [r - 0.0078, top + 0.0003], [r - 0.0082, top]], brass)
            add(plate, [[r - 0.0082, top], [0.060, top], [0, top]], wood)
            stars(brass)
            add(base, [[r - 0.022, desk], [r - 0.0165, desk + 0.0004], [r - 0.0150, desk + 0.0022], [r - 0.0165, desk + 0.0042], [r - 0.024, desk + 0.0050], [r - 0.028, desk + 0.0070]], wood)
        case .brass:
            let brass = CenserModels.satin(assets, UIColor(red: 0.94, green: 0.80, blue: 0.58, alpha: 1), tile: [4, 0.6])
            let dark = CenserModels.bronze(assets, 0.62, 0.48, 0.38, tile: [3, 0.3])
            /// 盘边錾成二十四瓣仰莲。
            func petals(_ angle: Float, _ height: Float) -> Float {
                let t = min(max((top - 0.0006 - height) / 0.0030, 0), 1)
                return 1 + 0.030 * t * (pow(abs(cos(12 * angle)), 0.5) - 0.6)
            }
            add(plate, [[r - 0.016, top - 0.0100], [r - 0.0060, top - 0.0096], [r - 0.0018, top - 0.0074], [r + 0.0002, top - 0.0046], [r - 0.0002, top - 0.0022], [r - 0.0022, top - 0.0004]], brass, lobes: petals)
            add(plate, [[r - 0.0022, top - 0.0004], [r - 0.0040, top + 0.0002], [r - 0.0058, top - 0.0004], [r - 0.0080, top - 0.0002], [r - 0.0090, top]], brass)
            // 盘面是车光的一整片，刻三组同心弦线。
            var turned = assets.plain(UIColor(red: 0.80, green: 0.62, blue: 0.38, alpha: 1), metallic: 1, roughness: 0.40)
            turned.clearcoat = 0.3
            turned.clearcoatRoughness = 0.25
            var face: [SIMD2<Float>] = [[r - 0.0090, top]]
            for groove: Float in [r - 0.0165, r - 0.0182, r - 0.0320, r - 0.0337, 0.056, 0.0543] {
                face += [[groove + 0.0006, top], [groove, top - 0.0005], [groove - 0.0006, top]]
            }
            let sheet = SurfaceMesh.lathe(profile: face + [[0, top]], segments: 192)
            if let mesh = sheet.resource(name: "turntable") { plate.addChild(ModelEntity(mesh: mesh, materials: [turned])) }
            stars(assets.plain(UIColor(red: 0.86, green: 0.84, blue: 0.80, alpha: 1), metallic: 1, roughness: 0.3))
            add(base, [[r - 0.026, desk], [r - 0.0145, desk + 0.0003], [r - 0.0120, desk + 0.0018], [r - 0.0145, desk + 0.0034], [r - 0.026, desk + 0.0046], [r - 0.030, desk + 0.0070]], dark)
        case .luodian:
            // 黑漆盘：漆面亮得照人，贝片的虹彩就在漆底下。边上一道细金线。
            var lacquer = assets.plain(UIColor(red: 0.050, green: 0.038, blue: 0.036, alpha: 1), roughness: 0.35)
            lacquer.clearcoat = 1.0
            lacquer.clearcoatRoughness = 0.05
            let gold = assets.surface("brass", tint: UIColor(red: 1, green: 0.86, blue: 0.58, alpha: 1), metallic: 1, tile: [6, 0.1])
            add(plate, [[r - 0.012, top - 0.0088], [r - 0.0036, top - 0.0084], [r - 0.0006, top - 0.0066], [r + 0.0002, top - 0.0040], [r - 0.0008, top - 0.0014], [r - 0.0030, top]], lacquer)
            add(plate, [[r - 0.0030, top], [r - 0.0034, top + 0.0003], [r - 0.0044, top + 0.0003], [r - 0.0048, top]], gold)
            var inlay = assets.surface("luodian", roughness: 0.34)
            inlay.clearcoat = 1.0
            inlay.clearcoatRoughness = 0.05
            face(r - 0.0048, inlay)
            add(base, [[r - 0.022, desk], [r - 0.0165, desk + 0.0004], [r - 0.0150, desk + 0.0022], [r - 0.0165, desk + 0.0042], [r - 0.024, desk + 0.0050], [r - 0.028, desk + 0.0070]], lacquer)
        case .marble:
            // 白石盘面，镶在红木框里，框内侧嵌一圈铜线。
            var wood = assets.surface("wood", tint: UIColor(red: 0.66, green: 0.38, blue: 0.31, alpha: 1), roughness: 0.75, tile: [6, 0.35])
            wood.clearcoat = 0.4
            wood.clearcoatRoughness = 0.22
            let brass = assets.surface("brass", metallic: 1, tile: [6, 0.1])
            add(plate, [[r - 0.014, top - 0.0104], [r - 0.0040, top - 0.0100], [r - 0.0006, top - 0.0080], [r + 0.0004, top - 0.0050], [r - 0.0004, top - 0.0018], [r - 0.0026, top + 0.0004], [r - 0.0060, top + 0.0006], [r - 0.0080, top + 0.0002]], wood)
            add(plate, [[r - 0.0080, top + 0.0002], [r - 0.0083, top + 0.0005], [r - 0.0094, top + 0.0005], [r - 0.0098, top]], brass)
            var stone = assets.surface("marble", roughness: 0.42)
            stone.clearcoat = 0.7
            stone.clearcoatRoughness = 0.10
            face(r - 0.0098, stone)
            stars(brass, at: r - 0.0160)
            add(base, [[r - 0.024, desk], [r - 0.0150, desk + 0.0004], [r - 0.0130, desk + 0.0022], [r - 0.0150, desk + 0.0040], [r - 0.024, desk + 0.0050], [r - 0.030, desk + 0.0070]], wood)
        case .enamel:
            // 鎏金的盘胎，边上一圈仰莲，盘面填珐琅。
            let gold = CenserModels.satin(assets, UIColor(red: 0.96, green: 0.84, blue: 0.64, alpha: 1), tile: [4, 0.6])
            /// 三十二瓣，瓣瓣饱满。
            func petals(_ angle: Float, _ height: Float) -> Float {
                let t = min(max((top - 0.0010 - height) / 0.0030, 0), 1)
                return 1 + 0.026 * t * (pow(abs(cos(16 * angle)), 0.45) - 0.6)
            }
            add(plate, [[r - 0.016, top - 0.0110], [r - 0.0060, top - 0.0104], [r - 0.0014, top - 0.0080], [r + 0.0010, top - 0.0048], [r + 0.0004, top - 0.0022], [r - 0.0018, top - 0.0004]], gold, lobes: petals)
            add(plate, [[r - 0.0018, top - 0.0004], [r - 0.0032, top + 0.0004], [r - 0.0048, top + 0.0004], [r - 0.0060, top]], gold)
            var glass = assets.surface("enamel", metallic: 1)
            glass.clearcoat = 0.8
            glass.clearcoatRoughness = 0.10
            face(r - 0.0060, glass)
            add(base, [[r - 0.026, desk], [r - 0.0145, desk + 0.0003], [r - 0.0120, desk + 0.0018], [r - 0.0145, desk + 0.0034], [r - 0.026, desk + 0.0046], [r - 0.030, desk + 0.0070]], CenserModels.bronze(assets, 0.62, 0.48, 0.38, tile: [3, 0.3]))
        case .lotus:
            lotus(plate, base, assets)
        }
        return (plate, base)
    }

    /// 荷叶的起伏：炉足以内是平的，越靠边越大。叶边有深有浅，不是一样的波。
    private static func wave(_ x: Float, _ z: Float) -> (lift: Float, stretch: Float) {
        let far = min(max((simd_length(SIMD2(x, z)) - 0.098) / (radius - 0.098), 0), 1), t = far * far * (3 - 2 * far), a = atan2(z, x)
        let ruffle = 0.55 * sin(7 * a + 0.6) + 0.30 * sin(11 * a + 2.1) + 0.15 * sin(4 * a)
        return (t * (0.0012 + 0.0026 * ruffle), 1 + t * (0.010 * sin(7 * a + 1.9) + 0.006 * sin(11 * a)))
    }

    /// 一张青瓷荷叶：叶边高高低低，叶上留着雨珠。
    private static func lotus(_ plate: Entity, _ base: Entity, _ assets: SceneAssets) {
        let top = Studio.plateY, desk = Studio.deskY, r = radius
        func ruffled(_ mesh: SurfaceMesh, at height: Float) -> SurfaceMesh {
            var mesh = mesh
            for i in mesh.positions.indices {
                let p = mesh.positions[i], w = wave(p.x, p.z)
                mesh.positions[i] = [p.x * w.stretch, p.y + height + w.lift, p.z * w.stretch]
            }
            mesh.relight()
            return mesh
        }
        var glaze = assets.surface("leaf", roughness: 0.36)
        glaze.clearcoat = 1.0
        glaze.clearcoatRoughness = 0.18
        var under = assets.plain(UIColor(red: 0.50, green: 0.67, blue: 0.59, alpha: 1), roughness: 0.36)
        under.clearcoat = 1.0
        under.clearcoatRoughness = 0.18
        if let mesh = ruffled(.disc(radius: r - 0.0008, rings: 60, segments: 240) { _ in 0 }, at: top).resource(name: "leaf") {
            plate.addChild(ModelEntity(mesh: mesh, materials: [glaze]))
        }
        // 叶边圆厚，叶背往里收。
        let edge = SurfaceMesh.smoothProfile([[r - 0.030, -0.0092], [r - 0.016, -0.0072], [r - 0.0060, -0.0046], [r - 0.0010, -0.0024], [r, -0.0012], [r - 0.0003, -0.0003], [r - 0.0008, 0]], subdivisions: 6)
        if let mesh = ruffled(.lathe(profile: edge, segments: 240), at: top).resource(name: "leaf") {
            plate.addChild(ModelEntity(mesh: mesh, materials: [under]))
        }
        rain(on: plate, assets)
        // 盘座：一圈青釉的矮足。
        let foot = SurfaceMesh.lathe(profile: SurfaceMesh.smoothProfile([[r - 0.030, desk], [r - 0.0215, desk + 0.0003], [r - 0.0195, desk + 0.0018], [r - 0.0215, desk + 0.0034], [r - 0.032, desk + 0.0046], [r - 0.036, desk + 0.0070]], subdivisions: 5), segments: 192)
        if let mesh = foot.resource(name: "turntable") { base.addChild(ModelEntity(mesh: mesh, materials: [under])) }
    }

    /// 雨珠：十二颗，一格一颗，转起来看得见；离边有远有近，大小不一。水是透明的，烘不进贴图，一直由这里画。
    private static func rain(on plate: Entity, _ assets: SceneAssets) {
        let top = Studio.plateY, r = radius
        var water = assets.plain(UIColor(red: 0.80, green: 0.92, blue: 0.88, alpha: 1), roughness: 0.06)
        water.blending = .transparent(opacity: 0.26)
        water.clearcoat = 1.0
        water.clearcoatRoughness = 0.03
        var drops = SurfaceMesh()
        for k in 0..<12 {
            let a = Float(k) / 12 * 2 * .pi, size = 0.0022 + 0.0024 * Noise.hash(k, seed: 7), out = r - 0.0070 - 0.0100 * Noise.hash(k, seed: 11)
            let p = SIMD2(cos(a), sin(a)) * out
            var place = matrix_identity_float4x4
            place.columns.3 = [p.x, top + wave(p.x, p.y).lift, p.y, 1]
            drops.append(.lathe(profile: SurfaceMesh.smoothProfile([[size * 0.90, 0], [size, size * 0.26], [size * 0.80, size * 0.66], [size * 0.42, size * 0.88], [0, size * 0.94]], subdivisions: 5), segments: 28), transform: place)
        }
        guard let mesh = drops.resource(name: "drops") else { return }
        let rain = ModelEntity(mesh: mesh, materials: [water])
        rain.name = "drops"
        plate.addChild(rain)
    }
}
