import FocusEngine
import IncenseGeometry
import RealityKit
import SwiftUI
import UIKit

/// 篆模：一块真正镂空的圆铜板，槽的形状就是香篆。外沿一道立边，当中旋一只提柄。
@MainActor
enum MoldModel {
    /// 板厚。香粉要填到和板面平齐，所以比粉脊略高一点。
    nonisolated static let thickness: Float = 0.0032
    /// 外沿立边的总高。
    nonisolated static let borderHeight: Float = 0.0054

    /// 板和立边的网格。算一块要两三百毫秒，在后台算好留着，首页和收藏柜共用。
    private struct Meshes: @unchecked Sendable {
        var plate, rim: Baked?
    }
    /// 做好的网格，和它的底面在哪儿。
    struct Baked: @unchecked Sendable {
        var mesh: MeshResource
        var bottom: Float
    }
    private static var ready: [SealPattern: Meshes] = [:]
    private static var working: [SealPattern: Task<Meshes, Never>] = [:]

    static func isReady(_ pattern: SealPattern) -> Bool { ready[pattern] != nil }

    /// 在后台把网格算好，之后 `make` 就不会卡住画面。
    static func prepare(_ pattern: SealPattern) async {
        guard ready[pattern] == nil else { return }
        let task = working[pattern] ?? Task.detached(priority: .userInitiated) {
            let (plate, rim) = outlines(pattern)
            async let a = bake(plate, depth: thickness, chamfer: 0.00028, crown: BlenderTrial.isOn ? 0.06 : 0)
            async let b = bake(rim, depth: borderHeight, chamfer: 0.0006)
            return await Meshes(plate: a, rim: b)
        }
        working[pattern] = task
        ready[pattern] = await task.value
        working[pattern] = nil
    }

    /// 圈里这块和两边各两块都先算好，滑过去就能看。
    static func prepare(around id: String?, in items: [CollectionItem]) async {
        guard let i = items.firstIndex(where: { $0.id == id }), items[i].category == .mold else { return }
        for step in [0, 1, -1, 2, -2] where items.indices.contains(i + step) {
            guard !Task.isCancelled else { return }
            await prepare(Appearance.mold(items[i + step]))
        }
    }

    /// 板和立边从上面看的轮廓，毫米。
    nonisolated private static func outlines(_ pattern: SealPattern) -> (plate: Path, rim: Path) {
        // 俯视的 (x, z) → 挤出用的 (x, y)：挤出后绕 x 轴转 -90°，y 朝里。用毫米算，曲线才够细。
        func flat(_ p: SIMD2<Float>) -> CGPoint { CGPoint(x: Double(p.x) * 1000, y: Double(-p.y) * 1000) }
        let line = CGMutablePath()
        line.addLines(between: pattern.path.points.map(flat))
        let slot = line.copy(strokingWithWidth: CGFloat(pattern.slotWidth) * 1000, lineCap: .round, lineJoin: .round, miterLimit: 2)
            .flattened(threshold: 0.03)
        let radius = CGFloat(pattern.diameter) * 500
        // 比立边小一点：一样大的话，侧面两层贴在一起会闪。
        let plate = circle(radius - 0.4).subtracting(slot.normalized(using: .winding), using: .winding)
        // 外沿一道立边，香粉不会洒出去，也好用手拿。
        return (Path(plate), Path(circle(radius).subtracting(circle(radius - 2.2), using: .winding)))
    }

