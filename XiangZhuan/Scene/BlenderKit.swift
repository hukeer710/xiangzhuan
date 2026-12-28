import FocusEngine
import Foundation
import RealityKit
import UIKit
import simd

/// 试验：在 Blender 里烘好的工具、转盘和篆模的提柄，一件是一份网格加一套图。见 `Tools/blender/kit.py`。
@MainActor
final class BlenderKit {
    /// 一件里的一块：转盘分盘面 `plate` 和盘座 `base`，羽毛的羽片叫 `vane`，其余都是 `main`。
    private struct Piece: @unchecked Sendable {
        var name: String
        var mesh: MeshResource
        var material: PhysicallyBasedMaterial
    }

    private var ready: [(id: String, pieces: [Piece])] = []
    private var loading: [String: Task<[Piece], Never>] = [:]
    /// 桌上正用着的几件，不能丢。
    var onDesk: Set<String> = [] { didSet { coming = []; trim() } }
    /// 正要摆上桌的，加载好了也不能丢。
    private var coming: Set<String> = []
    /// 除了桌上的，最多再留几件。
    private var spare = 1

    /// 篆模的板面：三种铜共用一套车床的细圈纹，颜色各自给。
    private(set) var satin: PhysicallyBasedMaterial?

    init() async {
        var m = PhysicallyBasedMaterial()
        guard let rough = await BlenderTrial.texture("kit_mold_rough", .raw, repeats: true), let normal = await BlenderTrial.texture("kit_mold_normal", .normal, repeats: true) else { return }
        m.roughness = .init(scale: 1, texture: rough)
        m.normal = .init(texture: normal)
        m.metallic = 1.0
        // 贴图一格 20 厘米，圆心在格子角上，正好对着模子正中。
        m.textureCoordinateTransform = .init(scale: [5, 5])
        satin = m
    }

    static func ids(_ tools: ToolSet) -> [String] {
        ["chopsticks_\(tools.chopsticks.rawValue)", "tamper_\(tools.tamper.rawValue)", "feather_\(tools.feather.rawValue)",
                   "shovel_\(tools.shovel.rawValue)", "spoon_\(tools.spoon.rawValue)", "turntable_\(tools.turntable.rawValue)", "grip_brass", "grip_silver", "grip_black", "tamper_stand"]
    }

    func isReady(_ ids: [String]) -> Bool { ids.allSatisfy { id in ready.contains { $0.id == id } } }

    /// 桌上这一套，几件一起加载，比一件件等快。
    func prepareDesk(_ tools: ToolSet) async {
        let ids = Self.ids(tools)
        coming = Set(ids)
        await prepare(ids)
    }

    func prepare(_ ids: [String]) async {
        let tasks = ids.map { id in Task { await prepare(id) } }
        for task in tasks { await task.value }
    }

    private func prepare(_ id: String) async {
        if let i = ready.firstIndex(where: { $0.id == id }) { ready.append(ready.remove(at: i)); return }
        let task = loading[id] ?? Task { await Self.load(id) }
        loading[id] = task
        let pieces = await task.value
        loading[id] = nil
        guard !ready.contains(where: { $0.id == id }) else { return }
        ready.append((id, pieces))
        trim()
    }

    /// 收藏柜：圈里这件和两边的先加载好。
    func prepare(around id: String?, in items: [CollectionItem]) async {
        guard let i = items.firstIndex(where: { $0.id == id }) else { return }
        spare = 4
        for step in [0, 1, -1, 0] where items.indices.contains(i + step) {
            guard !Task.isCancelled else { return }
            await prepare(Self.ids(items[i + step]))
        }
    }

    /// 收藏柜里的这一件要用到哪几样。
    static func ids(_ item: CollectionItem) -> [String] {
        var worn = Loadout()
        worn.equip(item)
        let all = ids(SceneLook(worn).tools)
        return switch item.category {
        case .chopsticks: [all[0]]
        case .tamper: [all[1]]
        case .feather: [all[2]]
        case .shovel: [all[3]]
        case .spoon: [all[4]]
        case .turntable: [all[5]]
        case .mold: Array(all[6...8])
        case .censer, .incense: []
        }
    }

    func finishBrowsing() {
        spare = 1
        trim()
    }

