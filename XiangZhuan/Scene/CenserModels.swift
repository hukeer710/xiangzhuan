import IncenseGeometry
import RealityKit
import UIKit

/// 六只香炉，照着存世的名器和常见的篆香炉画的。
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

    static let fenqing = UIColor(red: 0.60, green: 0.735, blue: 0.655, alpha: 1)
    static let tianqing = UIColor(red: 0.575, green: 0.705, blue: 0.715, alpha: 1)

    // MARK: 六只炉

    /// 素铜钵炉：圆腹敛口，光素无纹，只在口下压一道弦线。
    private static func bo(_ censer: Entity, _ assets: SceneAssets) {
        let body = satin(assets, UIColor(red: 0.86, green: 0.74, blue: 0.60, alpha: 1))
        let worn = polishedLip(assets, UIColor(red: 0.96, green: 0.84, blue: 0.66, alpha: 1))
        add(censer, [
            [0.0620, -0.0812], [0.0660, -0.0819], [0.0680, -0.0800], [0.0676, -0.0765], [0.0700, -0.0740], [0.0860, -0.0660],
            [0.1050, -0.0500], [0.1160, -0.0310], [0.1185, -0.0150], [0.1160, -0.0010], [0.1112, 0.0080],
        ], body)
        add(censer, [
            [0.1112, 0.0080], [0.1100, 0.0098], [0.1106, 0.0112], [0.1106, 0.0136], [0.1092, 0.0162], [0.1062, 0.0174], [0.1030, 0.0164],
            [0.1008, 0.0130], [0.0996, 0.0070], [0.0990, 0.0], [0.0990, -0.0140],
        ], worn)
    }

    /// 桥耳宣炉：侈口束颈，腹往下坠，三只乳足；两耳像小桥，从口沿上拱起来。
    private static func qiaoer(_ censer: Entity, _ assets: SceneAssets) {
        let body = bronze(assets, 0.80, 0.62, 0.50)
        let worn = polishedLip(assets, UIColor(red: 0.56, green: 0.45, blue: 0.36, alpha: 1))
        add(censer, [
            [0, -0.0600], [0.0620, -0.0598], [0.0890, -0.0555], [0.1080, -0.0450], [0.1175, -0.0310], [0.1165, -0.0160], [0.1085, -0.0040], [0.1040, 0.0030],
        ], body)
        add(censer, [
            [0.1040, 0.0030], [0.1034, 0.0066], [0.1060, 0.0104], [0.1120, 0.0136], [0.1158, 0.0150], [0.1166, 0.0170], [0.1146, 0.0186],
            [0.1090, 0.0182], [0.1034, 0.0150], [0.1004, 0.0090], [0.0991, 0.0010], [0.0990, -0.0140],
        ], worn)
        for i in 0..<3 {
            leg(censer, [[0, -0.0270], [0.0062, -0.0269], [0.0096, -0.0250], [0.0118, -0.0180], [0.0165, -0.0080], [0.0245, 0.0020], [0.0275, 0.0090]],
                at: 0.082, index: i, height: 0.0270, bronze(assets, 0.80, 0.62, 0.50, tile: [0.5, 0.4]))
        }
        for sign: Float in [-1, 1] {
            // 桥耳：两头粗、中间平的一道拱，坐在口沿上，微微外撇。
            let arch = (0...40).map { i -> SIMD3<Float> in
                let a = Float(i) / 40 * .pi
                let up = pow(sin(a), 0.42) * 0.0300
                return [sign * (0.1090 + up * 0.20), 0.0140 + up, cos(a) * 0.0290 * (1 - 0.12 * sin(a))]
            }
            tube(censer, arch, side: [1, 0, 0], worn) { t in
                let thick = 1 - 0.22 * sin(t * .pi)
                return [0.0068 * thick, 0.0066 * thick]
            }
        }
    }

    /// 鬲式炉：宽而平的口沿，直颈，扁圆腹；三足从腹里鼓出来，正中各起一道白筋，直通到足尖。
    private static func li(_ censer: Entity, _ assets: SceneAssets) {
        let glaze = glazed(assets.surface("fenqing", tile: [2, 1]))
        let thin = glazed(assets.plain(UIColor(red: 0.83, green: 0.87, blue: 0.79, alpha: 1), roughness: 0.3))
        /// 越往下，三只足的位置越往外鼓，足和足之间越往里收。
        func pouch(_ angle: Float, _ height: Float) -> Float {
            let t = min(max((-0.026 - height) / 0.034, 0), 1), s = t * t * (3 - 2 * t)
            return 1 + s * (0.10 * cos(3 * (angle - .pi / 2)) - 0.05)
        }
        add(censer, [
            [0, -0.0585], [0.0400, -0.0585], [0.0700, -0.0580], [0.0905, -0.0530], [0.1060, -0.0430], [0.1155, -0.0300], [0.1165, -0.0190],
            [0.1115, -0.0095], [0.1058, -0.0052], [0.1045, -0.0010], [0.1044, 0.0090], [0.1056, 0.0126],
        ], glaze, lobes: pouch)
        add(censer, [[0.1056, 0.0126], [0.1100, 0.0144], [0.1190, 0.0160], [0.1232, 0.0172]], glaze)
        // 口沿的棱上釉最薄，露出一线白。
        add(censer, [[0.1232, 0.0172], [0.1246, 0.0182], [0.1240, 0.0194], [0.1222, 0.0198]], thin)
        add(censer, [[0.1222, 0.0198], [0.1120, 0.0190], [0.1040, 0.0180], [0.1004, 0.0150], [0.0992, 0.0080], [0.0990, -0.0140]], glaze)
        for i in 0..<3 {
            leg(censer, [
                [0.0030, -0.0288], [0.0072, -0.0286], [0.0090, -0.0262], [0.0104, -0.0200], [0.0145, -0.0090], [0.0220, 0.0030], [0.0300, 0.0150], [0.0330, 0.0230],
            ], at: 0.0745, index: i, height: 0.0288, glaze)
            let a = Float(i) / 3 * 2 * .pi + .pi / 2, out = SIMD3<Float>(cos(a), 0, sin(a))
            // 出筋：从肩一直走到足尖。
            let rib: [SIMD2<Float>] = SurfaceMesh.smoothProfile([
                [0.1090, -0.0070], [0.1160, -0.0150], [0.1185, -0.0250], [0.1155, -0.0380], [0.1060, -0.0500], [0.0935, -0.0590], [0.0856, -0.0690], [0.0826, -0.0780],
            ], subdivisions: 8)
            tube(censer, rib.map { out * $0.x + [0, $0.y, 0] }, side: [-sin(a), 0, cos(a)], thin) { t in
                // 两头收尖，融进釉里。
                let fade = min(min(t, 1 - t) / 0.12, 1)
                return SIMD2(0.0011 + 0.0005 * sin(t * .pi), 0.0014) * (0.25 + 0.75 * fade)
            }
        }
    }

    /// 弦纹三足樽：直筒，口沿两道、腹中三道、近底两道弦纹，三只小兽足。天青釉，有细开片。
    private static func ru(_ censer: Entity, _ assets: SceneAssets) {
        let glaze = glazed(assets.surface("ru", tile: [3, 1]), gloss: 0.16)
        // 弦纹的棱上釉薄，泛出一点浅粉色的胎。
        let ridge = glazed(assets.plain(UIColor(red: 0.735, green: 0.795, blue: 0.775, alpha: 1), roughness: 0.4), gloss: 0.16)
        let wall: Float = 0.1090
        add(censer, [[0, -0.0660], [0.0900, -0.0660], [0.1020, -0.0650], [0.1078, -0.0615], [wall, -0.0560], [wall, -0.0400]], glaze)
        add(censer, [[wall, -0.0400], [wall, -0.0100], [wall, 0.0120]], glaze)
        add(censer, [
            [wall, 0.0120], [0.1106, 0.0140], [0.1112, 0.0162], [0.1100, 0.0182], [0.1064, 0.0190], [0.1024, 0.0178], [0.1002, 0.0140], [0.0992, 0.0070], [0.0990, -0.0140],
        ], glaze)
        for y: Float in [0.0095, 0.0050, -0.0190, -0.0235, -0.0280, -0.0510, -0.0555] {
            add(censer, [[wall - 0.0004, y - 0.0015], [wall + 0.0010, y - 0.0009], [wall + 0.0015, y], [wall + 0.0010, y + 0.0009], [wall - 0.0004, y + 0.0015]], ridge)
        }
        for i in 0..<3 {
            // 兽足：肩头鼓、脚踝细，蹄子往外踩。
            let a = Float(i) / 3 * 2 * .pi + .pi / 2, out = SIMD3<Float>(cos(a), 0, sin(a))
            let line = SurfaceMesh.smoothProfile([[0.0930, -0.0560], [0.1005, -0.0630], [0.1000, -0.0700], [0.0985, -0.0755], [0.1010, -0.0800]], subdivisions: 8)
            tube(censer, line.map { out * $0.x + [0, $0.y, 0] }, side: [-sin(a), 0, cos(a)], glaze) { t in
                let w: Float = 0.0120 - 0.0062 * sin(min(t / 0.78, 1) * .pi * 0.5) + 0.0034 * max(t - 0.78, 0) / 0.22
                return [w, w * 0.85]
            }
        }
    }

    /// 蚰耳宣炉：小口鼓腹，双耳像蚰蜒一样弯着贴在颈腹之间，底下配一只原座。
    private static func youer(_ censer: Entity, _ assets: SceneAssets) {
        // 枣红皮。
        let body = satin(assets, UIColor(red: 0.62, green: 0.36, blue: 0.27, alpha: 1))
        let worn = polishedLip(assets, UIColor(red: 0.74, green: 0.46, blue: 0.34, alpha: 1))
        let seat = bronze(assets, 0.56, 0.42, 0.33, tile: [3, 0.4])
        // 炉座：束腰，上下两道边。
        add(censer, [
            [0.0800, -0.0806], [0.0935, -0.0819], [0.0965, -0.0806], [0.0962, -0.0780], [0.0925, -0.0765], [0.0895, -0.0740], [0.0900, -0.0712],
            [0.0940, -0.0694], [0.0950, -0.0676], [0.0930, -0.0664], [0.0800, -0.0662],
        ], seat)
        add(censer, [
            [0.0740, -0.0668], [0.0775, -0.0662], [0.0780, -0.0630], [0.0800, -0.0600], [0.0940, -0.0520], [0.1070, -0.0380], [0.1120, -0.0220],
            [0.1100, -0.0080], [0.1045, 0.0010], [0.1026, 0.0060],
        ], body)
        add(censer, [
            [0.1026, 0.0060], [0.1030, 0.0100], [0.1062, 0.0136], [0.1094, 0.0156], [0.1098, 0.0174], [0.1078, 0.0186], [0.1036, 0.0176], [0.1006, 0.0134], [0.0992, 0.0060], [0.0990, -0.0140],
        ], worn)
        for sign: Float in [-1, 1] {
            // 从颈上探出去，绕一个扁圆，尾巴收回腹上，末端再往外一翘。
            let line = curve([[0.1046, 0.0044], [0.1140, 0.0096], [0.1245, 0.0060], [0.1275, -0.0060], [0.1235, -0.0180], [0.1135, -0.0245], [0.1100, -0.0240]], sign)
            tube(censer, line, side: [0, 0, 1], worn) { t in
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
        var polished = assets.surface("brass", tint: UIColor(red: 1, green: 0.90, blue: 0.72, alpha: 1), metallic: 1, roughness: 0.62, tile: [6, 1])
        polished.clearcoat = 0.3
        polished.clearcoatRoughness = 0.12

        add(censer, [[0, -0.0630], [0.0560, -0.0628]], polished)
        add(censer, [[0.0560, -0.0628], [0.0800, -0.0575], [0.0990, -0.0440], [0.1110, -0.0290], [0.1130, -0.0150], [0.1075, -0.0030]], body)
        add(censer, [
            [0.1075, -0.0030], [0.1048, 0.0010], [0.1040, 0.0040], [0.1040, 0.0100], [0.1062, 0.0134], [0.1120, 0.0152], [0.1150, 0.0164], [0.1152, 0.0184],
            [0.1130, 0.0196], [0.1060, 0.0190], [0.1012, 0.0150], [0.0993, 0.0070], [0.0990, -0.0140],
        ], polished)
        for i in 0..<3 {
            leg(censer, [[0, -0.0235], [0.0085, -0.0234], [0.0115, -0.0215], [0.0108, -0.0180], [0.0088, -0.0130], [0.0120, -0.0050], [0.0210, 0.0040], [0.0250, 0.0110]],
                at: 0.076, index: i, height: 0.0235, polished)
        }
        for sign: Float in [-1, 1] {
            let line = curve([[0.1010, -0.0040], [0.1160, -0.0010], [0.1225, 0.0090], [0.1215, 0.0260], [0.1230, 0.0430], [0.1320, 0.0520]], sign)
            tube(censer, line, side: [0, 0, 1], polished) { t in [0.0150 - 0.0045 * sin(t * .pi), 0.0042 - 0.0008 * t] }
        }
    }

    // MARK: 零件

    /// 口沿和耳朵常被摸到，皮色磨薄，亮一些。
    private static func polishedLip(_ assets: SceneAssets, _ tint: UIColor) -> PhysicallyBasedMaterial {
        var m = assets.surface("brass", tint: tint, metallic: 1, roughness: 0.95, tile: [8, 0.5])
        m.clearcoat = 0.2
        return m
    }

    /// 炉口内沿的剖面，浮灰落在上面。0 = 灰面处，1 = 沿顶；返回（半径, 高度）。
    static func lip(_ style: CenserStyle) -> (Float, Float) -> SIMD2<Float> {
        let line: [SIMD2<Float>] = switch style {
        case .bo: [[0.0992, 0.0040], [0.0998, 0.0090], [0.1012, 0.0140], [0.1062, 0.0174]]
        case .qiaoer: [[0.0993, 0.0040], [0.1006, 0.0100], [0.1036, 0.0154], [0.1100, 0.0186]]
        case .li: [[0.0991, 0.0040], [0.0994, 0.0100], [0.1006, 0.0156], [0.1130, 0.0192]]
        case .ru: [[0.0991, 0.0040], [0.0996, 0.0100], [0.1010, 0.0158], [0.1060, 0.0190]]
        case .youer: [[0.0991, 0.0040], [0.0998, 0.0100], [0.1012, 0.0146], [0.1068, 0.0186]]
        case .gilt: [[0.0992, 0.0040], [0.1000, 0.0110], [0.1022, 0.0164], [0.1110, 0.0196]]
        }
        return { along, _ in
            let k = min(max(along, 0), 0.999) * Float(line.count - 1), i = Int(k)
            return simd_mix(line[i], line[i + 1], SIMD2(repeating: k - Float(i)))
        }
    }

    /// 侧面看的耳朵曲线（离中心的距离, 高度），`sign` 决定在左还是在右。
    private static func curve(_ points: [SIMD2<Float>], _ sign: Float) -> [SIMD3<Float>] {
        SurfaceMesh.smoothProfile(points, subdivisions: 9).map { [sign * $0.x, $0.y, 0] }
    }

    private static func leg(_ parent: Entity, _ profile: [SIMD2<Float>], at radius: Float, index: Int, height: Float, _ material: PhysicallyBasedMaterial) {
        let leg = lathe(profile, material, segments: 48)
        // 一只足正对着人。
        let a = Float(index) / 3 * 2 * .pi + .pi / 2
        leg.position = [cos(a) * radius, Studio.plateY + height, sin(a) * radius]
        parent.addChild(leg)
    }

    private static func tube(_ parent: Entity, _ line: [SIMD3<Float>], side: SIMD3<Float>, _ material: PhysicallyBasedMaterial, radii: (Float) -> SIMD2<Float>) {
        guard let mesh = SurfaceMesh.tube(along: line, side: side, segments: 28, radii: radii).resource() else { return }
        parent.addChild(ModelEntity(mesh: mesh, materials: [material]))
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
        }
        return (plate, base)
    }
}