    /// 返回（整块模具, 其中可以旋下来的提柄）。
    static func make(_ pattern: SealPattern, assets: SceneAssets) -> (mold: Entity, grip: Entity) {
        var material = switch pattern.metal {
        // 板面平，太光滑就只照出头顶的暗处；磨毛一点才亮，浅色的香粉落上去才看得清。
        case .brass: assets.surface("brass", metallic: 1, roughness: 1.5, tile: [9, 9])
        // 白铜没有黄铜的颜色，只有灰白的亮。
        case .silver: assets.surface("brass", tint: ToolKit.silverTint, usesColorMap: false, metallic: 1, roughness: 0.95, tile: [9, 9])
        case .black: assets.surface("brass", tint: UIColor(red: 0.185, green: 0.172, blue: 0.178, alpha: 1), usesColorMap: false, metallic: 1, roughness: 0.95, tile: [9, 9])
        }
        if pattern.metal == .black {
            material.clearcoat = 0.35
            material.clearcoatRoughness = 0.3
        }
        // 乌铜的立边和提柄镶银，黑板子才有个轮廓。
        var trim = pattern.metal == .black ? assets.surface("brass", tint: ToolKit.silverTint, usesColorMap: false, metallic: 1, roughness: 0.85, tile: [9, 9]) : material
        if let kit = assets.trial?.kit, let a = kit.plate(pattern.metal, isTrim: false), let b = kit.plate(pattern.metal, isTrim: true) { (material, trim) = (a, b) }

        let mold = Entity()
        if assets.trial?.kit.satin != nil { mold.name = BlenderKit.name }
        if let meshes = ready[pattern] {
            if let plate = meshes.plate { mold.addChild(place(plate, material)) }
            if let rim = meshes.rim { mold.addChild(place(rim, trim)) }
        } else {
            let (plate, rim) = outlines(pattern)
            mold.addChild(extrude(plate, depth: thickness, chamfer: 0.00028, material))
            mold.addChild(extrude(rim, depth: borderHeight, chamfer: 0.0006, trim))
        }

        let height = 0.026 + pattern.diameter * 0.07
        let grip = assets.trial?.kit.grip(pattern.metal, height: height * 1.01) ?? post(height: height, pattern.metal, trim, assets)
        grip.position.y = thickness
        mold.addChild(grip)
        return (mold, grip)
    }

    /// 车出来的提柄：底下一只圆托，铜的束腰，上头一截木头圆钮。底面在原点。
    private static func post(height h: Float, _ kind: MoldMetal, _ metal: PhysicallyBasedMaterial, _ assets: SceneAssets) -> Entity {
        var metal = metal
        metal.textureCoordinateTransform = .init(scale: [1, 0.5])
        let tint = switch kind {
        case .brass: UIColor(red: 1.0, green: 0.72, blue: 0.58, alpha: 1)
        case .silver: UIColor(red: 0.55, green: 0.42, blue: 0.38, alpha: 1)
        case .black: UIColor(red: 0.62, green: 0.34, blue: 0.28, alpha: 1)
        }
        var wood = assets.surface("wood", tint: tint, roughness: 0.7, tile: [0.6, 0.25])
        wood.clearcoat = 0.5
        wood.clearcoatRoughness = 0.2
        let grip = Entity()
        func add(_ profile: [SIMD2<Float>], _ m: PhysicallyBasedMaterial) {
            let s = SurfaceMesh.lathe(profile: SurfaceMesh.smoothProfile(profile, subdivisions: 6), segments: 64)
            if let mesh = s.resource(name: "grip") { grip.addChild(ModelEntity(mesh: mesh, materials: [m])) }
        }
        add([[0.0074, 0], [0.0078, 0.0006], [0.0072, 0.0014], [0.0046, 0.0022], [0.0030, 0.0044], [0.0026, 0.0080], [0.0030, h * 0.40], [0.0046, h * 0.44], [0.0048, h * 0.47], [0.0036, h * 0.49]], metal)
        add([[0.0036, h * 0.49], [0.0042, h * 0.52], [0.0046, h * 0.62], [0.0052, h * 0.74], [0.0060, h * 0.85], [0.0056, h * 0.95], [0.0034, h], [0, h * 1.01]], wood)
        return grip
    }

    /// 毫米。
    nonisolated private static func circle(_ r: CGFloat) -> CGPath {
        let path = CGMutablePath()
        let n = 240
        path.addLines(between: (0..<n).map { let a = CGFloat($0) / CGFloat(n) * 2 * .pi; return CGPoint(x: cos(a) * r, y: sin(a) * r) })
        path.closeSubpath()
        return path
    }

    /// - Parameter crown: 平面微微鼓起的程度。平得像玻璃的铜片只反一种光，稍微鼓一点才有明暗过渡。
    static func extrude(_ path: Path, depth: Float, chamfer: Float, crown: Float = 0, _ material: PhysicallyBasedMaterial) -> Entity {
        guard let mesh = try? MeshResource(extruding: path, extrusionOptions: options(depth, chamfer)),
              let flat = try? MeshResource.generate(from: planarUV(mesh.contents, mesh.bounds, crown: crown)) else { return Entity() }
        return place(Baked(mesh: flat, bottom: mesh.bounds.min.z), material)
    }