    private func trim() {
        func isSpare(_ id: String) -> Bool { !onDesk.contains(id) && !coming.contains(id) && !id.hasPrefix("grip") }
        while ready.count(where: { isSpare($0.id) }) > spare, let i = ready.firstIndex(where: { isSpare($0.id) }) { ready.remove(at: i) }
    }

    static let name = "kit"

    /// 照出来的屋子换成更亮更清楚的那一套：金属要有东西可照才亮。
    static func receiveEnvironment(_ root: Entity, from source: Entity) {
        if root.name == name { Studio.receiveEnvironment(root, from: source) } else { for child in root.children { receiveEnvironment(child, from: source) } }
    }

    /// 做一件出来。没烘过、没加载好时返回空，照原来的样子做。
    func make(_ id: String, _ part: String? = nil) -> Entity? {
        guard let pieces = ready.first(where: { $0.id == id })?.pieces, !pieces.isEmpty else { return nil }
        let entity = Entity()
        entity.name = Self.name
        for piece in pieces where part == nil || piece.name == part {
            entity.addChild(ModelEntity(mesh: piece.mesh, materials: [piece.material]))
        }
        return entity
    }

    /// 篆模的提柄，`height` 是要做多高。
    func grip(_ metal: MoldMetal, height: Float) -> Entity? {
        let id = switch metal { case .brass: "grip_brass"; case .silver: "grip_silver"; case .black: "grip_black" }
        guard let made = make(id) else { return nil }
        let grip = Entity()
        made.scale.y = height / max(made.visualBounds(relativeTo: nil).max.y, 0.001)
        grip.addChild(made)
        return grip
    }

    /// 篆模板面的铜。
    func plate(_ metal: MoldMetal, isTrim: Bool) -> PhysicallyBasedMaterial? {
        guard var m = satin else { return nil }
        m.baseColor.tint = switch metal {
        case .brass: UIColor(red: 0.93, green: 0.775, blue: 0.49, alpha: 1)
        case .silver: UIColor(red: 0.90, green: 0.885, blue: 0.855, alpha: 1)
        // 乌铜的立边镶银。
        case .black: isTrim ? UIColor(red: 0.90, green: 0.885, blue: 0.855, alpha: 1) : UIColor(red: 0.235, green: 0.215, blue: 0.22, alpha: 1)
        }
        // 一圈圈的细纹把光拉成两道扇形的亮带，平的铜板全靠它才像铜。立边太窄，拉开了会闪。
        if !isTrim { m.anisotropyLevel = 0.75 }
        return m
    }

    // MARK: 加载

    private static func load(_ id: String) async -> [Piece] {
        // 网格和几张图一起加载。
        let basket = Basket()
        let kinds: [(String, TextureResource.Semantic)] = [("color", .color), ("rough", .raw), ("metal", .raw), ("normal", .normal), ("ao", .raw), ("glow", .color)]
        let loads = kinds.map { kind in Task { basket.textures[kind.0] = await BlenderTrial.texture("kit_\(id)_\(kind.0)", kind.1) } }
        let found = await meshes(id)
        for load in loads { await load.value }
        let maps = basket.textures
        var m = PhysicallyBasedMaterial()
        m.baseColor = .init(tint: .white, texture: maps["color"])
        m.roughness = .init(scale: 1, texture: maps["rough"])
        if let metal = maps["metal"] { m.metallic = .init(scale: 1, texture: metal) } else { m.metallic = 0.0 }
        if let normal = maps["normal"] { m.normal = .init(texture: normal) }
        if let ao = maps["ao"] { m.ambientOcclusion = .init(texture: ao) }
        if let glow = maps["glow"] {
            // 玉、贝、瓷里头散出来的一点光。
            m.emissiveColor = .init(color: .black, texture: glow)
            m.emissiveIntensity = 0.6
        }
        var vane = m
        if found.contains(where: { $0.name == "vane" }) {
            let kind = String(id.dropFirst("feather_".count)), alpha = await BlenderTrial.texture("kit_vane_\(kind)_alpha", .color, "png")
            vane = PhysicallyBasedMaterial()
            vane.baseColor = .init(tint: .white, texture: await BlenderTrial.texture("kit_vane_\(kind)_color", .color))
            if let normal = await BlenderTrial.texture("kit_vane_\(kind)_normal", .normal) { vane.normal = .init(texture: normal) }
            vane.blending = .transparent(opacity: .init(scale: 1, texture: alpha))
            vane.opacityThreshold = 0.4
            vane.faceCulling = .none
            // 翎羽是结构色，迎着光会亮起来。
            vane.metallic = kind == "peacock" ? 0.45 : 0.0
            vane.roughness = kind == "peacock" ? 0.40 : 0.62
            vane.specular = 0.35
        }
        return found.map { Piece(name: $0.name, mesh: $0.mesh, material: $0.name == "vane" ? vane : m) }
    }