    /// 和 `extrude` 一样，在后台算。
    nonisolated static func bake(_ path: Path, depth: Float, chamfer: Float, crown: Float = 0) async -> Baked? {
        guard let mesh = try? await MeshResource(extruding: path, extrusionOptions: options(depth, chamfer)) else { return nil }
        let raw = await MainActor.run { Raw(contents: mesh.contents, bounds: mesh.bounds) }
        nonisolated(unsafe) let flat = planarUV(raw.contents, raw.bounds, crown: crown)
        return (try? await MeshResource(from: flat)).map { Baked(mesh: $0, bottom: raw.bounds.min.z) }
    }
    /// 网格的内容只能在主线程上取出来，取出来以后就只有这里在用。
    private struct Raw: @unchecked Sendable {
        var contents: MeshResource.Contents, bounds: BoundingBox
    }

    nonisolated private static func options(_ depth: Float, _ chamfer: Float) -> MeshResource.ShapeExtrusionOptions {
        var options = MeshResource.ShapeExtrusionOptions()
        options.extrusionMethod = .linear(depth: depth * 1000)
        options.chamferRadius = chamfer * 1000
        options.chamferMode = .both
        // 轮廓已经全部化成短直线。
        options.boundaryResolution = .uniformSegmentsPerSpan(segmentCount: 1)
        return options
    }

    /// 毫米换回米，放平。
    static func place(_ baked: Baked, _ material: PhysicallyBasedMaterial) -> Entity {
        let holder = Entity()
        let model = ModelEntity(mesh: baked.mesh, materials: [material])
        model.scale = SIMD3(repeating: 0.001)
        model.orientation = simd_quatf(angle: -.pi / 2, axis: [1, 0, 0])
        // 挤出后前后居中，抬到底面贴着 y = 0。
        model.position.y = -baked.bottom * 0.001
        holder.addChild(model)
        return holder
    }

    /// 贴图坐标改成俯视投影：0.1 米一格，板面、边框、槽壁上的纹理才接得上。
    nonisolated private static func planarUV(_ mesh: MeshResource.Contents, _ bounds: BoundingBox, crown: Float) -> MeshResource.Contents {
        var contents = mesh
        let middle = bounds.center, half = max(bounds.extents.x, bounds.extents.y) / 2
        contents.models = MeshModelCollection(contents.models.map { model in
            var model = model
            model.parts = MeshPartCollection(model.parts.map { part in
                var part = part
                var normals = outward(part)
                if let ready = normals, let fixed = level(part, ready, middle: middle.z) {
                    normals = fixed.normals
                    part.triangleIndices = MeshBuffer(fixed.corners)
                }
                if let normals { part.normals = MeshBuffers.Normals(normals) }
                part.textureCoordinates = MeshBuffers.TextureCoordinates(part.positions.enumerated().map { i, p in
                    // 竖直的面加上高度，免得拉成条纹。加在朝外的方向上，斜着的槽壁也不会挤成一条线。
                    if crown > 0, let n = normals?[i], abs(n.z) < 0.5 { return SIMD2(p.x + n.x * p.z, p.y + n.y * p.z) / 1000 }
                    let steep = normals.map { 1 - abs($0[i].z) } ?? 0
                    return SIMD2(p.x + p.z * steep, p.y + p.z * steep) / 1000
                })
                if crown > 0, let normals {
                    part.normals = MeshBuffers.Normals(part.positions.enumerated().map { i, p in
                        let n = normals[i], away = (p - middle) / half * crown
                        return abs(n.z) > 0.9 ? simd_normalize(n + [away.x, away.y, 0]) : n
                    })
                }
                part.tangents = nil
                part.bitangents = nil
                return part
            })
            return model
        })
        return contents
    }

    /// 切板面时偶尔有几个小三角形翻了面，照不到光，是黑的。上面的一律朝上，下面的一律朝下。
    nonisolated private static func level(_ part: MeshResource.Part, _ old: [SIMD3<Float>], middle: Float) -> (normals: [SIMD3<Float>], corners: [UInt32])? {
        guard var corners = part.triangleIndices.map({ Array($0) }) else { return nil }
        let points = Array(part.positions)
        var normals = old
        let isFlat = old.map { abs($0.z) > 0.95 }
        for i in normals.indices where isFlat[i] { normals[i] = [0, 0, points[i].z > middle ? 1 : -1] }
        for i in stride(from: 0, to: corners.count - 2, by: 3) {
            let (a, b, c) = (Int(corners[i]), Int(corners[i + 1]), Int(corners[i + 2]))
            guard isFlat[a], isFlat[b], isFlat[c] else { continue }
            if simd_cross(points[b] - points[a], points[c] - points[a]).z * normals[a].z < 0 { corners.swapAt(i + 1, i + 2) }
        }
        return (normals, corners)
    }

    /// 挤出来的底面，三角形朝外、法线却朝里，照着灯也是黑的。把和三角形相反的法线翻过来。
    nonisolated private static func outward(_ part: MeshResource.Part) -> [SIMD3<Float>]? {
        guard var normals = part.normals.map({ Array($0) }) else { return nil }
        guard let corners = part.triangleIndices.map({ Array($0) }) else { return normals }
        let points = Array(part.positions)
        var isInward = [Bool](repeating: false, count: normals.count)
        for i in stride(from: 0, to: corners.count - 2, by: 3) {
            let (a, b, c) = (Int(corners[i]), Int(corners[i + 1]), Int(corners[i + 2]))
            let face = simd_cross(points[b] - points[a], points[c] - points[a])
            for k in [a, b, c] where simd_dot(face, normals[k]) < -0.5 * simd_length(face) { isInward[k] = true }
        }
        for i in normals.indices where isInward[i] { normals[i] = -normals[i] }
        return normals
    }
}

/// 灰押：圆片一类（素圆、海棠、莲纹、青瓷）和扇面一类（长扇、银杏）。原点在拿柄的手底下那一点，压灰的面在 y = 0。
///
/// 圆片的柄朝 +x；扇面从原点伸向 +x，柄朝 -x。
@MainActor
enum TamperModel {
    static let reach: Float = 0.086
    /// 圆片灰押的柄尾。
    private static let tail = SIMD3<Float>(0.158, 0.066, 0)