    @MainActor private final class Basket { var textures: [String: MaterialParameters.Texture] = [:] }

    /// 在后台解好，再交给主线程。
    private struct Unpacked: @unchecked Sendable { var parts: [(String, MeshDescriptor)] }

    private struct Part: Decodable {
        var name: String, vertices: Int, indices: Int, low: [Float], size: [Float]
    }

    private static func meshes(_ id: String) async -> [(name: String, mesh: MeshResource)] {
        guard let url = Bundle.main.url(forResource: "kit_\(id)", withExtension: "bin") else { return [] }
        let parts = await Task.detached(priority: .userInitiated) { Unpacked(parts: unpack(url)) }.value.parts
        var made: [(String, MeshResource)] = []
        for (name, descriptor) in parts {
            if let mesh = try? await MeshResource(from: [descriptor]) { made.append((name, mesh)) }
        }
        return made
    }

    /// 读 `kit.py` 的 write 写出来的文件。
    nonisolated private static func unpack(_ url: URL) -> [(String, MeshDescriptor)] {
        guard let file = try? Data(contentsOf: url), file.count > 4 else { return [] }
        let length = Int(file.withUnsafeBytes { $0.loadUnaligned(as: UInt32.self) })
        guard file.count > 4 + length, let parts = try? JSONDecoder().decode([Part].self, from: file.subdata(in: 4..<4 + length)),
              let body = try? (file.subdata(in: 4 + length..<file.count) as NSData).decompressed(using: .zlib) as Data,
              body.count == parts.reduce(0, { $0 + $1.vertices * 24 + $1.indices * 4 }) else { return [] }
        return body.withUnsafeBytes { raw in
            var at = 0
            func read<T>(_ count: Int, _ type: T.Type) -> [T] {
                defer { at += count * MemoryLayout<T>.size }
                return (0..<count).map { raw.loadUnaligned(fromByteOffset: at + $0 * MemoryLayout<T>.size, as: T.self) }
            }
            return parts.map { part in
                let n = part.vertices
                let p = read(n * 3, UInt16.self), normals = read(n * 3, Int16.self), t = read(n * 4, Int16.self), uv = read(n * 2, UInt16.self)
                let low = SIMD3(part.low[0], part.low[1], part.low[2]), size = SIMD3(part.size[0], part.size[1], part.size[2]) / 65535
                let normal = (0..<n).map { simd_normalize(SIMD3(Float(normals[$0 * 3]), Float(normals[$0 * 3 + 1]), Float(normals[$0 * 3 + 2]))) }
                let tangent = (0..<n).map { i in
                    let v = SIMD3(Float(t[i * 4]), Float(t[i * 4 + 1]), Float(t[i * 4 + 2]))
                    return simd_length(v) > 1 ? simd_normalize(v) : simd_normalize(simd_cross(normal[i], abs(normal[i].y) < 0.9 ? [0, 1, 0] : [1, 0, 0]))
                }
                var d = MeshDescriptor(name: part.name)
                d.positions = .init((0..<n).map { low + SIMD3(Float(p[$0 * 3]), Float(p[$0 * 3 + 1]), Float(p[$0 * 3 + 2])) * size })
                d.normals = .init(normal)
                d.tangents = .init(tangent)
                d.bitangents = .init((0..<n).map { simd_cross(normal[$0], tangent[$0]) * (t[$0 * 4 + 3] < 0 ? -1 : 1) })
                d.textureCoordinates = .init((0..<n).map { SIMD2(Float(uv[$0 * 2]), Float(uv[$0 * 2 + 1])) / 65535 })
                d.primitives = .triangles(read(part.indices, UInt32.self))
                return (part.name, d)
            }
        }
    }
}