    static func make(_ style: TamperStyle, assets: SceneAssets) -> Entity {
        if let made = assets.trial?.kit.make("tamper_\(style.rawValue)") { return made }
        let brass = assets.surface("brass", metallic: 1, tile: [1, 1])
        let tool = Entity()
        switch style {
        case .round:
            disc(tool, radius: 0.020, .brass, assets)
            let wood = assets.surface("wood", tint: UIColor(red: 0.80, green: 0.58, blue: 0.50, alpha: 1), roughness: 0.8, tile: [0.6, 1])
            handle(tool, neck: brass, grip: wood, assets)
        case .lotus:
            let silver = assets.surface("brass", tint: UIColor(red: 0.84, green: 0.82, blue: 0.78, alpha: 1), usesColorMap: false, metallic: 1, roughness: 0.95)
            disc(tool, radius: 0.030, .silver, assets)
            lotus(tool, brass)
            handle(tool, neck: silver, grip: nil, assets)
        case .begonia:
            let copper = ToolKit.copper(assets)
            /// 海棠形：四个圆瓣，瓣和瓣之间收一个角。只有盘面是花形，当中的座子还是圆的。
            func quatrefoil(_ angle: Float) -> Float { 0.80 + 0.23 * pow(abs(cos(2 * angle)), 0.62) }
            disc(tool, radius: 0.025, .copper, assets) { angle, height in
                let t = min(max((0.0042 - height) / 0.0008, 0), 1)
                return 1 + (quatrefoil(angle) - 1) * t
            }
            // 沿着花边嵌两道黄铜线。
            for (scale, width) in [(Float(0.80), Float(0.00055)), (0.52, 0.00040)] {
                let line = (0...160).map { i -> SIMD3<Float> in
                    let a = Float(i) / 160 * 2 * .pi, r = 0.025 * scale * quatrefoil(a)
                    return [cos(a) * r, 0.0032 + 0.0004 * max((0.80 - scale) / 0.35, 0), sin(a) * r]
                }
                tool.addChild(ToolKit.rod(line, side: [0, 1, 0], brass) { _ in SIMD2(repeating: width) })
            }
            let wood = assets.surface("wood", tint: UIColor(red: 0.62, green: 0.40, blue: 0.34, alpha: 1), roughness: 0.7, tile: [0.6, 1])
            handle(tool, neck: copper, grip: wood, assets)
        case .celadon:
            celadon(tool, assets)
        case .ginkgo:
            // 鎏金的叶面，叶脉从叶柄散开，当中一道缺口。
            var gold = assets.surface("brass", tint: UIColor(red: 1, green: 0.95, blue: 0.84, alpha: 1), metallic: 1, roughness: 0.95, tile: [1.4, 1.4])
            gold.clearcoat = 0.4
            gold.clearcoatRoughness = 0.2
            let thick: Float = 0.0026
            if let mesh = blade(thickness: thick, halfAngle: 0.36, isLeaf: true).resource() { tool.addChild(ModelEntity(mesh: mesh, materials: [gold])) }
            let points = ToolKit.curve([0.026, thick - 0.0004, 0], [0.006, thick + 0.0004, 0], [-0.010, 0.014, 0], [-0.080, 0.034, 0], steps: 50)
            tool.addChild(ToolKit.rod(points, side: [0, 0, 1], gold) { t in
                // 叶柄：连着叶面的地方扁而宽，往后收圆，柄尾略粗。
                let w = 0.0017 + 0.0010 * t
                return [w + 0.0018 * pow(1 - t, 6), w]
            })
        case .fan:
            // 扇面：圆角的厚板，上面微微鼓起，边缘磨圆。
            let thick: Float = 0.0030
            if let mesh = blade(thickness: thick, halfAngle: 0.27).resource() { tool.addChild(ModelEntity(mesh: mesh, materials: [brass])) }
            // 弯柄：从扇面中部贴着起来，向后上方翘。
            let points = ToolKit.curve([0.044, thick - 0.0005, 0], [0.014, thick + 0.0002, 0], [-0.006, 0.013, 0], [-0.080, 0.034, 0], steps: 40)
            let shaft = SurfaceMesh.tube(along: points, side: [0, 0, 1], segments: 24) { t in
                let swell = 0.0021 + 0.0016 * sin(min(t * 1.15, 1) * .pi * 0.62)
                return [swell * 1.25, swell]
            }
            let wood = assets.surface("wood", tint: UIColor(red: 0.75, green: 0.55, blue: 0.5, alpha: 1), roughness: 0.8)
            if let mesh = shaft.resource() { tool.addChild(ModelEntity(mesh: mesh, materials: [wood])) }
        }
        return tool
    }

    /// 压灰的圆片，按形状做旧。
    private static func disc(_ tool: Entity, radius r: Float, _ metal: CenserModels.SmallMetal, _ assets: SceneAssets, lobes: ((Float, Float) -> Float)? = nil) {
        disc(tool, radius: r, CenserModels.worn("disc\(Int(r * 10000))", metal, plate(r), assets), lobes: lobes)
    }

    /// 边上磨圆，背面当中鼓一个座子接柄。
    private static func plate(_ r: Float) -> [SIMD2<Float>] {
        SurfaceMesh.smoothProfile([
            [0, 0], [r - 0.0016, 0], [r - 0.0002, 0.0008], [r, 0.0018], [r - 0.0010, 0.0028], [r * 0.80, 0.0032], [r * 0.45, 0.0036],
            [0.0062, 0.0044], [0.0046, 0.0066], [0.0040, 0.0090], [0, 0.0094],
        ], subdivisions: 6)
    }

    private static func disc(_ tool: Entity, radius r: Float, _ material: PhysicallyBasedMaterial, lobes: ((Float, Float) -> Float)? = nil) {
        let s = SurfaceMesh.lathe(profile: plate(r), segments: lobes == nil ? 96 : 240, lobes: lobes)
        if let mesh = s.resource(name: "tamper") { tool.addChild(ModelEntity(mesh: mesh, materials: [material])) }
    }

    /// 青瓷灰押：粉青釉，背面一圈菊瓣，釉在瓣沟里积得厚、瓣尖上薄得发白。铜颈竹柄。
    private static func celadon(_ tool: Entity, _ assets: SceneAssets) {
        let r: Float = 0.0325, count: Float = 24
        let glaze = CenserModels.glazed(assets.plain(CenserModels.fenqing, roughness: 0.34))
        disc(tool, radius: r, glaze) { angle, height in
            1 + 0.012 * (abs(cos(count / 2 * angle)) - 0.6) * min(max((0.0034 - height) / 0.0010, 0), 1)
        }
        var petals = SurfaceMesh.disc(radius: r * 0.93, rings: 60, segments: 480) { p in
            let d = simd_length(p) / r, a = atan2(p.y, p.x)
            let ground = 0.0031 + 0.0009 * max(1 - d / 0.93, 0)
            let window = min(max((d - 0.30) / 0.12, 0), 1) * min(max((0.92 - d) / 0.06, 0), 1)
            return ground + 0.0011 * pow(abs(cos(count / 2 * a)), 0.7) * window
        }
        petals.positions = petals.positions.map { simd_length(SIMD2($0.x, $0.z)) > r * 0.925 ? [$0.x, 0.0016, $0.z] : $0 }
        if let mesh = petals.resource(name: "petals") { tool.addChild(ModelEntity(mesh: mesh, materials: [glaze])) }
        let brass = assets.surface("brass", metallic: 1)
        tool.addChild(ToolKit.turned([[0.0072, 0.0036], [0.0070, 0.0050], [0.0052, 0.0060], [0.0044, 0.0078], [0.0038, 0.0100], [0, 0.0104]], brass))
        let bamboo = assets.surface("bamboo", tint: UIColor(red: 0.95, green: 0.82, blue: 0.66, alpha: 1), roughness: 0.42, tile: [0.5, 1])
        handle(tool, neck: brass, grip: bamboo, isNoded: true, assets)
    }

    /// 背面錾的一朵莲：外十二瓣、里八瓣，瓣瓣相挨，边上起一道棱，当中微凹，正中一圈莲子。
    private static func lotus(_ tool: Entity, _ material: PhysicallyBasedMaterial) {
        /// 一层花瓣在 `p` 处鼓多高；瓣外为 0。
        func layer(_ p: SIMD2<Float>, count: Float, from r0: Float, to r1: Float, shift: Float) -> Float {
            let r = simd_length(p), t = (r - r0) / (r1 - r0)
            guard t > 0, t < 1 else { return 0 }
            let step = 2 * .pi / count
            var a = atan2(p.y, p.x) / step + shift
            a = (a - a.rounded()) * step
            // 瓣身占满分到的角度，到外端收成一个尖。
            let shoulder: Float = 0.52
            let k = max((t - shoulder) / (1 - shoulder), 0)
            let wide = r1 * 0.5 * step * 0.95 * (t < shoulder ? 0.72 + 0.28 * (t / shoulder) : 1) * (1 - pow(k, 1.7))
            let side = abs(r * sin(a)) / max(min(wide, r * tan(step / 2) * 0.97), 1e-6)
            guard side < 1 else { return 0 }
            let inside = min((1 - side) / 0.20, 1), rise = inside * inside * (3 - 2 * inside)
            // 边棱高、瓣心凹，中间一道细筋。
            let hollow = 0.34 * (1 - side * side), rib = 0.16 * exp(-side * side / 0.010) * (1 - k)
            return rise * (1 - hollow + rib)
        }
        var flower = SurfaceMesh.disc(radius: 0.0282, rings: 110, segments: 360) { p in
            let r = simd_length(p)
            let outer = layer(p, count: 12, from: 0.0120, to: 0.0276, shift: 0) * 0.0011
            let inner = layer(p, count: 8, from: 0.0064, to: 0.0185, shift: 0.5) * 0.0011
            // 底子跟着灰押的背面，往中间略高。
            let ground = 0.0031 + 0.0007 * max(1 - r / 0.0282, 0)
            return ground + (inner > 0 ? 0.0006 + inner : outer)
        }
        // 最外圈往下收，埋进盘面里。
        flower.positions = flower.positions.map { p in
            simd_length(SIMD2(p.x, p.z)) > 0.0281 ? [p.x, 0.0016, p.z] : p
        }
        if let mesh = flower.resource(name: "lotus") { tool.addChild(ModelEntity(mesh: mesh, materials: [material])) }
        var seeds = SurfaceMesh()
        let seed = SurfaceMesh.disc(radius: 0.00062, rings: 5, segments: 14) { q in
            let d = min(simd_length(q) / 0.00062, 1)
            return 0.0006 * (1 - d * d).squareRoot()
        }
        for k in 0..<16 {
            let a = Float(k) / 16 * 2 * .pi
            seeds.append(seed, transform: simd_float4x4(columns: ([1, 0, 0, 0], [0, 1, 0, 0], [0, 0, 1, 0], [cos(a) * 0.0068, 0.0042, sin(a) * 0.0068, 1])))
        }
        if let mesh = seeds.resource(name: "seeds") { tool.addChild(ModelEntity(mesh: mesh, materials: [material])) }
    }

    /// 长柄：从座子上陡陡地起来，再向后平伸，越过炉沿。`grip` 为空时整根是带竹节的铜柄。
    private static func handle(_ tool: Entity, neck: PhysicallyBasedMaterial, grip: PhysicallyBasedMaterial?, isNoded: Bool = false, _ assets: SceneAssets) {
        let line = ToolKit.curve([0, 0.0085, 0], [0.004, 0.030, 0], [0.034, 0.031, 0], tail, steps: 60)
        let split = grip == nil ? line.count - 1 : 30
        tool.addChild(ToolKit.rod(Array(line[0...split]), side: [0, 0, 1], neck) { t in
            let node: Float = grip == nil ? ToolKit.node(t, count: 6) * 0.0006 : 0
            return SIMD2(repeating: 0.0017 + 0.0007 * t + node)
        })
        guard let grip else { return }
        tool.addChild(ToolKit.rod(Array(line[split...]), side: [0, 0, 1], grip) { t in
            SIMD2(repeating: 0.0027 + (isNoded ? 0.0002 + ToolKit.node(t, count: 4) * 0.0006 : 0.0011 * sin(t * .pi * 0.8)))
        })
    }

    /// 平时搁在桌上的样子，y = 0 是桌面。扇面平放，柄架在搁子上；圆片侧立着，一边和柄尾着地。
    static func rest(_ style: TamperStyle) -> Transform {
        guard case let .disc(radius) = style.blade else { return Transform(translation: [0, 0.0004, 0]) }
        // 圆片的下沿和柄尾同时着地时的倾角。
        let run = tail.x - radius, rise = tail.y - 0.003
        let tilt = atan2(rise, run)
        return Transform(rotation: simd_quatf(angle: -tilt, axis: [0, 0, 1]), translation: [-0.055, radius * sin(tilt) + 0.0002, 0])
    }

    /// 搁子：托住柄尾的小束腰座。原点在底面中心，要放在柄的 `restX` 处。
    static let restX: Float = -0.052
    static func stand(assets: SceneAssets) -> Entity {
        if let made = assets.trial?.kit.make("tamper_stand") { return made }
        let profile: [SIMD2<Float>] = [
            [0, 0], [0.0098, 0], [0.0106, 0.0010], [0.0100, 0.0024], [0.0070, 0.0050], [0.0050, 0.0085],
            [0.0054, 0.0125], [0.0076, 0.0155], [0.0084, 0.0170], [0.0078, 0.0182], [0.0050, 0.0176], [0, 0.0170],
        ]
        let surface = SurfaceMesh.lathe(profile: SurfaceMesh.smoothProfile(profile, subdivisions: 6), segments: 64)
        let metal = assets.surface("bronze", metallic: 1, tile: [0.5, 0.3])
        guard let mesh = surface.resource(name: "stand") else { return Entity() }
        return ModelEntity(mesh: mesh, materials: [metal])
    }

    /// 扇面的网格：从中线向外一圈圈铺开，越靠边越薄。贴图沿扇骨方向铺，竹纹就是放射状的。
    /// - Parameter isLeaf: 银杏叶：外沿起伏，当中一道缺口，叶面上有放射的叶脉。
    private static func blade(thickness: Float, halfAngle: Float, isLeaf: Bool = false) -> SurfaceMesh {
        // 圆角扇形的边界：在 (离圆心的距离, 角度) 上取一个圆角矩形。
        let r0: Float = 0.010, r1 = reach
        let middle = (r0 + r1) / 2, half = (r1 - r0) / 2
        let around = isLeaf ? 720 : 160
        let levels: [Float] = isLeaf ? (0...24).map { Float($0) / 30 } + [0.84, 0.88, 0.92, 0.95, 0.975, 0.993, 1] : [0, 0.35, 0.60, 0.78, 0.88, 0.94, 0.975, 0.993, 1]
        let veinDepth: Float = 0.00016
        /// 叶脉：越靠外越深。
        func vein(_ p: SIMD2<Float>, _ level: Float) -> Float {
            guard isLeaf else { return 0 }
            let r = simd_length(p) / r1
            return veinDepth * cos(atan2(p.y, p.x) / halfAngle * .pi * 13) * min(r * 1.3, 1) * min((1 - level) / 0.12, 1)
        }
        func point(_ level: Float, _ k: Int) -> SIMD2<Float> {
            let a = Float(k % around) / Float(around) * 2 * .pi
            // 超椭圆：指数越大越接近矩形。
            let e: Float = 2 / 7
            let x = copysign(pow(abs(cos(a)), e), cos(a)) * level
            let y = copysign(pow(abs(sin(a)), e), sin(a)) * level
            var r = middle + half * x
            if isLeaf {
                let a = y * halfAngle, outer = max((r - r0) / (r1 - r0), 0)
                // 缺口和波浪边只影响外沿，越往叶柄越看不见。
                r -= (0.0150 * exp(-pow(a / 0.030, 2)) + 0.0009 * (1 - cos(a / halfAngle * .pi * 5)) + 0.0070 * pow(abs(a / halfAngle), 4)) * pow(outer, 3)
            }
            return SIMD2(cos(y * halfAngle), sin(y * halfAngle)) * r
        }
        func height(_ level: Float) -> Float { sqrt(max(1 - pow(level, 9), 0)) * (1 + 0.10 * (1 - level * level)) }
        var mesh = SurfaceMesh()
        for side: Float in [1, -1] {
            let base = UInt32(mesh.positions.count)
            for level in levels {
                for k in 0...around {
                    let p = point(level, k)
                    let y = thickness / 2 + side * thickness / 2 * height(level) / 1.1 + (side > 0 ? vein(p, level) : 0)
                    mesh.positions.append([p.x, y, p.y])
                    // 边缘的法线逐渐转向外侧。
                    let outward = simd_normalize(point(1, k) - point(0.9, k))
                    let bend = pow(level, 7) * 1.5
                    let n = simd_normalize(SIMD3(outward.x * bend, side, outward.y * bend))
                    mesh.normals.append(n)
                    let q = simd_normalize(SIMD3(p.x, 0, p.y))
                    let t = simd_normalize(simd_cross([0, 1, 0], q))
                    mesh.tangents.append(simd_normalize(t - n * simd_dot(t, n)))
                    mesh.bitangents.append(simd_normalize(q - n * simd_dot(q, n)))
                    mesh.uvs.append([atan2(p.y, p.x) * 0.06 / 0.1, simd_length(p) / 0.1])
                }
            }
            let c = UInt32(around + 1)
            for i in 0..<UInt32(levels.count - 1) {
                for k in 0..<UInt32(around) {
                    mesh.addQuad(base + i * c + k, base + i * c + k + 1, base + (i + 1) * c + k + 1, base + (i + 1) * c + k)
                }
            }
        }
        if isLeaf {
            // 先按外形算一遍，再把叶脉的起伏加到法线上：直接从三角形里算，叶脉会一截一截的。
            mesh.relight()
            for i in 0..<(mesh.positions.count / 2) {
                let p = SIMD2(mesh.positions[i].x, mesh.positions[i].z), r = max(simd_length(p), 0.004)
                let level = levels[i / (around + 1)], a = atan2(p.y, p.x), k = .pi * 13 / halfAngle
                let slope = -veinDepth * k * sin(a * k) / r * min(r / r1 * 1.3, 1) * min((1 - level) / 0.12, 1)
                mesh.normals[i] = simd_normalize(SIMD3(0, 1, 0) - SIMD3(-p.y, 0, p.x) / r * slope)
            }
        }
        return mesh
    }
}
